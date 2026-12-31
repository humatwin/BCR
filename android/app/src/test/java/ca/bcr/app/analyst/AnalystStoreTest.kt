package ca.bcr.app.analyst

import ca.bcr.app.Loop
import ca.bcr.app.account.Follower
import ca.bcr.app.account.Mode
import ca.bcr.app.lost
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

/** Droits, débit et parcours d’une analyse. Une analyse payée ne se perd pas et ne coûte jamais deux fois. */
class AnalystStoreTest {
    @get:Rule internal val loop = Loop()
    private val server get() = loop.server
    private val wallet get() = server.wallet
    private val store get() = loop.services.analyst
    private val state get() = store.state.value
    private val account get() = loop.services.account
    private val dots = listOf(ShuttleDot(1.0, FloorPoint(0.5, 0.5), 0.9))
    private var made = 0

    @After fun clean() = runBlocking { server.users.toList().forEach { store.erase(it.id) } }

    private fun signIn(email: String = "jo@exemple.ca"): String = runBlocking {
        val user = server.users.firstOrNull { it.email == email } ?: server.user(email, "motdepasse", true, "athlete")
        account.start()
        account.signIn(email, "motdepasse", Mode.Athlete, Follower.Parent, "fr")
        account.finish()
        load()
        user.id
    }

    private fun load() {
        store.load()
        loop.until { state.rights != null && !state.busy }
    }

    private fun report() = Fixtures.sample.copy(id = "00000000-0000-4000-9000-%012d".format(++made))
    private fun unlock(user: String, report: AnalystReport) = runBlocking { store.unlock(user, report, dots) }

    // Droits

    @Test fun rightsFollowTheServersOrder() {
        val none = ca.bcr.app.shop.Rights("j")
        assertFalse(none.canAnalyze)
        assertEquals("trial", none.copy(free = true, credits = 2).source)
        assertEquals("credit", none.copy(credits = 2).source)
        assertEquals("included", none.copy(member = true, plan = "monthly", remaining = 1, credits = 2).source)
        assertEquals("Forfait épuisé.", "credit", none.copy(member = true, plan = "monthly", credits = 2).source)
        assertFalse(none.copy(member = true, plan = "monthly").canAnalyze)
        assertEquals("included", none.copy(unlimited = true).source)
    }

    @Test fun aGuestAsksNothing() {
        runBlocking { account.start(); account.continueAsGuest() }
        store.load()
        loop.settle()
        assertEquals(0, server.count("bcr_analyst_wallet_v1"))
    }

    // Débit

    @Test fun aReportCostsOneAnalysisAndStaysOnThePhone() {
        wallet.credits = 2
        val user = signIn()
        val report = report()
        assertTrue(unlock(user, report))
        assertEquals(1, wallet.credits)
        assertEquals(listOf(report), state.reports)
        assertNull(state.pending)
        assertEquals(1, state.rights?.credits)
        assertEquals("Le serveur ne reçoit que l’identifiant et la source.", setOf("p_report", "p_source"), server.calls.last { it.name == "bcr_analyst_wallet_v1" }.body.keys)
        assertEquals(1, runBlocking { store.track(report.id) }.size)
    }

    @Test fun aLostAnswerIsTakenUpWithoutASecondDebit() {
        wallet.credits = 2
        val user = signIn()
        val report = report()
        server.after = lost("bcr_analyst_wallet_v1")
        assertFalse(unlock(user, report))
        assertEquals(Trouble.Unavailable, state.trouble)
        assertEquals(report, state.pending)
        assertTrue(state.reports.isEmpty())
        server.after = {}
        load()
        assertEquals(report, runBlocking { store.recover() })
        assertEquals(1, wallet.credits)
        assertEquals(listOf(report), state.reports)
        assertNull(state.pending)
    }

    @Test fun nothingIsKeptWhenNoAnalysisIsLeft() {
        val user = signIn()
        val report = report()
        assertFalse(unlock(user, report))
        assertEquals(Trouble.Used, state.trouble)
        assertNull(state.pending)
        assertTrue(state.reports.isEmpty())
        assertTrue(runBlocking { store.track(report.id) }.isEmpty())
    }

    @Test fun aFullPhoneIsNeverDebited() {
        wallet.credits = 1
        val user = signIn()
        loop.secrets.failWrites = true
        assertFalse(unlock(user, report()))
        assertEquals(Trouble.Storage, state.trouble)
        assertEquals(1, wallet.credits)
        loop.secrets.failWrites = false
    }

