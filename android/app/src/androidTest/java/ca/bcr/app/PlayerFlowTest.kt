package ca.bcr.app

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.media.ExifInterface
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextReplacement
import androidx.test.espresso.Espresso
import androidx.test.platform.app.InstrumentationRegistry
import ca.bcr.app.players.AvatarImage
import ca.bcr.app.players.Crop
import java.io.ByteArrayInputStream
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Fiches, face-à-face, association et présentation. Tous les noms sont fictifs. */
class PlayerFlowTest : FlowTest() {
    private fun guest(language: String = "fr", scale: Float = 1f) {
        open(language, scale)
        tap(if (language == "fr") "INVITÉ" else "GUEST")
        wait(if (language == "fr") "OUVERTURE DE LA SAISON" else "SEASON OPENER")
    }

    private fun row(name: String) =
        rule.onAllNodes(hasContentDescription(name, substring = true)).onFirst().performClick()

    private fun signIn(athlete: String? = null) {
        server.user("jo@exemple.ca", "motdepasse", true, "athlete").athlete = athlete
        open()
        tap("JOUEUR")
        tap("J'ai déjà un compte")
        type("Courriel", "jo@exemple.ca")
        type("Mot de passe", "motdepasse")
        Espresso.closeSoftKeyboard()
        tap("Me connecter")
    }

    @Test fun aRankingOpensAProfileAndItsFiveTabs() {
        guest()
        tap("Classements")
        waitName(FakeSport.name(6))
        row(FakeSport.name(6))
        wait("Photo 1")
        wait("Une de décembre")
        shoot("fiche-photos-fr")
        tap("Progression")
        waitName("Courbe de la cote")
        shoot("fiche-progression-fr")
        reach("Style de jeu")
        shoot("fiche-a-propos-fr")
        tap("Matchs")
        wait("Omnium fictif 0")
        shoot("fiche-matchs-fr")
        reach("Afficher plus")
        rule.onNodeWithText("Afficher plus").performClick()
        rule.waitForIdle()
        tap("Classement")
        wait("RANG PAR DISCIPLINE")
        shoot("fiche-classement-fr")
        tap("H2H")
        waitName(FakeSport.name(3))
        shoot("fiche-h2h-fr")
        row(FakeSport.name(2))
        wait("CARRIÈRE EN SIMPLE")
        shoot("face-a-face-fr")
        // Un nom ouvre l’autre fiche, puis le retour refait le chemin en sens inverse.
        rule.onNodeWithContentDescription(FakeSport.name(2)).performClick()
        wait("Fiche joueur")
        wait("Photo 1")
        back()
        wait("Face-à-face")
        back()
        waitName(FakeSport.name(3))
        rule.onNodeWithContentDescription("Ajouter aux favoris, ${FakeSport.name(6)}").performClick()
        waitName("Retirer des favoris, ${FakeSport.name(6)}")
        assertTrue("Lecture publique.", server.calls.toList().all { it.bearer == null })
    }

    @Test fun aPhotoIsSignedOnlyWhenOpened() {
        guest()
        tap("Classements")
        waitName(FakeSport.name(6))
        row(FakeSport.name(6))
        wait("Photo 2")
        assertEquals(0, server.count("bcr_media_url_v1"))
        server.before = { if (it.name == "bcr_media_url_v1") 500 to "" else null }
        tap("Photo 2")
        wait("Cette photo ne peut pas être ouverte pour l'instant.")
        shoot("photo-panne-fr")
        assertEquals(1, server.count("bcr_media_url_v1"))
        rule.onNodeWithContentDescription("Signaler cette photo").assertExists()
        rule.onNodeWithContentDescription("Fermer la photo").performClick()
        wait("Photo 2")
    }

    @Test fun anEmptyOrHiddenProfileSaysSo() {
        guest()
        tap("Chercher un joueur")
        type("Nom du joueur", "essai")
        waitName(FakeSport.name(3))
        Espresso.closeSoftKeyboard()
        row(FakeSport.name(3))
        wait("Profil amateur")
        wait("Simple : pas encore de cote")
        tap("Matchs")
        shoot("fiche-amateur-fr")
        back()
        server.before = { if (it.name == "bcr_profile_v1") 200 to """{"ok":false,"code":"unavailable","message":{"fr":"x","en":"x"}}""" else null }
        row(FakeSport.name(2))
        wait("Cette fiche n'est pas disponible.")
        shoot("fiche-indisponible-fr")
        rule.onNodeWithText("C'est ma fiche").assertDoesNotExist()
    }

    @Test fun aGuestIsInvitedToSignInBeforeClaiming() {
        guest()
        tap("Classements")
        waitName(FakeSport.name(6))
        row(FakeSport.name(6))
        wait("C'est ma fiche")
        tap("C'est ma fiche")
        wait("Choisis ta langue")
        assertEquals(0, server.count("bcr_claim_profile_v1"))
    }

