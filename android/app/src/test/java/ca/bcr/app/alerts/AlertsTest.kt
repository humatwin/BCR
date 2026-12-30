package ca.bcr.app.alerts

import ca.bcr.app.FakeClips
import ca.bcr.app.FakeSport
import ca.bcr.app.Loop
import ca.bcr.app.account.Follower
import ca.bcr.app.account.Mode
import ca.bcr.app.data.Failure
import ca.bcr.app.home.Announcement
import ca.bcr.app.rankings.Board
import java.time.LocalDateTime
import java.time.ZoneId
import java.util.concurrent.CountDownLatch
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test

class AlertsTest {
    @get:Rule internal val loop = Loop()
    private val phone get() = loop.phone
    private val server get() = loop.server
    private val store get() = loop.services.alerts
    private val account get() = loop.services.account
    private var leader = 1
    private var rank = 7
    private var news = listOf("a1")
    private var journal: String? = null

    private fun montreal(text: String) = LocalDateTime.parse(text).atZone(ZoneId.of("America/Toronto")).toInstant().toEpochMilli()

    @Before fun start() {
        loop.time.set(montreal("2026-12-27T12:00"))
        server.before = { call ->
            when (call.name) {
                "bcr_rankings_v1" -> """{"board":"OM","items":[{"kind":"player","rank":1,"id_bcr":"${FakeSport.id(leader)}","name":"x","rating":1900.4}]}"""
                "bcr_ranking_position_v1" -> """{"snapshot":"s","as_of":"2026-12-20","province":"QC","pools":[{"pool":"singles","board":"MS"}],
                    "positions":[{"board":"MS","scope":"province","area":"QC","age":null,"rank":$rank,"previous_rank":9,"of":60}],"national":[]}"""
                "bcr_home_announcements_v1" -> """{"items":[${news.joinToString(",") { """{"id":"$it","title":"t"}""" }}]}"""
                "bcr_journal_home_v1" -> """{"next":null,"latest":$journal}"""
                else -> null
            }?.let { 200 to it }
        }
    }

    private fun guest() = runBlocking {
        account.start()
        account.continueAsGuest()
        loop.until { store.state.value.owner == "guest" }
    }

    private fun signIn(email: String = "jo@exemple.ca", player: Int = 7): String = runBlocking {
        val user = server.users.firstOrNull { it.email == email } ?: server.user(email, "motdepasse", true, "athlete")
        user.athlete = FakeSport.id(player)
        account.start()
        account.signIn(email, "motdepasse", Mode.Athlete, Follower.Parent, "fr")
        account.finish()
        loop.until { store.state.value.owner == user.id }
        user.id
    }

    private fun set(topic: Topic, on: Boolean) {
        store.set(topic, on)
        loop.until {
            val alerts = store.state.value.alerts
            (topic in alerts.enabled) == on && (!on || !phone.permitted || alerts.started(topic))
        }
    }

    /** Passage suivant, en plein jour sauf si [hours] est donné. */
    private fun later(hours: Int? = null) {
        loop.time.addAndGet((hours ?: 3) * 3_600_000L)
        if (hours == null && Alerts.quiet(loop.time.get())) loop.time.addAndGet(10 * 3_600_000L)
        runBlocking { store.check(AlertStore.Every) }
    }

    @Test fun nothingHappensUntilAPersonChooses() {
        guest()
        later()
        assertEquals(emptyList<String>(), server.names())
        assertFalse(phone.scheduled)
    }

    @Test fun aNewLeaderIsAnnouncedOnce() {
        guest()
        set(Topic.Leader, true)
        assertTrue(phone.scheduled)
        assertEquals("le premier relevé est muet", 0, phone.posted.size)
        leader = 2
        runBlocking { store.check(AlertStore.Every) }
        assertEquals("pas deux relevés de suite", 1, server.count("bcr_rankings_v1"))
        later()
        later()
        assertEquals(listOf(Notice.Leader(Board.OM, 1900.4)), phone.posted.toList())
        // Une autre discipline repart d’un relevé muet.
        store.choose(Board.WS)
        leader = 5
        loop.until { store.state.value.alerts.leader == FakeSport.id(5) }
        later()
        assertEquals(1, phone.posted.size)
        set(Topic.Leader, false)
        assertFalse(phone.scheduled)
        leader = 6
        later()
        assertEquals(1, phone.posted.size)
    }