    @Test fun accountsNeverShareReports() {
        wallet.credits = 2
        val first = signIn()
        assertTrue(unlock(first, report()))
        runBlocking { account.signOut(erase = false) }
        loop.until { state.reports.isEmpty() && state.rights == null }
        signIn("lea@exemple.ca")
        assertTrue(state.reports.isEmpty())
        assertFalse("Un rapport calculé pour un autre compte.", unlock(first, report()))
        assertEquals(1, wallet.credits)
    }

    @Test fun anErasedAccountLeavesNothing() {
        wallet.credits = 1
        val user = signIn()
        val report = report()
        // Effacement pendant le débit : la réponse tardive ne réécrit rien.
        server.after = { if (it.name == "bcr_analyst_wallet_v1" && "p_report" in it.body) runBlocking { store.erase(user) } }
        assertFalse(unlock(user, report))
        assertTrue(loop.secrets.values.keys.none { it.startsWith("analyst.") })
        assertTrue(runBlocking { store.track(report.id) }.isEmpty())
    }

    @Test fun aRemovedReportStaysRemoved() {
        wallet.credits = 1
        val user = signIn()
        val report = report()
        unlock(user, report)
        store.remove(report.id)
        loop.until { state.reports.isEmpty() }
        load()
        assertTrue(state.reports.isEmpty())
    }

    // Parcours

    private inner class Video : Footage {
        override val uri = "content://essai/1"
        override val duration = 60.0
        override val aspect = 16.0 / 9
        var lines: List<FloorPoint>? = CourtMap.Initial
        var report = report()
        var trouble: Trouble? = null
        var gate: CompletableDeferred<Unit>? = null
        var closed = false
        var asked: AnalystSetup? = null
        override suspend fun still(time: Double) = Still(null, time)
        override suspend fun corners(still: Still) = lines
        override suspend fun analyze(setup: AnalystSetup, progress: (Double) -> Unit): Analysis {
            asked = setup
            progress(0.5)
            gate?.await()
            trouble?.let { throw AnalystFailure(it) }
            return Analysis(report, dots)
        }
        override fun close() { closed = true }
    }

    private val video = Video()
    private val model by lazy { AnalystViewModel(store, account.state) { video } }
    private val step get() = model.step.value

    private fun toCourt() {
        model.choose(video.uri)
        loop.until { step is Step.Court }
    }

    @Test fun aCompleteAnalysisOpensItsReport() {
        wallet.free = true
        signIn()
        toCourt()
        assertTrue("Lignes trouvées : à vérifier d’un coup d’œil.", (step as Step.Court).confirmed)
        model.analyze()
        loop.until { model.opened.value != null }
        assertEquals(video.report.id, model.opened.value)
        assertFalse(wallet.free)
        assertEquals(Step.Choose, step)
        assertTrue(video.closed)
    }

    @Test fun theCourtMustBeConfirmedAfterAChange() {
        wallet.free = true
        signIn()
        toCourt()
        model.place(0, FloorPoint(0.36, 0.36))
        model.analyze()
        loop.settle()
        assertTrue(step is Step.Court)
        model.place(1, FloorPoint(9.0, -9.0))
        assertEquals(FloorPoint(1.15, -0.15), (step as Step.Court).setup.corners[1])
        model.place(1, FloorPoint(0.1, 0.36))
        model.confirm(true)
        assertFalse("Un terrain impossible ne se confirme pas.", (step as Step.Court).confirmed)
    }

    @Test fun changesOfSideStayApart() {
        signIn()
        toCourt()
        model.addChange(20.0); model.addChange(20.5); model.addChange(0.2); model.addChange(40.0)
        assertEquals(listOf(20.0, 40.0), (step as Step.Court).setup.changes)
        model.removeChange(20.0)
        assertEquals(listOf(40.0), (step as Step.Court).setup.changes)
    }

    @Test fun aFailedAnalysisIsFreeAndKeepsTheCourt() {
        wallet.free = true
        signIn()
        video.trouble = Trouble.ShuttleLost
        toCourt()
        model.analyze()
        loop.until { model.trouble.value != null }
        assertEquals(Trouble.ShuttleLost, model.trouble.value)
        assertTrue(step is Step.Court)
        assertTrue(wallet.free)
    }

    @Test fun anUnsupportedPhoneIsNeverDebited() {
        wallet.free = true
        signIn()
        video.trouble = Trouble.Unsupported
        toCourt()
        model.analyze()
        loop.until { model.trouble.value != null }
        assertEquals(Step.Choose, step)
        assertTrue(wallet.free)
        assertTrue(video.closed)
    }

