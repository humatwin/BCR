package ca.bcr.app.design

import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class FormatTest {
    @Test fun namesSplitIntoGivenAndFamily() {
        assertEquals("Alix" to "Exemple", Format.name(" Alix  Exemple "))
        assertEquals("Marie Claude" to "Essai", Format.name("Marie Claude Essai"))
        assertEquals("Alix" to "De Essai", Format.name("De Essai, Alix"))
        assertEquals("" to "Alix", Format.name("Alix"))
        assertEquals("" to "", Format.name(""))
    }

    @Test fun numbersAndDatesFollowTheLanguage() {
        assertEquals("1,821", Format.whole(1820.6, Locale.ENGLISH))
        assertTrue(Format.whole(1820.6, Locale.FRENCH).matches(Regex("1[\\s\u00A0\u202F]821")))
        assertEquals("Dec 20, 2026", Format.day("2026-12-20", Locale.ENGLISH))
        assertTrue(Format.day("2026-12-20", Locale.CANADA_FRENCH).startsWith("20 déc"))
        assertEquals("bientôt", Format.day("bientôt", Locale.FRENCH))
        assertEquals("21-18 · 19-21", Format.games(listOf(listOf(21, 18), listOf(19, 21), listOf(1))))
    }
}