    @Test fun nightNewsWaitsForTheMorning() {
        guest()
        set(Topic.Leader, true)
        leader = 2
        loop.time.set(montreal("2026-12-27T22:00"))
        val calls = server.names().size
        later(0)
        later(9)
        assertEquals("aucune lecture la nuit", calls, server.names().size)
        assertEquals(0, phone.posted.size)
        loop.time.set(montreal("2026-12-28T08:00"))
        later(0)
        assertEquals(1, phone.posted.size)
        // Un thème activé la nuit prend tout de même son point de départ.
        loop.time.set(montreal("2026-12-28T23:00"))
        set(Topic.News, true)
        assertNotNull(store.state.value.alerts.news)
        assertEquals(1, phone.posted.size)
    }

    @Test fun quietHoursFollowMontrealAcrossClockChanges() {
        for (day in listOf("2026-03-07", "2026-03-08", "2026-10-31", "2026-11-01", "2026-07-01")) {
            assertFalse(day, Alerts.quiet(montreal("${day}T21:59")))
            assertTrue(day, Alerts.quiet(montreal("${day}T22:00")))
            assertTrue(day, Alerts.quiet(montreal("${day}T07:59")))
            assertFalse(day, Alerts.quiet(montreal("${day}T08:00")))
        }
    }

    @Test fun announcementsAndTheJournalNeverRepeat() {
        guest()
        set(Topic.News, true)
        news = listOf("a2", "a1")
        later()
        news = listOf("a1")
        later()
        news = listOf("a2", "a1")
        later()
        assertEquals(listOf(Notice.News("a2")), phone.posted.toList())
        phone.posted.clear()
        journal = """{"month":"2027-01-01","month_name":{"fr":"janvier","en":"January"},"title":{"fr":"t","en":"t"},"fresh":true}"""
        later()
        later()
        assertEquals(listOf("2027-01-01"), phone.posted.map { it.item })
        assertFalse((phone.posted.single() as Notice.Journal).featured)
        journal = """{"month":"2027-02-01","title":{"fr":"t","en":"t"},"fresh":false}"""
        later()
        assertEquals("une vieille édition ne s’annonce pas", 1, phone.posted.size)
    }

    @Test fun anAnnouncementForAMissingFeatureSendsNoAlert() {
        guest()
        set(Topic.News, true)
        news = listOf(Announcement.Analyst, "a1")
        later()
        assertEquals(0, phone.posted.size)
        news = listOf(Announcement.Analyst, "a2", "a1")
        later()
        assertEquals(listOf(Notice.News("a2")), phone.posted.toList())
    }

    @Test fun climbingIsAnnouncedForTheOwnProfileOnly() {
        signIn()
        set(Topic.Progress, true)
        rank = 9
        later()
        assertEquals("un recul reste muet", 0, phone.posted.size)
        rank = 4
        later()
        val notice = phone.posted.single() as Notice.Climb
        assertEquals("QC" to 4, notice.place.province to notice.place.spot.rank)
        assertTrue(FakeSport.name(7).startsWith(notice.name) && notice.name.isNotEmpty())
        later()
        assertEquals(1, phone.posted.size)
    }

    @Test fun anotherProfileStartsFromItsOwnRanks() {
        val (first, _) = Alerts(profile = "a", ranks = mapOf("MS.CA" to 50)).climb("b", emptyList())
        assertEquals(emptyMap<String, Int>(), first.ranks)
        assertEquals("b", first.profile)
    }

    @Test fun choicesStayWithTheirAccount() {
        val user = signIn()
        set(Topic.Leader, true)
        runBlocking { account.signOut(erase = false) }
        loop.until { store.state.value.owner == null }
        assertFalse(phone.scheduled)
        leader = 2
        later()
        assertEquals(0, phone.posted.size)
        signIn("lu@exemple.ca", 8)
        assertEquals(emptySet<Topic>(), store.state.value.alerts.enabled)
        runBlocking { account.signOut(erase = false) }
        signIn()
        assertEquals(setOf(Topic.Leader), store.state.value.alerts.enabled)
        runBlocking { account.signOut(erase = true) }
        assertNull(loop.secrets.values["alerts.$user"])
        assertNull(loop.secrets.values["widget"])
    }

