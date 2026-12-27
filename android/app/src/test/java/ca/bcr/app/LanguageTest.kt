package ca.bcr.app

import ca.bcr.app.language.LanguagePreference
import ca.bcr.app.language.LanguageViewModel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LanguageTest {
    private class Preference(var current: String? = null) : LanguagePreference {
        val writes = mutableListOf<String>()
        override fun read() = current
        override fun write(tag: String) {
            current = tag
            writes += tag
        }
    }

    @Test fun explicitChoiceSurvivesRecreationAndRepeatedTaps() {
        val preference = Preference()
        val model = LanguageViewModel(preference)
        assertNull(model.selected.value)
        model.select("fr")
        model.select("fr")
        model.select("en")
        assertEquals("en", LanguageViewModel(preference).selected.value)
        assertEquals(listOf("fr", "en"), preference.writes)
    }

    @Test fun deviceChangesAndUnsupportedValuesDoNotCreatePhantomChoices() {
        val preference = Preference("fr")
        val model = LanguageViewModel(preference)
        model.select("de")
        assertEquals("fr", model.selected.value)
        preference.current = "en"
        model.refresh()
        assertEquals("en", model.selected.value)
        preference.current = null
        model.refresh()
        assertNull(model.selected.value)
        assertEquals(emptyList<String>(), preference.writes)
    }
}
