package ca.bcr.app.players

import ca.bcr.app.data.BcrJson
import ca.bcr.app.data.LocalizedName
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Règles de la fiche, sans serveur. */
class PlayerModelsTest {
    private fun profile(ratings: String = "[]", fields: String = "{}") = BcrJson.decodeFromString(
        Profile.serializer(), """{"id_bcr":"BCR-1","name":"Alix Exemple","kind":"competition","fields":$fields,"ratings":$ratings}""",
    )

    private fun rating(pool: String, matches: Int, division: Boolean) = """{"pool":"$pool","rating":1700,"matches":$matches,"division":${
        if (division) """{"tier":3,"name":{"fr":"Or","en":"Gold"},"min_rating":1650,"rating":1700,"next":{"tier":4,"name":{"fr":"Platine","en":"Platinum"},"min_rating":1800,"points_to_go":100}}""" else null
    }}"""

    @Test fun theMainDisciplineHasADivisionThenTheMostMatches() {
        assertEquals(Pool.Singles, profile().mainPool)
        assertEquals(Pool.Mixed, profile("[${rating("singles", 80, false)},${rating("mixed", 20, true)}]").mainPool)
        assertEquals(Pool.Doubles, profile("[${rating("singles", 8, false)},${rating("doubles", 9, false)}]").mainPool)
    }

    @Test fun anUnreadableRatingOrFieldNeverHidesTheProfile() {
        val profile = profile("""[{"pool":"singles"},${rating("doubles", 9, false)}]""", """{"city":"  Laval ","club":7,"bio":"","birth_year":"2006","idol":null}""")
        assertEquals(listOf("doubles"), profile.ratings.map { it.pool })
        assertEquals(Declared(city = "Laval", birthYear = 2006), profile.declared)
        assertEquals("Laval", profile.declared.place)
        assertNull(profile().declared.place)
    }

    @Test fun theDivisionBarStaysBetweenTwoThresholds() {
        val gold = profile("[${rating("singles", 80, true)}]").ratings.single().division!!
        assertEquals(1 / 3f, gold.progress, 0.001f)
        assertEquals(1f, gold.copy(next = null).progress, 0f)
        assertEquals(0f, gold.copy(rating = 1500).progress, 0f)
        // Bronze n’a pas de seuil : la barre part de 1 250.
        assertEquals((1525 - 1250) / 550f, gold.copy(floor = null, rating = 1525).progress, 0.001f)
        assertEquals(6, PlayerRating("singles", 1500.0, matches = 9).missing)
        assertEquals(0, PlayerRating("singles", 1500.0, matches = 20).missing)
    }

    @Test fun onlyChangedAnswersAreSent() {
        val before = About.of(Declared(city = "Laval", birthYear = 2006, idol = "X"), 2026)
        assertEquals(20, before.age)
        assertTrue(before.copy(city = " Laval ").patch(before, 2026).isEmpty())
        assertEquals(
            mapOf("birth_year" to JsonPrimitive(2005), "city" to JsonNull, "play_style" to JsonPrimitive("gros smash")),
            before.copy(age = 21, city = " ", style = " gros \n smash ").patch(before, 2026),
        )
        assertEquals(mapOf("birth_year" to JsonNull), before.copy(age = null).patch(before, 2026))
    }

    @Test fun answersFollowTheServerLimits() {
        val ok = About(age = 14, since = 2026, idol = "é".repeat(80), city = "a".repeat(120))
        assertTrue(ok.isValid(2026))
        for (bad in listOf(ok.copy(age = 4), ok.copy(age = 101), ok.copy(since = 2027), ok.copy(since = 1949), ok.copy(idol = "a".repeat(81)), ok.copy(city = "<b>"), ok.copy(style = "a".repeat(121)))) {
            assertFalse("$bad", bad.isValid(2026))
        }
    }

    @Test fun theMemberNumberKeepsItsZeros() {
        val ready = ClaimState("Alix Exemple", " qc00006 ")
        assertEquals("QC00006", ready.code)
        assertTrue(ready.ready)
        for (bad in listOf("", "Q1", "QC", "QCON12", "12345", "QC 0006", "QC1234567890123")) assertFalse(bad, ready.copy(member = bad).ready)
        assertFalse(ready.copy(name = " a ").ready)
        assertFalse("QC00006" in ready.toString())
    }

    @Test fun oneWeekKeepsOnlyItsBestRank() {
        fun item(kind: String, week: String = "w1", board: String? = "MS") = Milestone("singles", kind, week, LocalizedName(kind, kind), board = board)
        val list = listOf(item("top_10"), item("personal_best", board = null), item("top_50"), item("top_100", "w0"), item("top_50", board = "OM"))
        assertEquals(listOf("top_10", "personal_best", "top_100", "top_50"), list.collapsed().map { it.kind })
    }

    @Test fun theWinnerComesFromTheResultThenTheGames() {
        val match = HeadToHead.Match(day = "2026-12-01", side = "B", won = true, games = listOf(listOf(21, 3), listOf(21, 5)), sides = Sides())
        assertEquals("B", match.winner)
        assertEquals("A", match.copy(won = null).winner)
        assertNull(match.copy(won = null, games = listOf(listOf(21, 3), listOf(3, 21))).winner)
        assertNull(SidePlayer("Nom", "id", hidden = true).shown)
    }

    @Test fun theWindowAroundARankAlwaysHoldsSevenLines() {
        fun offset(rank: Int, of: Int?) = MineViewModel.offset(Spot("MS", "canada", rank = rank, of = of))
        assertEquals(listOf(0, 0, 6, 53, 0, 6), listOf(offset(1, 60), offset(4, 60), offset(10, 60), offset(60, 60), offset(3, 4), offset(10, null)))
    }

    @Test fun croppingAlwaysCoversTheCircle() {
        val wide = Crop().area(2000, 1000, 100f)
        assertEquals(listOf(-50f, 0f, 200f, 100f), listOf(wide.left, wide.top, wide.width, wide.height))
        val pushed = Crop().adjusted(2000, 1000, 1f, dx = 9f, dy = 9f)
        assertEquals(0f, pushed.area(2000, 1000, 100f).left, 0.01f)
        val zoomed = Crop().adjusted(1000, 1000, 40f, dx = -9f)
        assertEquals(Crop.MaxZoom, zoomed.zoom, 0f)
        assertEquals(-400f, zoomed.area(1000, 1000, 100f).left, 0.01f)
        // Revenir à la taille d’origine recentre l’image.
        assertEquals(Crop(), zoomed.adjusted(1000, 1000, 1f))
    }

    @Test fun chartTicksAreRound() {
        assertEquals(listOf(1500.0, 1600.0, 1700.0, 1800.0), ticks(1475.0, 1835.0))
        assertEquals(emptyList<Double>(), ticks(5.0, 5.0))
        assertTrue(ticks(1480.0, 1530.0).size in 3..6)
    }
}
