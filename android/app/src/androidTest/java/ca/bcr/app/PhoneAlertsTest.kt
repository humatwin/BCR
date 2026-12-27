package ca.bcr.app

import android.app.Notification
import android.app.NotificationManager
import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Build
import android.os.ParcelFileDescriptor
import android.view.View
import android.widget.FrameLayout
import android.widget.TextView
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import androidx.work.NetworkType
import androidx.work.WorkInfo
import androidx.work.WorkManager
import ca.bcr.app.alerts.Notice
import ca.bcr.app.alerts.PhoneAlerts
import ca.bcr.app.alerts.Target
import ca.bcr.app.alerts.Topic
import ca.bcr.app.data.LocalizedName
import ca.bcr.app.journal.JournalHome
import ca.bcr.app.players.Place
import ca.bcr.app.players.Pool
import ca.bcr.app.players.Spot
import ca.bcr.app.rankings.Board
import ca.bcr.app.widgets.PhoneWidgets
import ca.bcr.app.widgets.RankingWidget
import ca.bcr.app.widgets.RatingWidget
import ca.bcr.app.widgets.Summary
import java.io.File
import java.util.Locale
import java.util.concurrent.TimeUnit
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/**
 * Vraies notifications, vrais travaux et vrais widgets du téléphone. Aucun appel réseau.
 * Demande une app aux données effacées : déjà entrée, elle ouvrirait l’alerte avant que le test la lise.
 */
class PhoneAlertsTest {
    private val tools = InstrumentationRegistry.getInstrumentation()
    private val app = tools.targetContext.applicationContext as BcrApp
    private val phone = PhoneAlerts(app)
    private val manager = app.getSystemService(NotificationManager::class.java)

    private fun shell(command: String) = ParcelFileDescriptor.AutoCloseInputStream(tools.uiAutomation.executeShellCommand(command)).use {
        it.readBytes().decodeToString()
    }

    private fun until(limit: Long = 5_000, done: () -> Boolean) {
        val end = System.currentTimeMillis() + limit
        while (!done()) {
            check(System.currentTimeMillis() < end) { "État jamais atteint" }
            Thread.sleep(50)
        }
    }

    @Before fun allow() {
        if (Build.VERSION.SDK_INT >= 33) tools.uiAutomation.grantRuntimePermission(app.packageName, PhoneAlerts.Permission)
        manager.cancelAll()
    }

    @After fun clean() {
        manager.cancelAll()
        phone.schedule(false)
        app.services.alerts.open(null)
    }

    private fun french(language: String = "fr"): Context =
        app.createConfigurationContext(Configuration(app.resources.configuration).apply { setLocale(Locale.forLanguageTag(language)) })

    private val climb = Notice.Climb("Alix", Place(Board.MS, "QC", Spot("MS", "province", "QC", rank = 4)))
    private val latest = JournalHome.Latest("2026-10-01", LocalizedName("t", "t"), true, name = LocalizedName("octobre 2026", "October 2026"))

    @Test fun eachAlertSaysWhatHappened() {
        assertEquals("Alix · Tu remontes au classement ! 🏸" to "#4 · Simple masculin · Québec", PhoneAlerts.words(french(), climb))
        assertEquals("You’re moving up! 🏸" to "#4 · Men's singles · Quebec", PhoneAlerts.words(french("en"), climb.copy(name = "")))
        assertEquals("L’édition d’octobre 2026 est en ligne. Découvre-la dans l’app.", PhoneAlerts.words(french(), Notice.Journal("", latest.month, latest, false)).second)
        assertEquals("Alix · Tu es dans le Journal", PhoneAlerts.words(french(), Notice.Journal("Alix", latest.month, latest, true)).first)
        assertEquals("Général hommes · 1900", PhoneAlerts.words(french(), Notice.Leader(Board.OM, 1900.4)).second.replace("\\s(?=\\d{3})".toRegex(), ""))
    }

