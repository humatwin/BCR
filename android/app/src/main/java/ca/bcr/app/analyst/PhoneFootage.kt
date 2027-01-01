package ca.bcr.app.analyst

import android.content.Context
import android.graphics.Bitmap
import android.os.Build
import android.os.PowerManager
import androidx.core.net.toUri
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** Réseaux de l’Analyste. Remplacés dans les tests. */
internal interface Networks {
    fun shuttle(): Network
    fun people(): Network
    fun body(): Network
}

internal class PhoneFootageSource(
    context: Context,
    private val networks: Networks,
    private val work: CoroutineDispatcher = Dispatchers.Default,
) : FootageSource {
    private val context = context.applicationContext

    override suspend fun open(uri: String): Footage = withContext(work) {
        val reader = VideoReader(context, uri.toUri())
        try {
            if (reader.duration !in Footage.Durations) throw AnalystFailure(Trouble.Unreadable)
            val first = reader.at(0.0) ?: throw AnalystFailure(Trouble.Unreadable)
            PhoneFootage(context, uri, reader, first.width, first.height, networks, work)
        } catch (failure: Throwable) {
            reader.close()
            throw failure
        }
    }
}

/** Portage de `ios/BCR/Analyst/AnalystVideo.swift`. */
private class PhoneFootage(
    private val context: Context,
    override val uri: String,
    private val stills: VideoReader,
    private val width: Int,
    private val height: Int,
    private val networks: Networks,
    private val work: CoroutineDispatcher,
) : Footage {
    override val duration = stills.duration
    override val aspect = width.toDouble() / height

    /** Le lecteur des images fixes sert à un seul appel à la fois. */
    private val turn = Mutex()

    @Volatile private var closed = false

    private suspend fun picture(time: Double): Frame = withContext(work) {
        turn.withLock {
            if (closed) throw AnalystFailure(Trouble.Unreadable)
            stills.at(time) ?: throw AnalystFailure(Trouble.Unreadable)
        }
    }

    override suspend fun still(time: Double): Still {
        val frame = picture(time)
        return withContext(work) {
            val (w, h) = fitted(frame.width, frame.height, 1_440)
            Still(Bitmap.createBitmap(frame.pixels(w, h), w, h, Bitmap.Config.ARGB_8888), frame.time)
        }
    }

    override suspend fun corners(still: Still): List<FloorPoint>? {
        val frame = picture(still.time)
        return withContext(work) { CourtLines.detect(frame.pixels(CourtLines.Width, CourtLines.Height)) }
    }

    override suspend fun analyze(setup: AnalystSetup, progress: (Double) -> Unit): Analysis = withContext(work) {
        val map = CourtMap.of(setup.corners) ?: throw AnalystFailure(Trouble.Unreadable)
        val detector = ShuttleDetector(setup.corners, width, height)
        val players = VideoReader(context, uri.toUri()).use { video -> follow(video, map, detector, setup, progress) }
        val mine = MovementTracker(setup.doubles, duration)
        val other = MovementTracker(setup.doubles, duration)
        var last = setup.near
        for (frame in players) {
            val near = setup.isNear(frame.time)
            if (near != last) {
                mine.reset()
                other.reset()
                last = near
            }
            val points = frame.feet + frame.approximate
            mine.observe(points.mapNotNull { CourtMap.half(it, near) }, frame.time)
            other.observe(points.mapNotNull { CourtMap.half(it, !near) }, frame.time)
        }
        val primary = mine.finish()
        val opponent = other.finish()
        if (!primary.reliable(duration)) throw AnalystFailure(Trouble.Insufficient)
        val classifier = context.assets.open("analyst/shots.json").use { StrokeClassifier.parse(it.readBytes().decodeToString()) }
            ?: throw AnalystFailure(Trouble.Unavailable)
        val review = ShuttleAnalysis(map, setup, players, classifier, aspect) { ensureActive() }.review(detector.dots, detector.sampled)
        if (!review.usable) throw AnalystFailure(Trouble.ShuttleLost)
        Analysis(
            AnalystReport(
                id = AnalystStore.id(),
                date = AnalystStore.date(System.currentTimeMillis()),
                duration = duration,
                doubles = setup.doubles,
                mine = primary,
                opponent = opponent.takeIf { it.reliable(duration) },
                shuttle = review,
            ),
            detector.screen,
        )
    }

    /** Volant et joueurs sont cherchés en même temps, pendant que la vidéo se décode. */
    private suspend fun follow(video: VideoReader, map: CourtMap, detector: ShuttleDetector, setup: AnalystSetup, progress: (Double) -> Unit): List<PlayerFrame> {
        val open = ArrayList<AutoCloseable>()
        fun <T : AutoCloseable> T.kept() = also { synchronized(open) { open += it } }
        try {
            return coroutineScope {
                // Le réseau se prépare pendant le calcul du fond.
                val shuttle = async { networks.shuttle().kept() }
                val readers = async { List(Readers) { PoseReader(networks.people().kept(), networks.body().kept()) } }
                val reference = video.at(setup.reference) ?: throw AnalystFailure(Trouble.Unreadable)
                detector.background(reference, Stills) { i ->
                    ensureActive()
                    video.at(duration * (i + 0.5) / Stills)
                }
                shuttle.await()
                readers.await()

                val lots = Channel<ShuttleDetector.Lot>(Channel.UNLIMITED)
                repeat(3) { lots.trySend(ShuttleDetector.Lot()) }
                val frames = Channel<Frame>(Channel.UNLIMITED)
                repeat(4) { frames.trySend(Frame(1, 1, 0)) }
                val full = Channel<ShuttleDetector.Lot>(2)
                val poses = Channel<Pair<Frame, Mat3>>(3)
                launch {
                    for (lot in full) {
                        detector.read(lot, shuttle.await())
                        lot.clear()
                        lots.send(lot)
                    }
                }
                val found = ArrayList<PlayerFrame>()
                val tracker = PlayerTracker(map, setup.doubles, width, height)
                val players = launch {
                    for ((frame, correction) in poses) {
                        found += tracker.read(frame.time, correction) { zones -> together(readers.await(), zones, frame) }
                        frames.send(frame)
                    }
                }
                val rest = if (duration > 900) 0.30 else 0.19
                var nextShuttle = 0.0
                var nextPose = 0.0
                var told = -1.0
                var lot = lots.receive()
                var spare = frames.receive()
                video.each({ it in 0.0..duration && (it >= nextShuttle || it >= nextPose) }, { spare }) { frame ->
                    ensureActive()
                    var free: Frame? = frame
                    if (frame.time >= nextShuttle) {
                        nextShuttle = frame.time + 1.0 / 32
                        detector.observe(frame, lot)
                        if (lot.full) {
                            full.send(lot)
                            lot = lots.receive()
                        }
                    }
                    // Sans repère commun avec l’image de réglage, une position au sol serait fausse.
                    if (frame.time >= nextPose && !detector.lost) {
                        nextPose = frame.time + rest
                        poses.send(frame to detector.correction)
                        free = null
                    }
                    spare = free ?: frames.receive()
                    if (frame.time - told >= maxOf(0.4, duration / 500)) {
                        told = frame.time
                        progress(frame.time / duration)
                        cool()
                    }
                }
                full.send(lot)
                full.close()
                poses.close()
                players.join()
                found
            }
        } finally {
            // Tous les calculs sont finis ou arrêtés ici.
            open.forEach { runCatching { it.close() } }
        }
    }

    private suspend fun together(readers: List<PoseReader>, zones: List<Square>, frame: Frame): List<List<List<Ankle>>> = coroutineScope {
        val next = AtomicInteger()
        val results = arrayOfNulls<List<List<Ankle>>>(zones.size)
        readers.map { reader ->
            async {
                while (true) {
                    val i = next.getAndIncrement()
                    if (i >= zones.size) break
                    results[i] = reader.read(frame, zones[i])
                }
            }
        }.awaitAll()
        results.map { it.orEmpty() }
    }

    /** Laisse refroidir le téléphone avant qu’Android ne ferme l’app. */
    private suspend fun cool() {
        if (Build.VERSION.SDK_INT < 29) return
        val power = context.getSystemService(PowerManager::class.java) ?: return
        while (power.currentThermalStatus >= PowerManager.THERMAL_STATUS_CRITICAL) delay(5_000)
    }

    override fun close() {
        closed = true
        // Une lecture en cours finit d’abord : fermer sous elle ferait planter le décodeur.
        if (turn.tryLock()) stills.close() else late()
    }

    @OptIn(kotlinx.coroutines.DelicateCoroutinesApi::class)
    private fun late() {
        kotlinx.coroutines.GlobalScope.launch(work) { turn.withLock { stills.close() } }
    }

    private companion object {
        /**
         * Images du fond. Avec les neuf de l’iPhone, une joueuse restée au même endroit assombrissait une
         * lettre peinte au sol, ensuite prise pour le volant.
         */
        const val Stills = 15

        /** Deux lectures de zones à la fois, deux fils chacune : le meilleur réglage mesuré. */
        const val Readers = 2
    }
}