    @Test fun anIncompleteReportIsAnnouncedBeforeTheDebit() {
        wallet.credits = 1
        signIn()
        // Bien trop peu d’échanges pour une si longue vidéo.
        video.report = video.report.copy(duration = 10_000.0)
        assertTrue(video.report.needsConfirmation(state.rights!!))
        assertFalse("Rien à protéger avec l’illimité.", video.report.needsConfirmation(state.rights!!.copy(unlimited = true)))
        toCourt()
        model.analyze()
        loop.until { step is Step.Partial }
        assertEquals(1, wallet.credits)
        model.adjust()
        assertTrue(step is Step.Court)
        assertEquals("Refuser ne coûte rien.", 1, wallet.credits)
        model.confirm(true)
        model.analyze()
        loop.until { step is Step.Partial }
        model.openPartial()
        loop.until { model.opened.value != null }
        assertEquals(0, wallet.credits)
    }

    @Test fun leavingStopsTheAnalysisWithoutADebit() {
        wallet.free = true
        signIn()
        video.gate = CompletableDeferred()
        toCourt()
        model.analyze()
        loop.until { (step as? Step.Running)?.progress == 0.5 }
        model.cancel()
        video.gate!!.complete(Unit)
        loop.settle()
        assertEquals(Step.Choose, step)
        assertTrue(wallet.free)
        assertTrue(video.closed)
    }

    @Test fun anotherAccountNeverGetsTheVideo() {
        wallet.free = true
        signIn()
        toCourt()
        runBlocking { account.signOut(erase = false) }
        loop.until { step == Step.Choose }
        assertTrue(video.closed)
    }

    // Rapport

    private fun view(id: String) = AnalystReportViewModel(store, { video }, id) { java.io.File("src/main/assets/analyst/sample.json").readText() }

    @Test fun aNewReportKeepsItsVideoAndTrail() {
        wallet.free = true
        signIn()
        toCourt()
        model.analyze()
        loop.until { model.opened.value != null }
        val report = view(video.report.id)
        loop.until { report.state.value.dots.isNotEmpty() }
        assertEquals(video.uri, report.state.value.video)
        assertEquals(video.report, report.state.value.report)
        store.remove(video.report.id)
        loop.until { report.state.value.missing }
    }

    @Test fun onlyTheSameVideoCanBeAttached() {
        wallet.credits = 1
        val user = signIn()
        val kept = report().copy(duration = 61.0)
        unlock(user, kept)
        val report = view(kept.id)
        loop.until { report.state.value.report != null }
        assertNull(report.state.value.video)
        report.attach("content://essai/2")
        loop.until { report.state.value.mismatch }
        assertNull(report.state.value.video)
        assertEquals("Relire ne débite rien.", 0, wallet.credits)
    }

    @Test fun theSampleOpensWithoutAnAccount() {
        val report = view(AnalystReportViewModel.Sample)
        loop.until { report.state.value.report != null }
        assertEquals(Fixtures.sample, report.state.value.report)
        assertEquals(0, server.count("bcr_analyst_wallet_v1"))
    }

    @Test fun theTrailStopsWhenTheShuttleIsLost() {
        val track = listOf(0.0, 0.03, 0.06, 0.09, 0.30, 0.33).map { ShuttleDot(it, FloorPoint(it, 0.0), 1.0) }
        assertEquals(listOf(0.09, 0.06, 0.03, 0.0), trail(track, 0.1).map { it.time })
        assertTrue("Plus vu depuis trop longtemps.", trail(track, 0.2).isEmpty())
        assertEquals(listOf(0.33, 0.30), trail(track, 0.34).map { it.time })
        assertTrue(trail(emptyList(), 1.0).isEmpty())
    }

    @Test fun theTrailFollowsTheFrameOnScreen() {
        val frame = ShownFrame()
        frame.announce(100, 1.0); frame.announce(200, 1.04); frame.announce(300, 1.08)
        assertEquals("Annoncée, pas encore montrée.", 0.0, frame.at(50), 0.0)
        assertEquals(1.04, frame.at(250), 0.0)
        assertEquals("La dernière image reste à l’écran.", 1.08, frame.at(900), 0.0)
        frame.announce(1_000, 0.2)
        assertEquals("Retour en arrière.", 0.2, frame.at(1_000), 0.0)
    }
}
