package ca.bcr.app

import android.net.Uri
import android.os.SystemClock
import android.util.Log
import androidx.annotation.OptIn
import androidx.compose.ui.platform.ViewRootForTest
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
import androidx.lifecycle.Lifecycle
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.ResolvingDataSource
import androidx.test.espresso.Espresso
import androidx.test.platform.app.InstrumentationRegistry
import ca.bcr.app.alerts.Target
import ca.bcr.app.reels.ClipLink
import ca.bcr.app.reels.ClipStore
import java.io.File
import java.io.IOException
import java.util.Collections
import java.util.UUID
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.runBlocking
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Moments forts avec la vidéo d’ouverture de l’app à la place des vraies vidéos. */
@OptIn(UnstableApi::class)
class ClipFlowTest : FlowTest() {
    private val app = InstrumentationRegistry.getInstrumentation().targetContext
    private val folder = File(app.cacheDir, "essai-${UUID.randomUUID()}")
    /** Vidéos vraiment demandées au réseau. */
    private val fetched: MutableList<String> = Collections.synchronizedList(mutableListOf())
    @Volatile private var offline = false
    /** Liens refusés avant que le suivant passe, comme une signature expirée. */
    private val refusals = AtomicInteger()
    /** Fichiers illisibles. */
    private val broken: MutableSet<String> = Collections.synchronizedSet(mutableSetOf())
    @Volatile private var saving = false
    private lateinit var store: ClipStore

    override fun clips(link: ClipLink): ClipStore {
        val http = DataSource.Factory {
            ResolvingDataSource(DefaultDataSource.Factory(app).createDataSource()) { spec ->
                if (offline) throw IOException("coupure")
                if (refusals.getAndUpdate { maxOf(it - 1, 0) } > 0) {
                    throw HttpDataSource.InvalidResponseCodeException(400, null, null, emptyMap(), spec, ByteArray(0))
                }
                val id = spec.uri.pathSegments[spec.uri.pathSegments.size - 2]
                fetched += id
                spec.withUri(Uri.parse(if (id in broken) "data:video/mp4;base64,QkNS" else "asset:///bcr_splash.mp4"))
            }
        }
        return ClipStore(app, link, folder, http, saving = { saving }).also { store = it }
    }

    @After fun clean() { folder.deleteRecursively() }

    private fun signed(part: String) = server.calls.toList().count { it.name == "bcr_highlight_url_v1" && "\"$part\"" in it.body.toString() }
    private fun settle(done: () -> Boolean) = rule.waitUntil(8_000) { done() }

    private fun home(language: String = "fr", scale: Float = 1f) {
        server.clips.published = 4
        open(language, scale)
        tap(if (language == "fr") "INVITÉ" else "GUEST")
        wait(if (language == "fr") "MOMENTS FORTS" else "HIGHLIGHTS")
    }

    /** La rangée glisse de côté dans une page qui défile : la page est d’abord descendue jusqu’à son titre suivant. */
    private fun card(name: String) {
        rule.onNodeWithText(if ("rally" in name) "PLAYERS" else "JOUEURS").performScrollTo()
        rule.onNodeWithContentDescription(name).performClick()
    }

    @Test fun aHighlightPlaysThenTheNextOneIsReady() {
        home()
        rule.onNodeWithText("MOMENTS FORTS").performScrollTo()
        shoot("accueil-moments-forts-fr")
        assertEquals("rien n’est signé pour une rangée", 0, signed("clip") + signed("poster"))
        card(FakeClips.title(1))
        waitName("Vidéo 1 sur 4")
        settle { store.kept(FakeClips.id(1)) }
        shoot("moment-fort-fr")
        // Deux vidéos d’avance au plus.
        settle { store.kept(FakeClips.id(2)) && store.kept(FakeClips.id(3)) }
        assertFalse(FakeClips.id(4) in fetched)
        rule.onNodeWithContentDescription("Vidéo 1 sur 4", substring = true).performClick()
        shoot("moment-fort-pause-fr")
        rule.onNodeWithContentDescription("Vidéo 1 sur 4", substring = true).performTouchInput { swipeUp() }
        waitName("Vidéo 2 sur 4")
        settle { store.kept(FakeClips.id(4)) }
        assertEquals("chaque vidéo n’est téléchargée qu’une fois", fetched.size, fetched.toSet().size)
        assertEquals(4, signed("clip"))
        rule.onNodeWithContentDescription("Fermer les moments forts").performClick()
        // Une vidéo déjà gardée se relit sans réseau.
        offline = true
        card(FakeClips.title(1))
        waitName("Vidéo 1 sur 4")
        Thread.sleep(1_500)
        rule.onNodeWithText("Vidéo indisponible").assertDoesNotExist()
        shoot("moment-fort-hors-ligne-fr")
        Espresso.pressBack()
        wait("MOMENTS FORTS")
        val written = folder.walkTopDown().filter(File::isFile).any { "token=essai" in it.readBytes().toString(Charsets.ISO_8859_1) }
        assertFalse("aucun lien signé sur le disque", written)
        assertTrue("lecture publique", server.calls.toList().all { it.bearer == null })
    }