    @Test fun aNotificationOpensItsScreenColdThenWarm() {
        phone.post(Notice.News("0a341806-b0fe-4c76-821b-6872a3fde901"))
        phone.post(Notice.Leader(Board.WS, 1900.4))
        phone.post(Notice.Leader(Board.WS, 1901.0))
        until { manager.activeNotifications.size == 2 }
        val shown = manager.activeNotifications.associateBy { it.id }
        val leader = shown.getValue(Topic.Leader.ordinal + 1).notification
        assertEquals("bcr.Leader", leader.channelId)
        assertEquals(Notification.VISIBILITY_PRIVATE, leader.visibility)
        if (Build.VERSION.SDK_INT >= 31) assertTrue(leader.contentIntent.isImmutable)
        assertEquals(app.packageName, leader.contentIntent.creatorPackage)
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            assertNull(app.services.alerts.target.value)
            scenario.onActivity { leader.contentIntent.send() }
            until { app.services.alerts.target.value == Target.Rankings(Board.WS) }
        }
        app.services.alerts.open(null)
        val cold = Intent(app, MainActivity::class.java).putExtra("bcr.topic", "News").putExtra("bcr.item", "2026-12-01")
        ActivityScenario.launch<MainActivity>(cold).use { scenario ->
            assertEquals(Target.Edition("2026-12-01"), app.services.alerts.target.value)
            app.services.alerts.open(null)
            scenario.recreate()
            assertNull("une rotation ne rejoue pas l’alerte", app.services.alerts.target.value)
        }
        phone.cancel(Topic.Leader)
        until { manager.activeNotifications.none { it.id == Topic.Leader.ordinal + 1 } }
    }

    @Test fun aStrangeIntentIsIgnored() {
        assertNull(PhoneAlerts.target(null))
        assertNull(PhoneAlerts.target(Intent()))
        assertNull(PhoneAlerts.target(Intent().putExtra("bcr.topic", 3).putExtra("bcr.item", ByteArray(4))))
        assertNull(PhoneAlerts.target(Intent().putExtra("bcr.topic", "Video").putExtra("bcr.item", "https://exemple.ca")))
        assertNull(PhoneAlerts.target(Intent().putExtra("bcr.topic", "Progress").addFlags(Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY)))
    }

    @Test fun theCheckIsPeriodicAndStopsWhenUseless() {
        val works = WorkManager.getInstance(app)
        fun current() = works.getWorkInfosForUniqueWork("bcr.alerts").get(5, TimeUnit.SECONDS).firstOrNull { !it.state.isFinished }
        phone.schedule(true)
        until { current() != null }
        val first = current()!!
        assertEquals(WorkInfo.State.ENQUEUED, first.state)
        assertEquals(TimeUnit.HOURS.toMillis(3), first.periodicityInfo!!.repeatIntervalMillis)
        assertEquals(NetworkType.CONNECTED, first.constraints.requiredNetworkType)
        assertTrue(first.constraints.requiresBatteryNotLow())
        phone.schedule(true)
        Thread.sleep(300)
        assertEquals("le même relevé continue", first.id, current()!!.id)
        phone.schedule(false)
        until { current() == null }
    }

    private val summary = Summary(
        "BCR-essai", 1_798_000_000_000,
        listOf(
            Summary.Row(Pool.Singles, null, "QC", 4, 9, 1768.4, edition = "2026-12-20"),
            Summary.Row(Pool.Doubles, null, "QC", 12, 10, 1702.2, edition = "2026-12-20"),
            Summary.Row(Pool.Mixed, null, null, null, null, 1512.0, provisional = true, edition = "2026-12-20"),
        ),
        listOf(
            Summary.Row(null, Board.MS, null, 18, 21, 4120.0, edition = "2026-51"),
            Summary.Row(null, Board.MD, null, 41, 41, 2350.0, edition = "2026-51"),
        ),
    )

    /** Dessine le widget comme l’écran d’accueil, à une taille donnée en dp. */
    private fun draw(name: String, summary: Summary?, national: Boolean, wide: Boolean, scale: Float = 1f, dp: Int = 150): List<String> {
        val words = mutableListOf<String>()
        tools.runOnMainSync {
            val density = app.resources.displayMetrics.density
            val large = app.createConfigurationContext(Configuration(app.resources.configuration).apply { fontScale = scale })
            val parent = FrameLayout(app)
            val view = RankingWidget.views(large, summary, national, wide, dp).apply(large, parent)
            parent.addView(view)
            val width = ((if (wide) 320 else 150) * density).toInt()
            val height = (dp * density).toInt()
            parent.measure(View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY))
            parent.layout(0, 0, width, height)
            fun walk(one: View) {
                if (one is TextView && one.visibility == View.VISIBLE) words += one.text.toString()
                if (one is android.view.ViewGroup) (0 until one.childCount).forEach { walk(one.getChildAt(it)) }
            }
            walk(parent)
            val image = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            parent.draw(Canvas(image))
            val folder = File(app.filesDir, "captures").apply { mkdirs() }
            File(folder, "$name.png").outputStream().use { image.compress(Bitmap.CompressFormat.PNG, 100, it) }
        }
        return words
    }

    @Test fun widgetsShowTheLastKnownRanking() {
        assertEquals(2, draw("widget-sans-fiche", null, national = false, wide = false).size)
        assertEquals(2, draw("widget-vide", summary.copy(national = emptyList()), national = true, wide = true).size)
        assertTrue("#4" in draw("widget-bcr", summary, national = false, wide = false))
        val list = draw("widget-bcr-large", summary, national = false, wide = true)
        assertTrue(list.toString(), listOf("#4", "↑ 5", "#12", "↓ 2", "—").all { it in list })
        val points = draw("widget-canada-large", summary, national = true, wide = true)
        assertTrue(points.toString(), "#18" in points && "Badminton Canada" in points && "↑ 0" !in points)
        draw("widget-canada", summary, national = true, wide = false)
        assertEquals(5, draw("widget-bas", summary, national = false, wide = false, dp = 110).size)
        draw("widget-bas-large", summary, national = false, wide = true, dp = 110)
        draw("widget-canada-texte-200", summary, national = true, wide = false, scale = 2f)
        draw("widget-bcr-large-texte-200", summary, national = false, wide = true, scale = 2f)
        draw("widget-sans-fiche-texte-200", null, national = false, wide = false, scale = 2f)
    }

    @Test fun aRealWidgetIsFilledByTheApp() {
        shell("appwidget grantbind --package ${app.packageName} --user 0")
        val host = AppWidgetHost(app, 77)
        val widgets = AppWidgetManager.getInstance(app)
        val id = host.allocateAppWidgetId()
        try {
            assertTrue(widgets.bindAppWidgetIdIfAllowed(id, ComponentName(app, RatingWidget::class.java)))
            assertTrue(PhoneWidgets(app).placed())
            lateinit var view: View
            tools.runOnMainSync {
                host.startListening()
                view = host.createView(app, id, widgets.getAppWidgetInfo(id))
            }
            until(10_000) {
                var done = false
                tools.runOnMainSync { done = view.findViewById<View>(android.R.id.background)?.hasOnClickListeners() == true }
                done
            }
        } finally {
            tools.runOnMainSync { host.stopListening() }
            host.deleteAppWidgetId(id)
            shell("appwidget revokebind --package ${app.packageName} --user 0")
        }
        assertTrue(!PhoneWidgets(app).placed())
    }
}