    @Test fun oneFailureNeverHidesTheOthersNorLosesNews() {
        guest()
        server.clips.published = 1
        set(Topic.Leader, true)
        set(Topic.Video, true)
        leader = 2
        server.clips.published = 2
        val answer = server.before
        server.before = { if (it.name == "bcr_rankings_v1") 500 to "{}" else answer(it) }
        later()
        assertEquals(1, phone.posted.size)
        server.before = answer
        later()
        assertTrue(phone.posted.last() is Notice.Leader)
        // Sans repère gardé, se taire vaut mieux que se répéter à chaque passage.
        phone.posted.clear()
        leader = 3
        loop.secrets.failWrites = true
        later()
        assertEquals(0, phone.posted.size)
        loop.secrets.failWrites = false
        later()
        assertEquals(1, phone.posted.size)
    }

    @Test fun erasingNeverWaitsForASlowServer() {
        guest()
        set(Topic.Leader, true)
        val reached = CountDownLatch(1)
        val release = CountDownLatch(1)
        val answer = server.before
        server.before = {
            if (it.name == "bcr_rankings_v1") {
                reached.countDown()
                release.await()
            }
            answer(it)
        }
        leader = 2
        loop.time.addAndGet(AlertStore.Every)
        CoroutineScope(Dispatchers.Default).launch { store.check(AlertStore.Every) }
        reached.await()
        runBlocking { store.erase(null) }
        release.countDown()
        loop.settle()
        assertEquals(Alerts(), store.state.value.alerts)
        assertNull(loop.secrets.values["alerts.guest"])
        assertEquals(0, phone.posted.size)
        // Le téléphone reste utilisable ensuite.
        server.before = answer
        set(Topic.Leader, true)
    }

    @Test fun twoChecksAtOnceReadOnce() {
        guest()
        set(Topic.Leader, true)
        leader = 2
        loop.time.addAndGet(AlertStore.Every)
        val before = server.count("bcr_rankings_v1")
        val checks = List(4) { CoroutineScope(Dispatchers.Default).launch { store.check(AlertStore.Every) } }
        runBlocking { checks.forEach { it.join() } }
        assertEquals(before + 1, server.count("bcr_rankings_v1"))
        assertEquals(1, phone.posted.size)
    }

    @Test fun quickTapsApplyInOrder() {
        guest()
        repeat(10) {
            store.set(Topic.Leader, true)
            store.set(Topic.Video, true)
            store.set(Topic.Leader, false)
        }
        loop.until { store.state.value.alerts.run { enabled == setOf(Topic.Video) && videos != null } }
        loop.settle()
        assertEquals(setOf(Topic.Video), store.state.value.alerts.enabled)
        assertEquals(0, phone.posted.size)
    }

    @Test fun withoutPermissionNothingIsRead() {
        guest()
        phone.permitted = false
        set(Topic.Leader, true)
        later()
        assertEquals(0, server.count("bcr_rankings_v1"))
    }

    @Test fun theWidgetSummaryFollowsTheOpenAccount() {
        phone.widget = true
        signIn()
        assertTrue("un widget suffit à relever", phone.scheduled)
        runBlocking { store.check(AlertStore.Every) }
        val summary = runBlocking { loop.services.summary.read() }!!
        assertEquals(FakeSport.id(7), summary.player)
        assertEquals(7 to 9, summary.bcr.first().rank to summary.bcr.first().previous)
        assertEquals("QC", summary.bcr.first().province)
        assertFalse("aucun nom gardé", FakeSport.name(7) in loop.secrets.values.getValue("widget"))
        runBlocking { account.signOut(erase = false) }
        loop.until { "widget" !in loop.secrets.values }
        assertTrue(phone.drawn >= 2)
        assertFalse(phone.scheduled)
    }

    @Test fun onlyKnownDestinationsAreAccepted() {
        val event = "0a341806-b0fe-4c76-821b-6872a3fde901"
        assertEquals(Target.Me, Target.of("Progress", "n’importe quoi"))
        assertEquals(Target.Rankings(Board.WS), Target.of("Leader", "WS"))
        assertEquals(Target.Rankings(Board.OM), Target.of("Leader", "../WS"))
        assertEquals(Target.Video(FakeClips.id(1)), Target.of("Video", FakeClips.id(1)))
        assertEquals(Target.Edition("2026-12-01"), Target.of("News", "2026-12-01"))
        assertEquals(Target.News(event), Target.of("News", event))
        for ((topic, item) in listOf("Video" to "https://exemple.ca", "News" to "2026-12-02", "News" to null, "Autre" to "x", null to null)) {
            assertNull("$topic $item", Target.of(topic, item))
        }
    }
}
