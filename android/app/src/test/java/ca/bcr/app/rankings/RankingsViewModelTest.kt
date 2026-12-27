package ca.bcr.app.rankings

import ca.bcr.app.Conflict
import ca.bcr.app.FakeSport
import ca.bcr.app.Loop
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class RankingsViewModelTest {
    @get:Rule internal val loop = Loop()
    private val server get() = loop.server
    private val model by lazy { RankingsViewModel(loop.rig.client, loop.services.people, loop.time::get) }
    private fun sent(index: Int, key: String, call: String = "bcr_rankings_v1") =
        server.calls.toList().filter { it.name == call }[index].body.getValue(key).jsonPrimitive.contentOrNull

    private fun open() {
        model.show()
        loop.until { model.rating.value.head != null && model.filters.value.ages.isNotEmpty() }
        loop.until { server.count("bcr_elite_players_v1") == 1 && server.count("bcr_avatars_v1") == 1 }
    }

    @Test fun opensOnGeneralMenWithOneRequestPerPage() {
        open()
        assertEquals(Choice(Source.Bcr, Board.OM), model.choice.value)
        assertEquals(50, model.rating.value.items.size)
        // Une liste, ses filtres, puis un lot d’avatars et un lot Élite pour les 50 lignes.
        assertEquals(
            listOf("bcr_avatars_v1", "bcr_elite_players_v1", "bcr_ranking_filters_v1", "bcr_rankings_v1"), server.names().sorted(),
        )
        assertEquals("canada", sent(0, "p_scope"))
        assertNull(sent(0, "p_snapshot"))
        model.more()
        model.more()
        loop.until { model.rating.value.items.size == 100 }
        assertEquals("50", sent(1, "p_offset"))
        assertEquals("essai-1", sent(1, "p_snapshot"))
        model.more()
        loop.until { model.rating.value.items.size == 120 }
        assertNull(model.rating.value.next)
        model.more()
        loop.settle()
        assertEquals(3, server.count("bcr_rankings_v1"))
        assertEquals(1, server.count("bcr_ranking_filters_v1"))
    }

    @Test fun aChangedSnapshotRestartsFromTheFirstPage() {
        open()
        server.before = { if (it.name == "bcr_rankings_v1" && it.body.getValue("p_offset").jsonPrimitive.content != "0") 200 to Conflict else null }
        model.more()
        loop.until { server.count("bcr_rankings_v1") == 3 && model.rating.value.head != null }
        assertEquals("0", sent(2, "p_offset"))
        assertNull(sent(2, "p_snapshot"))
        assertEquals(50, model.rating.value.items.size)
    }

    @Test fun aLostPageKeepsTheListAndCanBeRetried() {
        open()
        server.before = { if (it.name == "bcr_rankings_v1") 500 to "{}" else null }
        model.more()
        loop.until { model.rating.value.moreFailure != null }
        assertEquals(50, model.rating.value.items.size)
        server.before = { null }
        model.more()
        loop.until { model.rating.value.items.size == 100 }
        assertNull(model.rating.value.moreFailure)
    }

    @Test fun changingTheSourceOrTheListDropsFiltersThatNoLongerApply() {
        open()
        model.chooseProvince("QC")
        model.chooseAge("U19")
        loop.until { model.rating.value.head != null }
        assertEquals("province", sent(server.count("bcr_rankings_v1") - 1, "p_scope"))
        assertEquals("QC", sent(server.count("bcr_rankings_v1") - 1, "p_area"))
        model.choose(Source.Canada)
        loop.until { model.national.value.head != null }
        assertEquals(Choice(Source.Canada, Board.MS), model.choice.value)
        model.chooseProvince("ON")
        model.choose(Board.WS)
        assertEquals(Choice(Source.Canada, Board.WS, "ON"), model.choice.value)
        loop.until { model.national.value.head != null }
        model.choose(Source.Bcr)
        assertEquals(Choice(Source.Bcr, Board.WS), model.choice.value)
        model.chooseProvince("QC")
        model.choose(Board.XD)
        assertEquals(Choice(Source.Bcr, Board.XD), model.choice.value)
    }

    @Test fun nationalRanksStayAsPublishedUnderAProvince() {
        model.choose(Source.Canada)
        model.chooseProvince("QC")
        loop.until { model.national.value.head != null }
        assertEquals(listOf(4, 8, 12), model.national.value.items.take(3).map { it.rank })
        val call = server.calls.toList().last { it.name == "bcr_national_rankings_v1" }
        assertEquals(JsonNull, call.body["p_edition"])
        model.more()
        loop.until { server.count("bcr_national_rankings_v1") >= 2 && !model.national.value.loadingMore }
        assertEquals("901", server.calls.toList().last { it.name == "bcr_national_rankings_v1" }.body.getValue("p_edition").jsonPrimitive.content)
        assertEquals(0, server.count("bcr_ranking_filters_v1"))
    }

    @Test fun filtersNeverBlockTheList() {
        server.before = { if (it.name == "bcr_ranking_filters_v1") 500 to "{}" else null }
        model.show()
        loop.until { model.rating.value.head != null }
        assertEquals(RankingFilters(), model.filters.value)
    }

    @Test fun comingBackReadsAgainOnlyAfterThirtyMinutes() {
        open()
        loop.time.addAndGet(29 * 60_000)
        model.show()
        loop.settle()
        assertEquals(1, server.count("bcr_rankings_v1"))
        loop.time.addAndGet(60_000)
        model.show()
        loop.until { server.count("bcr_rankings_v1") == 2 }
    }

    @Test fun aFailureIsShownAndRetried() {
        server.before = { if (it.name == "bcr_rankings_v1") 503 to "" else null }
        model.show()
        loop.until { model.rating.value.failure != null }
        assertNull(model.rating.value.head)
        server.before = { null }
        model.load()
        loop.until { model.rating.value.head != null }
        assertNull(model.rating.value.failure)
    }

    @Test fun podiumNeedsRanksOneTwoAndThree() {
        fun row(rank: Int) = RankingItem(rank, id = FakeSport.id(rank), name = FakeSport.name(rank), rating = 1500.0)
        assertEquals(3, listOf(1, 2, 3, 4).map(::row).podium().size)
        assertTrue(listOf(1, 1, 3).map(::row).podium().isEmpty())
        assertTrue(listOf(1, 2, 2).map(::row).podium().isEmpty())
        assertTrue(listOf(1, 2).map(::row).podium().isEmpty())
    }

    @Test fun movementShowsOnlyRealChanges() {
        assertEquals(Move.Up(3), Move.of("up", 2, 5))
        assertEquals(Move.Down(1), Move.of("down", 3, 2))
        assertEquals(Move.New, Move.of("new", 9, null))
        assertEquals(Move.None, Move.of("same", 4, 4))
        assertEquals(Move.None, Move.of("up", 4, null))
        assertEquals(Move.None, Move.of("up", 4, 4))
    }

    @Test fun pairsKeepBothPlayers() {
        model.choose(Board.MD)
        loop.until { model.rating.value.head != null }
        val pair = model.rating.value.items.first()
        assertTrue(pair.pair)
        assertEquals(listOf(FakeSport.id(1), FakeSport.id(201)), pair.members.map { it.id })
        assertNotNull(pair.members.first().division)
        assertNull(pair.division)
        // 100 fiches pour 50 paires : toujours un seul lot.
        loop.until { server.count("bcr_avatars_v1") == 1 }
        loop.settle()
        assertEquals(1, server.count("bcr_avatars_v1"))
    }
}