    @Test fun anAthleteClaimsThenIntroducesThemselves() {
        signIn()
        wait("ASSOCIE TA FICHE")
        shoot("association-fr")
        rule.onNodeWithText("Associer ma fiche").assertIsNotEnabled()
        type("Nom complet", FakeSport.name(7))
        type("Numéro de membre", "qc00007")
        Espresso.closeSoftKeyboard()
        rule.onNodeWithText("Associer ma fiche").assertIsEnabled()
        tap("Associer ma fiche")
        wait("Aucune fiche libre ne correspond à ce nom et ce numéro. Vérifie l'orthographe exacte et le numéro, ou demande un examen plus tard.")
        shoot("association-refus-fr")
        rule.onNodeWithText("qc00007").performTextReplacement("qc00006")
        Espresso.closeSoftKeyboard()
        tap("Associer ma fiche")
        wait("PRÉSENTE-TOI")
        rule.waitUntil(8_000) { rule.onAllNodes(hasText("Sherbrooke")).fetchSemanticsNodes().isNotEmpty() }
        shoot("presente-toi-fr")
        rule.onNodeWithText("Enregistrer").assertIsNotEnabled()
        type("Idole", " et une autre")
        Espresso.closeSoftKeyboard()
        tap("Enregistrer")
        wait("OUVERTURE DE LA SAISON")
        assertEquals(setOf("idol"), server.users.single().fields?.keys)
        // L’app connaît maintenant le titulaire partout.
        wait("TA COTE")
        shoot("accueil-ta-cote-fr")
    }

    @Test fun theOwnerFindsTheirPlaceEverywhere() {
        signIn(FakeSport.id(20))
        wait("OUVERTURE DE LA SAISON")
        wait("TA COTE")
        tap("Classements")
        wait("Toi")
        shoot("classement-toi-fr")
        rule.onNodeWithContentDescription("Ma fiche").performClick()
        wait("Photo 1")
        shoot("ma-fiche-associee-fr")
        rule.onNodeWithText("Signaler cette fiche").assertDoesNotExist()
        rule.onNodeWithContentDescription("Changer ma photo de profil").performClick()
        wait("Choisir une photo")
        Espresso.pressBack()
        tap("Plus")
        wait("Joueurs de ton niveau")
        shoot("plus-niveau-fr")
        tap("RÉGLAGES")
        tap("À propos")
        wait("Enregistrer")
        shoot("a-propos-fr")
        back()
        wait("Réglages")
        tap("Accueil")
        tap("Toutes les éditions")
        wait("Un mois serré")
        tap("Un mois serré")
        wait("Ton mois en chiffres")
        tap("Ton mois en chiffres")
        wait("COTES EN FIN DE MOIS")
        shoot("mois-en-chiffres-fr")
        rule.onNodeWithText("TON MEILLEUR MOMENT").performScrollTo()
        rule.onNodeWithContentDescription(FakeClips.title(4)).assertExists()
        shoot("mois-meilleur-moment-fr")
        assertEquals(1, server.count("bcr_ranking_position_v1"))
    }

    /** Texte à 200 % et anglais : chaque onglet reste lisible. */
    @Test fun largeTextAndEnglishStayReadable() {
        guest("en", 2f)
        tap("Rankings")
        waitName(FakeSport.name(4))
        row(FakeSport.name(4))
        waitName("Add to favourites")
        shoot("fiche-en-200")
        for ((tab, name) in listOf("Progress" to "progression", "Matches" to "matchs", "H2H" to "h2h", "Rankings" to "classement")) {
            if (name == "progression") reach(tab)
            rule.onAllNodes(hasText(tab)).onFirst().performScrollTo().performClick()
            rule.waitForIdle()
            shoot("fiche-$name-en-200")
        }
    }

    @Test fun anAvatarIsUprightSquareAndWithoutLocation() {
        val file = File(InstrumentationRegistry.getInstrumentation().targetContext.cacheDir, "essai.jpg")
        // Rouge à gauche, bleu à droite, puis tournée d’un quart de tour par l’appareil photo.
        val photo = Bitmap.createBitmap(1600, 900, Bitmap.Config.ARGB_8888).apply {
            eraseColor(Color.RED)
            for (x in 800 until 1600) for (y in 0 until 900) setPixel(x, y, Color.BLUE)
        }
        file.outputStream().use { photo.compress(Bitmap.CompressFormat.JPEG, 90, it) }
        ExifInterface(file.path).apply {
            setAttribute(ExifInterface.TAG_ORIENTATION, "6")
            setAttribute(ExifInterface.TAG_GPS_LATITUDE, "45/1,30/1,0/1")
            setAttribute(ExifInterface.TAG_GPS_LATITUDE_REF, "N")
            saveAttributes()
        }
        val image = AvatarImage.read { file.inputStream() }!!
        assertTrue(image.height > image.width)
        val jpeg = AvatarImage.jpeg(image, Crop())!!
        assertTrue(jpeg.size <= 1_000_000)
        val square = BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size)
        assertEquals(512 to 512, square.width to square.height)
        assertTrue(Color.red(square.getPixel(256, 40)) > 200)
        assertTrue(Color.blue(square.getPixel(256, 470)) > 200)
        assertNull(ExifInterface(ByteArrayInputStream(jpeg)).getAttribute(ExifInterface.TAG_GPS_LATITUDE))
        assertNull(AvatarImage.read { ByteArrayInputStream(byteArrayOf(1, 2, 3)) })
        file.delete()
    }
}
