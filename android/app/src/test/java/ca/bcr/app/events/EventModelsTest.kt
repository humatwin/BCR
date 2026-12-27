package ca.bcr.app.events

import ca.bcr.app.FakeEvents
import ca.bcr.app.FakeEvents.event
import ca.bcr.app.FakeEvents.today
import ca.bcr.app.FakeSport
import ca.bcr.app.Loop
import ca.bcr.app.account.Follower
import ca.bcr.app.account.Mode
import ca.bcr.app.data.Failure
import ca.bcr.app.live.LiveViewModel
import ca.bcr.app.live.Player
import ca.bcr.app.lost
import java.time.LocalDate
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class EventModelsTest {
    @get:Rule internal val loop = Loop()
    private val server get() = loop.server
    private var now: LocalDate = today

    @After fun silence() { FakeEvents.live = null }

    private fun calendar() = EventsViewModel(loop.rig.client) { now }
    private fun known(n: Int, from: Long, to: Long) = EventSummary(event(n), "Titre $n", "${today.plusDays(from)}", "${today.plusDays(to)}")
    private fun open(n: Int, known: EventSummary? = null) =
        EventViewModel(loop.rig.client, loop.services.people, event(n), known, loop.time::get) { now }.also { it.show() }
    private fun asked(name: String, key: String) =
        synchronized(server.calls) { server.calls.filter { it.name == name }.map { it.body[key]?.jsonPrimitive?.contentOrNull } }

    @Test fun mainCircuitsOpenFirstAndSearchWaitsForAPause() {
        val model = calendar()
        model.show()
        loop.until { model.results.value.items.size == 5 }
        assertNull(model.results.value.next)
        model.type("o")
        loop.advance(400)
        loop.settle()
        assertEquals("une lettre ne cherche rien", 1, server.count("bcr_find_events_v3"))
        model.type("om")
        loop.advance(200)
        model.type("omnium")
        loop.advance(300)
        loop.settle()
        assertEquals(1, server.count("bcr_find_events_v3"))
        loop.advance(60)
        loop.until { model.results.value.items.size == 2 }
        assertEquals(listOf(null, "omnium"), asked("bcr_find_events_v3", "p_query"))
        model.choose(Scope.All)
        loop.until { model.results.value.items.size == 50 }
        model.more()
        loop.until { model.results.value.items.size == 61 }
        assertNull(model.results.value.next)
    }

    @Test fun aNewDayReadsTheCalendarAgain() {
        val model = calendar()
        model.show()
        loop.until { model.results.value.head == now }
        model.show()
        loop.settle()
        assertEquals(1, server.count("bcr_find_events_v3"))
        now = now.plusDays(1)
        model.show()
        loop.until { model.results.value.head == now }
        model.star()
        model.type("omnium")
        loop.advance(500)
        loop.settle()
        assertEquals("les favoris restent sur l’appareil", 2, server.count("bcr_find_events_v3"))
    }

    @Test fun pagesOfDeparturesAreReadUntilTheNextOne() {
        server.before = { call ->
            if (call.name != "bcr_find_events_v3") null else {
                val offset = call.body.getValue("p_offset").jsonPrimitive.content.toInt()
                val rows = (offset until offset + 50).joinToString(",") {
                    """{"id":"e$it","title":"t","starts_on":"${today.plusDays(if (it < 70) 1 else -1)}","ends_on":null}"""
                }
                200 to """{"items":[$rows]}"""
            }
        }
        val model = calendar()
        model.show()
        loop.until { model.results.value.items.size == 100 }
        assertEquals(100, model.results.value.next)
        assertEquals(2, server.count("bcr_find_events_v3"))
    }

    @Test fun theLastDayWithMatchesOpensAndIsReadOnce() {
        val model = open(2, known(2, -1, 1))
        loop.until { model.state.value.day != null }
        val state = model.state.value
        assertEquals(3, state.days.size)
        assertEquals("$today", state.selected)
        assertEquals("error", state.day!!.collection!!.state)
        assertEquals(listOf("DX U11 A", "SM U9 A", "SM U19 A"), state.day.draws)
        assertEquals(listOf(true, true, false, false, false, true), state.day.matches.map { it.opens })
        model.select("${today.minusDays(1)}")
        loop.until { model.state.value.day?.matches?.size == 120 }
        model.select("$today")
        assertEquals(6, model.state.value.day!!.matches.size)
        assertEquals("deux pages pour 120 matchs, aucune relecture", 3, server.count("bcr_event_day_v1"))
        assertEquals(0, server.count("bcr_event_v1"))
    }

    @Test fun aNewCollectionRestartsTheDay() {
        val first = today.minusDays(8).toString()
        var pages = 0
        server.before = { call ->
            if (call.name == "bcr_event_day_v1" && call.body.getValue("p_day").jsonPrimitive.content == first) {
                pages++
                val offset = call.body.getValue("p_offset").jsonPrimitive.content.toInt()
                val snapshot = if (pages == 1) "a" else "b"
                200 to """{"snapshot":"$snapshot","next_offset":${if (offset == 0) 1 else null},"items":[{"match":"$snapshot$offset","status":"validated"}]}"""
            } else null
        }
        val model = open(3, known(3, -8, -6))
        loop.until { model.state.value.day != null }
        model.select(first)
        loop.until { model.state.value.day?.day == first }
        assertEquals(listOf("b0", "b1"), model.state.value.day!!.matches.map { it.match })
        assertEquals(4, pages)
    }

    @Test fun aLostDayKeepsTheOthersAndCanBeRetried() {
        val model = open(3, known(3, -8, -6))
        loop.until { model.state.value.day != null }
        server.before = { if (it.name == "bcr_event_day_v1") 500 to "" else null }
        val day = today.minusDays(7).toString()
        model.select(day)
        loop.until { model.state.value.dayFailure is Failure.Http }
        assertEquals(3, model.state.value.days.size)
        server.before = { null }
        model.select(day)
        loop.until { model.state.value.day?.day == day }
        assertNull(model.state.value.dayFailure)
    }

    @Test fun winnersNeedOneRequest() {
        val model = open(4, known(4, -42, -40))
        loop.until { model.state.value.winners != null }
        val winners = model.state.value.winners!!
        assertEquals(listOf("DX U11 A", "SM U9 A", "SM U19 A"), winners.map { it.draw })
        assertEquals(FakeSport.id(7), winners.last().players.single().id)
        assertEquals(1, server.names().count { it.startsWith("bcr_event") })
        loop.until { loop.services.people.faces.value.elite.isNotEmpty() }
        assertEquals("un seul lot pour tous les noms", 1, server.count("bcr_elite_players_v1"))
    }

    @Test fun aLinkReadsTheTournamentFirst() {
        val recent = open(3)
        assertNull(recent.state.value.event)
        loop.until { recent.state.value.day != null }
        assertEquals("Omnium fictif 3", recent.state.value.event!!.title)
        val old = open(4)
        loop.until { old.state.value.winners != null }
        assertEquals("une seule lecture du même tournoi", 2, server.count("bcr_event_v1"))
        val missing = EventViewModel(loop.rig.client, loop.services.people, "00000000-0000-4000-8000-00000000ffff", null).also { it.show() }
        loop.until { (missing.state.value.failure as? Failure.Refused)?.code == "event_unavailable" }
    }

    @Test fun comingBackReadsAgainAfterFiveMinutesWithoutEmptyingTheScreen() {
        val model = open(2, known(2, -1, 1))
        loop.until { model.state.value.day != null }
        loop.settle()
        model.show()
        loop.settle()
        assertEquals(1, server.count("bcr_event_status_v1"))
        loop.time.addAndGet(5 * 60_000)
        server.before = { if (it.name == "bcr_event_status_v1") 500 to "" else null }
        model.show()
        loop.until { server.count("bcr_event_status_v1") == 2 }
        loop.settle()
        assertNull(model.state.value.failure)
        assertEquals(6, model.state.value.day!!.matches.size)
        // Deux semaines plus tard, le même écran devient le palmarès.
        server.before = { null }
        now = now.plusDays(20)
        model.show()
        loop.until { model.state.value.winners != null }
    }

    @Test fun aMatchKeepsItsSidesAndHidesRemovedPlayers() {
        val model = MatchViewModel(loop.rig.client, loop.services.people, MatchRef(event(3), "2026-12-06", "r1-5"))
        loop.until { model.state.value is MatchState.Ready }
        val sheet = (model.state.value as MatchState.Ready).sheet
        assertEquals(listOf(18, 21), sheet.games!!.first())
        assertEquals("B", sheet.winner)
        assertNull(sheet.sides.a.last().shown)
        assertEquals(3, sheet.players.size)
        assertFalse(sheet.correcting)
        val correcting = MatchViewModel(loop.rig.client, loop.services.people, MatchRef(event(3), "2026-12-06", "r1-1"))
        loop.until { (correcting.state.value as? MatchState.Ready)?.sheet?.correcting == true }
    }

    private fun signIn(email: String) = runBlocking {
        server.user(email, "motdepasse", true, "coach")
        loop.rig.store.signIn(email, "motdepasse", Mode.Follower, Follower.Coach, "fr")
        loop.rig.store.finish()
    }

    @Test fun aPlanIsRememberedOnHomeUntilTheAccountLeaves() {
        val mine = loop.services.mine
        signIn("a@exemple.ca")
        loop.until { server.count("bcr_home_events_v1") == 1 }
        val plan = PlanViewModel(loop.rig.client, mine, event(1))
        loop.until { plan.state.value.going == false }
        plan.toggle()
        plan.toggle()
        loop.until { mine.items.value.size == 1 }
        assertTrue(plan.state.value.going!!)
        assertEquals("un double toucher n’envoie qu’une demande", 1, server.count("bcr_event_plan_set_v1"))
        assertEquals("Dans 9 jours", mine.items.value.single().label!!.fr)
        loop.settle()
        val read = server.count("bcr_home_events_v1")
        mine.show()
        loop.settle()
        assertEquals("une lecture vaut une minute", read, server.count("bcr_home_events_v1"))
        // Une coupure garde la rangée, un refus la vide.
        server.before = { if (it.name == "bcr_home_events_v1") 500 to "" else null }
        loop.time.addAndGet(60_000)
        mine.show()
        loop.until { server.count("bcr_home_events_v1") == read + 1 }
        loop.settle()
        assertEquals(1, mine.items.value.size)
        server.before = { null }
        runBlocking { loop.rig.store.signOut(false) }
        loop.until { mine.items.value.isEmpty() }
    }

    @Test fun aRefusedPlanKeepsTheButtonAsItWas() {
        signIn("a@exemple.ca")
        val plan = PlanViewModel(loop.rig.client, loop.services.mine, event(1))
        loop.until { plan.state.value.going == false }
        server.before = { if (it.name == "bcr_event_plan_set_v1") 200 to """{"ok":false,"code":"plans_full","message":{"fr":"Plein","en":"Full"}}""" else null }
        plan.toggle()
        loop.until { (plan.state.value.failure as? Failure.Refused)?.code == "plans_full" }
        assertEquals(false, plan.state.value.going)
        assertFalse(plan.state.value.working)
    }

    @Test fun aGuestHasNoPlansAndAsksNothing() {
        loop.services.mine.show()
        loop.settle()
        assertEquals(0, server.count("bcr_home_events_v1"))
        val plan = PlanViewModel(loop.rig.client, loop.services.mine, event(1))
        loop.settle()
        assertNull(plan.state.value.going)
        plan.toggle()
        loop.settle()
        assertEquals("aucun appel sans session", 0, server.names().count { "plan" in it })
    }

    @Test fun favoriteTournamentsHaveTheirOwnShelf() {
        val item = known(1, 9, 11)
        fun kept() = runBlocking { loop.services.events.items.first() }
        runBlocking { loop.rig.store.continueAsGuest(); loop.rig.store.finish() }
        loop.until { loop.services.events.toggle(item); kept().isNotEmpty() }
        loop.until { loop.secrets.values["events.guest"]?.contains("Titre 1") == true }
        assertNull(loop.secrets.values["favorites.guest"])
    }

    @Test fun aCutDoesNotEndTheLive() {
        FakeEvents.live = FakeEvents.OnAir
        val model = LiveViewModel(loop.rig.client)
        val scope = CoroutineScope(Dispatchers.Main)
        scope.launch { model.follow(15_000) }
        loop.until { model.state.value.banner != null }
        server.after = lost("bcr_live_v1")
        loop.advance(15_000)
        loop.until { !model.state.value.fresh }
        assertNull("sans nouvelle, l’accueil n’annonce rien", model.state.value.banner)
        assertTrue("la vidéo ouverte continue", model.state.value.live != null)
        server.after = {}
        FakeEvents.live = null
        loop.advance(15_000)
        loop.until { model.state.value.fresh && model.state.value.live == null }
        scope.cancel()
    }

    @Test fun onlyASafeVideoPlays() {
        fun live(id: String, status: String = "live") = ca.bcr.app.live.Live("l", "t", id, status)
        assertTrue(live("abcDEF_12-3").watchable)
        assertTrue(live("abcDEF_12-3", "scheduled").watchable)
        assertFalse(live("abcDEF_12-3", "ended").watchable)
        for (bad in listOf("", "court", "abcDEF_12-34", "abc\"><b>123", "éééééééééé1")) assertFalse(bad, live(bad).watchable)
        assertTrue("origin=https://ca.bcr.app\"" in Player.page("abcDEF_12-3", "https://ca.bcr.app"))
        assertTrue(Player.allows("www.youtube-nocookie.com"))
        for (bad in listOf(null, "", "youtube.com.exemple.ca", "fauxyoutube.com")) assertFalse("$bad", Player.allows(bad))
    }
}
