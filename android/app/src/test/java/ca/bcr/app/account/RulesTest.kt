package ca.bcr.app.account

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RulesTest {
    @Test fun passwordCountsCharactersThenBytes() {
        assertFalse(PasswordRule.isValid("1234567"))
        assertTrue(PasswordRule.isValid("12345678"))
        assertTrue(PasswordRule.isValid("é".repeat(36)))
        assertFalse(PasswordRule.isValid("é".repeat(37)))
        assertTrue(PasswordRule.isValid("a".repeat(72)))
        assertFalse(PasswordRule.isValid("a".repeat(73)))
        // Un émoji compte pour un caractère, pas deux.
        assertFalse(PasswordRule.isValid("🏸".repeat(7)))
        assertTrue(PasswordRule.isValid("🏸".repeat(8)))
    }

    @Test fun codeHasSixToTenAsciiDigits() {
        assertEquals("123456", RecoveryCode.clean(" 12 34-56"))
        assertEquals("", RecoveryCode.clean("١٢٣"))
        assertEquals(10, RecoveryCode.clean("123456789012").length)
        assertFalse(RecoveryCode.isComplete("12345"))
        assertTrue(RecoveryCode.isComplete("123456"))
        assertTrue(RecoveryCode.isComplete("1234567890"))
    }

    @Test fun emailSuggestionsFixOneTypoAndLeaveRealServicesAlone() {
        for ((typed, expected) in mapOf(
            "a@gmial.com" to "a@gmail.com", "a@outook.com" to "a@outlook.com", "a@gmaill.com" to "a@gmail.com",
            "a@hotmeil.ca" to "a@hotmail.ca", " a@GMIAL.com " to "a@gmail.com",
        )) assertEquals(typed, expected, EmailRule.suggestion(typed))
        for (kept in listOf("a@gmail.com", "a@mail.com", "a@ymail.com", "a@exemple.ca", "a@gml.cm", "sans-arobase")) {
            assertNull(kept, EmailRule.suggestion(kept))
        }
        assertFalse(EmailRule.isPlausible("a@b "))
        assertTrue(EmailRule.isPlausible("a@b.c"))
    }

    @Test fun admissionRequiresAgeProvinceAndUnderstanding() {
        val ok = Eligibility(14, "QC", true)
        assertTrue(ok.isValid)
        assertTrue(ok.copy(age = 120).isValid)
        for (bad in listOf(ok.copy(age = 13), ok.copy(age = 121), ok.copy(age = null), ok.copy(province = "XX"),
            ok.copy(province = null), ok.copy(understood = false))) assertFalse(bad.isValid)
        assertTrue(ok.copy(age = 13).tooYoung)
        assertFalse(ok.copy(age = null).tooYoung)
        assertEquals(13, Eligibility.Provinces.toSet().size)
        assertFalse(ok.toString().contains("14"))
    }

    @Test fun aPendingFileServesOneAddressForOneDay() {
        val file = PendingSignUp("Jo@Exemple.ca", Mode.Athlete, Follower.Parent, Eligibility(20, "QC", true), 1_000)
        assertTrue(file.belongsTo("jo@exemple.ca"))
        assertFalse(file.belongsTo("autre@exemple.ca"))
        assertFalse(file.belongsTo(null))
        assertTrue(file.isFresh(1_000 + 86_399_999))
        assertFalse(file.isFresh(1_000 + 86_400_000))
        // Horloge reculée : dans le doute, redemander.
        assertFalse(file.isFresh(0))
    }
}