    /** L’écran reste allumé exactement pendant la lecture : il sert ici à savoir si la vidéo joue. */
    @Test fun aHighlightStopsOutsideTheApp() {
        home()
        card(FakeClips.title(1))
        waitName("Vidéo 1 sur 4")
        val view = (rule.onNodeWithContentDescription("Vidéo 1 sur 4", substring = true).fetchSemanticsNode().root as ViewRootForTest).view
        settle { view.keepScreenOn }
        rule.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        settle { !view.keepScreenOn }
        rule.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        settle { view.keepScreenOn }
        rule.onNodeWithContentDescription("Vidéo 1 sur 4", substring = true).performClick()
        settle { !view.keepScreenOn }
        // Une pause voulue reste une pause au retour.
        rule.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        rule.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        Thread.sleep(1_000)
        assertFalse(view.keepScreenOn)
        rule.onNodeWithContentDescription("Fermer les moments forts").performClick()
        store.clear()
        assertFalse(store.kept(FakeClips.id(1)))
    }

    @Test fun anAlertOpensItsHighlight() {
        home()
        tap("Classements")
        rig.services.alerts.open(Target.Video(FakeClips.id(2)))
        waitName("Vidéo 2 sur 4")
        rule.onNodeWithContentDescription("Fermer les moments forts").performClick()
        // Retirée depuis : l’accueil suffit.
        rig.services.alerts.open(Target.Video("0a341806-b0fe-4c76-821b-6872a3fde999"))
        wait("MOMENTS FORTS")
        rule.waitForIdle()
        rule.onNodeWithContentDescription("Fermer les moments forts").assertDoesNotExist()
        assertNull(rig.services.alerts.target.value)
    }

    @Test fun aRemovedHighlightSaysSoAndCanBeRetried() {
        home()
        server.clips.removed += FakeClips.id(2)
        card(FakeClips.title(2))
        wait("Vidéo indisponible")
        shoot("moment-fort-retire-fr")
        server.clips.removed.clear()
        rule.onNodeWithText("Réessayer").performClick()
        settle { store.kept(FakeClips.id(2)) }
        rule.onNodeWithText("Vidéo indisponible").assertDoesNotExist()
    }

    @Test fun anExpiredLinkIsRenewedAndAnUnreadableFileSaysSo() {
        home()
        saving = true
        refusals.set(1)
        card(FakeClips.title(1))
        settle { store.kept(FakeClips.id(1)) }
        rule.onNodeWithText("Vidéo indisponible").assertDoesNotExist()
        // En économie de données, seule la vidéo ouverte est lue.
        Thread.sleep(2_500)
        assertEquals(setOf(FakeClips.id(1)), fetched.toSet())
        rule.onNodeWithContentDescription("Fermer les moments forts").performClick()
        broken += FakeClips.id(2)
        card(FakeClips.title(2))
        wait("Vidéo indisponible")
    }

    /** Repères de l’étape, relevés dans le journal de l’appareil d’essai. Aucun seuil. */
    @Test fun firstPictureIsMeasured() {
        home()
        repeat(6) { turn ->
            val start = SystemClock.elapsedRealtime()
            card(FakeClips.title(1))
            waitName("Vidéo 1 sur 4")
            val view = (rule.onNodeWithContentDescription("Vidéo 1 sur 4", substring = true).fetchSemanticsNode().root as ViewRootForTest).view
            settle { view.keepScreenOn }
            Log.i("BCR-mesure", "ouverture $turn, lecture en ${SystemClock.elapsedRealtime() - start} ms, ${fetched.count { it == FakeClips.id(1) }} téléchargement")
            rule.onNodeWithContentDescription("Fermer les moments forts").performClick()
            wait("MOMENTS FORTS")
        }
        assertEquals(1, fetched.count { it == FakeClips.id(1) })
    }

    @Test fun theJournalPlaysItsHighlights() {
        home()
        tap("Toutes les éditions")
        wait("Un mois serré")
        tap("Un mois serré")
        wait("EN COUVERTURE")
        shoot("journal-couverture-video-fr")
        rule.onNodeWithContentDescription(FakeClips.title(3)).performClick()
        waitName("Vidéo 1 sur 3")
        rule.onNodeWithContentDescription("Fermer les moments forts").performClick()
        reach("MOMENTS FORTS")
        rule.onNodeWithContentDescription("La finale fictive").performClick()
        waitName("Vidéo 2 sur 3")
    }

    @Test fun largeTextStaysReadable() {
        home("en", 2f)
        rule.onNodeWithText("HIGHLIGHTS").performScrollTo()
        shoot("accueil-moments-forts-en-200")
        card("Fictional rally 1")
        waitName("Video 1 of 4")
        settle { store.kept(FakeClips.id(1)) }
        shoot("moment-fort-en-200")
    }

    @Test fun aVideoIsPreparedOnlyOnce() = runBlocking {
        val store = clips(ClipLink(rig.client, "https://essai.supabase.co/".toHttpUrl()))
        store.prepare(listOf(FakeClips.id(1), FakeClips.id(1)))
        assertEquals(1, fetched.size)
        assertTrue(store.kept(FakeClips.id(1)))
        offline = true
        store.prepare(listOf(FakeClips.id(2)))
        assertFalse(store.kept(FakeClips.id(2)))
    }
}
