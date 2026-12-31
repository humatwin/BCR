package ca.bcr.app.analyst

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ca.bcr.app.account.AccountState
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** Étapes d’une analyse, de la vidéo choisie au rapport. */
internal sealed interface Step {
    data object Choose : Step
    data object Opening : Step

    data class Court(
        val duration: Double,
        val aspect: Double,
        val still: Still,
        val setup: AnalystSetup = AnalystSetup(),
        val confirmed: Boolean = false,
    ) : Step {
        val valid: Boolean get() = CourtMap.of(setup.corners) != null
        val low: Boolean get() = LowCamera.applies(setup.corners, aspect)
    }

    data class Running(val progress: Double) : Step

    /** Résultat trop incomplet pour être débité sans le dire. */
    data class Partial(val report: AnalystReport) : Step
    data object Saving : Step
}

internal class AnalystViewModel(
    private val store: AnalystStore,
    private val account: StateFlow<AccountState>,
    private val source: FootageSource,
) : ViewModel() {
    val state = store.state
    private val current = MutableStateFlow<Step>(Step.Choose)
    val step = current.asStateFlow()
    private val issue = MutableStateFlow<Trouble?>(null)
    val trouble = issue.asStateFlow()
    private val ready = MutableStateFlow<String?>(null)

    /** Rapport à ouvrir, une seule fois. */
    val opened = ready.asStateFlow()

    private var footage: Footage? = null
    private var court: Step.Court? = null
    private var dots: List<ShuttleDot> = emptyList()
    private var job: Job? = null
    private var stills: Job? = null

    /** Vidéo du dernier rapport ouvert, pour le relire sans la choisir de nouveau. */
    var replay: Pair<String, String?>? = null
        private set

    init {
        viewModelScope.launch {
            var first = true
            account.map { it.user }.distinctUntilChanged().collect {
                // Un autre compte ne reçoit jamais la vidéo ni le rapport du précédent.
                if (!first) cancel()
                first = false
            }
        }
    }

    fun load() {
        if (current.value == Step.Choose) store.load()
    }

    fun choose(uri: String) {
        if (current.value != Step.Choose) return
        issue.value = null
        current.value = Step.Opening
        job = viewModelScope.launch {
            attempt {
                val video = source.open(uri).also { footage = it }
                val still = video.still(0.0)
                val found = video.corners(still)
                val setup = AnalystSetup(corners = found ?: CourtMap.Initial, reference = still.time)
                court = Step.Court(video.duration, video.aspect, still, setup, confirmed = found != null)
                current.value = court!!
            }
        }
    }

    /** Autre image sous les repères, pour vérifier le terrain à un autre moment. */
    fun look(time: Double) {
        val video = footage ?: return
        stills?.cancel()
        stills = viewModelScope.launch {
            try {
                val still = video.still(time)
                edit { copy(still = still) }
            } catch (_: AnalystFailure) {
                // L’image précédente reste affichée.
            }
        }
    }

    fun place(corner: Int, point: FloorPoint) = edit {
        val inside = FloorPoint(point.x.coerceIn(-Margin, 1 + Margin), point.y.coerceIn(-Margin, 1 + Margin))
        copy(
            setup = setup.copy(corners = setup.corners.mapIndexed { i, old -> if (i == corner) inside else old }, reference = still.time),
            confirmed = false,
        )
    }

    fun nudge(corner: Int, dx: Double, dy: Double) {
        (current.value as? Step.Court)?.let { place(corner, it.setup.corners[corner] + FloorPoint(dx, dy)) }
    }

    fun confirm(value: Boolean) = edit { copy(confirmed = value && valid) }
    fun doubles(value: Boolean) = edit { copy(setup = setup.copy(doubles = value)) }
    fun near(value: Boolean) = edit { copy(setup = setup.copy(near = value)) }

    fun canChange(time: Double): Boolean = court?.let { now ->
        time >= 1 && now.duration - time >= 1 && now.setup.changes.none { kotlin.math.abs(it - time) < 1 }
    } == true

    fun addChange(time: Double) {
        if (canChange(time)) edit { copy(setup = setup.copy(changes = (setup.changes + time).sorted())) }
    }

    fun removeChange(time: Double) = edit { copy(setup = setup.copy(changes = setup.changes - time)) }

    fun analyze() {
        val video = footage ?: return
        val now = current.value as? Step.Court ?: return
        val user = account.value.user ?: return
        val rights = state.value.rights ?: return
        if (!now.valid || !now.confirmed) return
        issue.value = null
        current.value = Step.Running(0.0)
        job = viewModelScope.launch {
            attempt {
                val result = video.analyze(now.setup) { part ->
                    current.update { if (it is Step.Running) Step.Running(part.coerceIn(0.0, 1.0)) else it }
                }
                dots = result.dots
                // Rien dans l’archive ni dans la file de débit avant la confirmation.
                if (result.report.needsConfirmation(rights)) current.value = Step.Partial(result.report)
                else finish(user, result.report)
            }
        }
    }

    fun openPartial() {
        val report = (current.value as? Step.Partial)?.report ?: return
        val user = account.value.user ?: return
        current.value = Step.Saving
        job = viewModelScope.launch { finish(user, report) }
    }

    /** Retour au terrain, sans rien débiter. */
    fun adjust() {
        if (current.value !is Step.Partial) return
        dots = emptyList()
        current.value = court?.copy(confirmed = false)?.also { court = it } ?: Step.Choose
    }

    fun recover() {
        if (current.value != Step.Choose || state.value.busy) return
        current.value = Step.Saving
        job = viewModelScope.launch {
            val report = store.recover()
            current.value = Step.Choose
            if (report != null) ready.value = report.id
        }
    }

    /** Arrête tout avant l’enregistrement. Un débit déjà parti se termine toujours. */
    fun cancel() {
        if (current.value == Step.Saving) return
        job?.cancel()
        clear()
    }

    fun remove(id: String) = store.remove(id)

    fun shown() {
        ready.value = null
    }

    private suspend fun finish(user: String, report: AnalystReport) {
        current.value = Step.Saving
        val kept = store.unlock(user, report, dots)
        if (kept) {
            replay = report.id to footage?.uri
            ready.value = report.id
        }
        clear()
    }

    private suspend fun attempt(block: suspend () -> Unit) {
        try {
            block()
        } catch (stop: CancellationException) {
            throw stop
        } catch (failure: AnalystFailure) {
            issue.value = failure.trouble
            // Le terrain placé reste, pour corriger sans tout recommencer.
            val again = court.takeIf { failure.trouble == Trouble.Insufficient || failure.trouble == Trouble.ShuttleLost }
            if (again == null) clear() else current.value = again
        }
    }

    private fun edit(change: Step.Court.() -> Step.Court) =
        current.update { step -> if (step is Step.Court) step.change().also { court = it } else step }

    private fun clear() {
        stills?.cancel()
        footage?.close()
        footage = null
        court = null
        dots = emptyList()
        current.value = Step.Choose
    }

    override fun onCleared() {
        footage?.close()
    }

    companion object {
        /** Marge autour de l’image, pour un coin du terrain coupé par le cadrage. */
        const val Margin = 0.15
    }
}
