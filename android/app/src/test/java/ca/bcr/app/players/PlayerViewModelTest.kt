package ca.bcr.app.players

import ca.bcr.app.Conflict
import ca.bcr.app.FakeBcr
import ca.bcr.app.FakePlayers
import ca.bcr.app.FakeSport
import ca.bcr.app.Loop
import ca.bcr.app.R
import ca.bcr.app.account.Follower
import ca.bcr.app.account.Mode
import ca.bcr.app.data.Failure
import ca.bcr.app.rankings.Board
import ca.bcr.app.welcome.Message
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class PlayerViewModelTest {
    @get:Rule internal val loop = Loop()
    private val server get() = loop.server
    private val client get() = loop.rig.client
    private val people get() = loop.services.people

    @After fun restore() { FakePlayers.snapshot = "chrono-1" }

    private fun calls(name: String) = server.calls.toList().filter { it.name == name }
    private fun FakeBcr.Call.offset() = body.getValue("p_offset").jsonPrimitive.int

    private fun ready(n: Int = 7) = PlayerViewModel(client, people, FakeSport.id(n)).also { model ->
        loop.until { model.state.value.profile != null && model.state.value.season != null }
    }

    // Fiche

    @Test fun aProfileReadsOnlyWhatTheTabNeeds() {
        val model = ready()
        model.open(Tab.Photos)
        loop.until { model.photos.value.items.size == 7 && model.state.value.badges.isNotEmpty() }
        assertEquals(1, server.count("bcr_profile_v1"))
        assertEquals(0, server.count("bcr_media_url_v1") + server.count("bcr_head_to_head_v1") + server.count("bcr_player_milestones_v1") + server.count("bcr_event_titles_v1"))
        val before = server.count("bcr_profile_timeline_v1")
        model.open(Tab.Progress)
        loop.until { model.state.value.history.complete && !model.state.value.reading && model.state.value.milestones != null }
        // 21 tournois de huit entrées, lus une seule fois par pages de 50.
        assertEquals(listOf(0, 50, 100, 150), calls("bcr_profile_timeline_v1").map { it.offset() })
        assertTrue(before in 1..4)
        assertEquals(FakePlayers.Matches, model.state.value.history.matches.size)
        assertEquals(listOf("top_10", "division_up", "personal_best"), model.state.value.milestones!!.map { it.kind })
        // Revenir sur un onglet ne relit rien.
        val total = server.calls.size
        Tab.entries.filter { it == Tab.Photos || it == Tab.Progress || it == Tab.Ranks }.forEach(model::open)
        loop.settle()
        assertEquals(total, server.calls.size)
    }

    @Test fun matchesComeByWholeTournamentsWithGroupedTitles() {
        val model = ready()
        model.open(Tab.Matches)
        loop.until { model.state.value.titles.isNotEmpty() }
        assertEquals(24, model.state.value.visible.sumOf { it.matches.size })
        assertEquals(4, calls("bcr_event_titles_v1").single().body.getValue("p_events").jsonArray.size)
        assertTrue(model.state.value.more)
        while (model.state.value.more) {
            val shown = model.state.value.visible.size
            model.moreMatches()
            loop.until { !model.state.value.reading && (model.state.value.visible.size > shown || !model.state.value.more) }
        }
        assertEquals(FakePlayers.Matches, model.state.value.visible.sumOf { it.matches.size })
        loop.until { model.state.value.titles.size == FakePlayers.Matches / 6 }
        assertEquals(listOf(0, 50, 100, 150), calls("bcr_profile_timeline_v1").map { it.offset() })
    }

    @Test fun aChangeWhileReadingStartsOver() {
        server.before = { call ->
            if (call.name == "bcr_profile_timeline_v1" && call.offset() == 50 && call.body["p_snapshot"]?.jsonPrimitive?.contentOrNull == "chrono-1") {
                FakePlayers.snapshot = "chrono-2"
                200 to Conflict
            } else null
        }
        val model = PlayerViewModel(client, people, FakeSport.id(7))
        loop.until { model.state.value.profile != null }
        model.open(Tab.Progress)
        loop.until { model.state.value.history.complete }
        assertEquals("chrono-2", model.state.value.history.snapshot)
        assertEquals(FakePlayers.Matches, model.state.value.history.matches.size)
        assertEquals(listOf(0, 50, 0, 50, 100, 150), calls("bcr_profile_timeline_v1").map { it.offset() })
        assertEquals(JsonNull, calls("bcr_profile_timeline_v1")[2].body["p_snapshot"])
    }

    @Test fun aLostPageKeepsTheMatchesAndTheRetryDoesNotSkip() {
        val model = ready(8)
        model.open(Tab.Matches)
        loop.until { model.state.value.titles.isNotEmpty() }
        server.before = { if (it.name == "bcr_profile_timeline_v1") 500 to "" else null }
        while (model.state.value.historyFailure == null) {
            model.moreMatches()
            loop.until { !model.state.value.reading }
        }
        val kept = model.state.value.visible.sumOf { it.matches.size }
        assertTrue(kept >= 24)
        val asked = model.state.value.shown
        server.before = { null }
        model.moreMatches()
        loop.until { !model.state.value.reading && model.state.value.historyFailure == null }
        assertEquals(asked, model.state.value.shown)
        assertTrue(model.state.value.visible.sumOf { it.matches.size } > kept)
    }

    @Test fun aHiddenProfileSaysSoAndAnOutageKeepsTheScreen() {
        val hidden = PlayerViewModel(client, people, FakeSport.id(99))
        loop.until { hidden.state.value.failure != null }
        assertEquals(Message.Local(R.string.player_unavailable), hidden.state.value.failure)
        assertEquals("Rien d’autre n’est demandé.", listOf("bcr_profile_v1"), server.names())
        val model = ready()
        model.choose(Pool.Doubles)
        server.before = { 500 to "" }
        model.load()
        assertTrue(model.state.value.refreshing)
        loop.until { !model.state.value.refreshing }
        assertEquals(FakeSport.name(7), model.state.value.profile?.name)
        assertNull(model.state.value.failure)
        // Une fiche retirée entre-temps disparaît.
        server.before = { if (it.name == "bcr_profile_v1") 200 to """{"ok":false,"code":"unavailable","message":{"fr":"x","en":"x"}}""" else null }
        model.load()
        loop.until { model.state.value.failure != null }
        assertNull(model.state.value.profile)
    }

    @Test fun opponentsAndOneDuel() {
        val model = ready()
        model.open(Tab.HeadToHead)
        loop.until { model.opponents.value.items.size == 30 }
        model.moreOpponents()
        loop.until { model.opponents.value.items.size == 34 }
        assertNull(model.opponents.value.next)
        val duel = DuelViewModel(client, people, FakeSport.id(7), FakeSport.id(2))
        loop.until { duel.state.value is DuelState.Ready }
        val state = duel.state.value as DuelState.Ready
        assertEquals(FakeSport.name(2), state.opponent.name)
        assertEquals(listOf(60, 43), listOf(state.duel.career?.rate, state.duel.opponentCareer?.rate))
        assertEquals(listOf("A", "B"), state.duel.matches.map { it.winner })
        assertEquals(Pool.Singles, state.duel.pool)
    }

    // Titulaire

    private fun signIn(claimed: Boolean = true) = runBlocking {
        val user = server.user("a@exemple.ca", "motdepasse", true, "athlete")
        if (claimed) user.athlete = FakeSport.id(7)
        loop.rig.store.refresh()
        loop.rig.store.signIn("a@exemple.ca", "motdepasse", Mode.Athlete, Follower.Parent, "fr")
        user
    }

    @Test fun myRatingIsReadLazilyAndKeptFiveMinutes() {
        val mine = MineViewModel(client, people, loop.time::get)
        mine.show(null)
        loop.settle()
        assertEquals(0, server.calls.size)
        mine.show(FakeSport.id(20))
        loop.until { mine.state.value.profile != null }
        assertEquals(0, server.count("bcr_ranking_position_v1"))
        mine.show(FakeSport.id(20), places = true)
        mine.show(FakeSport.id(20), places = true)
        loop.until { mine.state.value.nearby != null }
        val state = mine.state.value
        assertEquals(7, state.nearby!!.items.size)
        assertEquals("QC" to Board.MS, state.nearby.province to state.nearby.board)
        assertEquals(8, calls("bcr_rankings_v1").single().offset())
        assertEquals("essai-1", calls("bcr_rankings_v1").single().body.getValue("p_snapshot").jsonPrimitive.content)
        assertEquals(20, state.position?.spot(Board.MS, null, null)?.rank)
        assertEquals(12, state.position?.spot(Board.MS, "QC", null)?.rank)
        assertNull(state.position?.spot(Board.MS, "ON", null))
        assertNull(state.position?.spot(Board.MS, "QC", "U19"))
        loop.settle()
        assertEquals(listOf(1, 1, 1), listOf("bcr_profile_v1", "bcr_ranking_position_v1", "bcr_rankings_v1").map(server::count))
        loop.time.addAndGet(5 * 60_000)
        mine.show(FakeSport.id(20))
        loop.until { server.count("bcr_profile_v1") == 2 }
        // Un autre compte ne voit jamais la cote du précédent.
        mine.show(null)
        assertEquals(Mine(), mine.state.value)
    }

    @Test fun claimingLinksTheProfileEvenIfTheLastReplyIsLost() {
        signIn(claimed = false)
        val model = ClaimViewModel(loop.rig.store)
        model.name(FakeSport.name(7)); model.member("qc00007")
        model.submit(); model.submit()
        loop.until { model.state.value.error != null }
        assertEquals(Message.Local(R.string.claim_error), model.state.value.error)
        assertEquals(1, server.count("bcr_claim_profile_v1"))
        assertEquals("qc00007", model.state.value.member)
        model.member(" qc00006")
        server.before = { if (it.name == "bcr_me_v1") 500 to "" else null }
        model.submit()
        loop.until { model.state.value.done }
        assertEquals("QC00006", calls("bcr_claim_profile_v1").last().body.getValue("p_member").jsonPrimitive.content)
        assertEquals(FakeSport.id(7), loop.rig.store.state.value.ownProfile)
        assertEquals("", model.state.value.name)
        // Ni le nom ni le numéro ne sont rangés sur l’appareil.
        assertFalse(loop.secrets.values.values.any { "00006" in it || FakeSport.name(7) in it })
    }

    @Test fun aboutSendsOnlyChangesAndSurvivesAConflict() {
        val user = signIn()
        val fiche = ready()
        val model = AboutViewModel(client, people, FakeSport.id(7), suggested = 30)
        loop.until { model.state.value.ready }
        assertEquals("L’âge connu passe avant celui de l’inscription.", montrealToday().year - 2006, model.state.value.draft.age)
        assertFalse(model.state.value.changed)
        model.save()
        assertFalse(model.state.value.saving)
        model.edit(model.state.value.draft.copy(city = "Magog"))
        user.revision = 5
        server.before = { if (it.name == "bcr_profile_v1") 200 to FakePlayers.reply(it)!!.replace("\"revision\":4", "\"revision\":5") else null }
        model.save()
        loop.until { model.state.value.error != null && !model.state.value.saving }
        assertEquals("Magog", model.state.value.draft.city)
        val read = server.count("bcr_profile_v1")
        model.save()
        loop.until { model.state.value.saved }
        assertEquals("""{"city":"Magog"}""", user.fields.toString())
        // La fiche ouverte ailleurs se relit d’elle-même.
        loop.until { server.count("bcr_profile_v1") == read + 1 && !fiche.state.value.refreshing }
    }

    @Test fun theAvatarIsStoredPublishedThenRemoved() {
        val user = signIn()
        val model = AvatarViewModel(client, people, FakeSport.id(7))
        val jpeg = byteArrayOf(1, 2, 3)
        runBlocking { model.send(jpeg) }
        val file = calls("avatar.jpg").single()
        assertEquals("/storage/v1/object/bcr-avatars/${FakeSport.id(7)}/avatar.jpg", file.path)
        assertArrayEquals(jpeg, file.file)
        assertTrue(file.bearer != null)
        assertEquals("https://essai.supabase.co${user.avatar}", people.faces.value.avatars[FakeSport.id(7)])
        // Le fichier qui résiste n’empêche pas le retrait.
        server.before = { if (it.name == "avatar.jpg") 500 to "" else null }
        model.remove()
        loop.until { server.count("avatar.jpg") == 2 && !model.state.value.working }
        assertEquals("DELETE", calls("avatar.jpg").last().method)
        assertNull(people.faces.value.avatars[FakeSport.id(7)])
        assertNull(model.state.value.error)
    }

    // Photos

    @Test fun aSignedPhotoComesOnlyFromTheProject() {
        val link = loop.services.photos
        val id = FakePlayers.media(1)
        val good = "https://essai.supabase.co/storage/v1/object/sign/bcr-previews/$id/watermarked?token=essai"
        assertEquals(good, runBlocking { link.open(id) })
        assertNull("La lecture reste publique.", calls("bcr_media_url_v1").single().bearer)
        for (bad in listOf(
            good.replace("essai.supabase.co", "ailleurs.ca"), good.replace("https", "http"), good.replace("bcr-previews", "bcr-originals"),
            good.replace(id, FakePlayers.media(2)), good.replace("//", "//moi@"), good.replace("watermarked", "../x"), "",
        )) assertNull(bad, link.accept(bad, id))
        server.before = { 200 to """{"url":"https://ailleurs.ca/x"}""" }
        assertTrue(runCatching { runBlocking { link.open(id) } }.exceptionOrNull() is Failure.Format)
        assertTrue(PhotoLink.isId(id))
        assertFalse(PhotoLink.isId("../$id"))
    }
}
