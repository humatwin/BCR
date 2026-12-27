package ca.bcr.app.share

import ca.bcr.app.data.BcrJson
import ca.bcr.app.players.Pool
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ProfileCardTest {
    private fun card(text: String) = BcrJson.decodeFromString(ProfileCard.serializer(), text)

    @Test fun anEmptyProfileStaysEmpty() {
        val card = card("""{"id_bcr":"x","name":"Alix Exemple","club":" ","city":null,"province":null,"ratings":[],"season":null,"headline":null}""")
        assertNull(card.place)
        assertNull(card.best)
        assertFalse(card.elite)
    }

    @Test fun anUnreadableRatingLeavesTheOthers() {
        val card = card(
            """{"id_bcr":"x","name":"Alix Exemple","club":"Club fictif","city":"Sherbrooke","province":"QC","nouveau":1,
                "ratings":[{"pool":"singles"},{"pool":"doubles","rating":1702.2,"matches":6,"division":{"tier":6,"name":{"fr":"Élite"}}}]}""",
        )
        assertEquals("Club fictif · Sherbrooke, QC", card.place)
        assertEquals(Pool.Doubles, card.best?.first)
        assertTrue("moins de 15 matchs", card.rating(Pool.Doubles)!!.unsettled)
        assertTrue(card.elite)
    }
}
