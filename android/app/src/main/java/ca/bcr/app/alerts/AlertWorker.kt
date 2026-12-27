package ca.bcr.app.alerts

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import ca.bcr.app.BcrApp
import ca.bcr.app.MainActivity
import ca.bcr.app.R
import ca.bcr.app.account.provinceName
import ca.bcr.app.design.Format
import ca.bcr.app.design.english
import java.util.Locale
import java.util.concurrent.TimeUnit

/** Relevé opportuniste : le téléphone choisit le moment, et peut le retarder. */
internal class AlertWorker(context: Context, parameters: WorkerParameters) : CoroutineWorker(context, parameters) {
    override suspend fun doWork(): Result {
        val services = (applicationContext as BcrApp).services
        services.account.start()
        services.alerts.check(Gap)
        services.alerts.schedule()
        // Un échec attend le passage suivant : aucune relance rapprochée vers le serveur.
        return Result.success()
    }

    companion object {
        /** Un relevé vient d’avoir lieu dans l’app : inutile de recommencer. */
        private const val Gap = 60 * 60_000L
        private const val Name = "bcr.alerts"
        private val network get() = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED)

        /** Un premier widget vient d’être posé : son résumé se lit dès que le réseau le permet. */
        fun soon(context: Context) {
            WorkManager.getInstance(context).enqueueUniqueWork(
                "bcr.widget", ExistingWorkPolicy.KEEP, OneTimeWorkRequestBuilder<AlertWorker>().setConstraints(network.build()).build(),
            )
        }

        fun schedule(context: Context, needed: Boolean) {
            val manager = WorkManager.getInstance(context)
            if (!needed) {
                manager.cancelUniqueWork(Name)
                return
            }
            val request = PeriodicWorkRequestBuilder<AlertWorker>(AlertStore.Every, TimeUnit.MILLISECONDS)
                .setInitialDelay(AlertStore.Every, TimeUnit.MILLISECONDS)
                .setConstraints(network.setRequiresBatteryNotLow(true).build())
                .build()
            manager.enqueueUniquePeriodicWork(Name, ExistingPeriodicWorkPolicy.KEEP, request)
        }
    }
}

/** Notifications d’Android, un canal par thème. */
internal class PhoneAlerts(private val app: Context) : AlertDevice {
    private val manager = NotificationManagerCompat.from(app)

    override fun allowed() = manager.areNotificationsEnabled()
    // Avant Android 13, rien ne se demande : les notifications sont permises d’avance.
    override fun blocked() = !allowed() && (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || store(app).getBoolean("asked", false))
    override fun answered() = store(app).edit().putBoolean("asked", true).apply()
    override fun cancel(topic: Topic) = manager.cancel(topic.ordinal + 1)
    override fun schedule(needed: Boolean) = AlertWorker.schedule(app, needed)
    override fun language() = if (spoken(app).resources.configuration.locales[0].english) "en" else "fr"

    @SuppressLint("MissingPermission")
    override fun post(notice: Notice) {
        if (!allowed()) return
        val context = spoken(app)
        val topic = notice.topic
        // Recréer un canal ne change que son nom : les réglages de la personne restent.
        app.getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(topic.channel, context.getString(topic.title), NotificationManager.IMPORTANCE_DEFAULT),
        )
        val (title, body) = words(context, notice)
        manager.notify(
            topic.ordinal + 1,
            NotificationCompat.Builder(app, topic.channel).setSmallIcon(R.drawable.bcr_notice).setColor(0xFFD9232E.toInt())
                .setContentTitle(title).setContentText(body).setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setContentIntent(opening(app, topic, notice.item)).setAutoCancel(true)
                // Sur un écran verrouillé, le contenu suit le réglage de la personne.
                .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
                .build(),
        )
    }

    private val Topic.channel get() = "bcr.$name"

    companion object {
        const val Permission = Manifest.permission.POST_NOTIFICATIONS
        private const val TopicKey = "bcr.topic"
        private const val ItemKey = "bcr.item"

        /** Réglages de cet appareil, sans rien de personnel. */
        private fun store(app: Context) = app.getSharedPreferences("bcr.phone", Context.MODE_PRIVATE)

        /** Hors d’un écran, avant Android 13, l’app ne connaît pas d’elle-même la langue choisie. */
        fun spoken(app: Context): Context {
            // Depuis Android 13, le téléphone l’applique lui-même à toute l’app.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) return app
            val chosen = store(app).getString("tag", null) ?: return app
            return app.createConfigurationContext(Configuration(app.resources.configuration).apply { setLocale(Locale.forLanguageTag(chosen)) })
        }

        /** Vrai si la langue vient de changer. */
        fun remember(app: Context, tag: String): Boolean {
            val store = store(app)
            if (store.getString("tag", null) == tag) return false
            store.edit().putString("tag", tag).apply()
            return true
        }

        /** Ouvre l’app sur le bon écran. L’intention est figée : aucune autre app ne peut la compléter. */
        fun opening(app: Context, topic: Topic, item: String?, code: Int = topic.ordinal + 1): PendingIntent = PendingIntent.getActivity(
            app, code,
            Intent(app, MainActivity::class.java).setAction("ca.bcr.app.OPEN.$code").putExtra(TopicKey, topic.name).putExtra(ItemKey, item)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        /** Une réouverture depuis les apps récentes rejoue l’ancienne intention : elle ne compte pas. */
        fun target(intent: Intent?): Target? {
            if (intent == null || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
            return try {
                Target.of(intent.getStringExtra(TopicKey), intent.getStringExtra(ItemKey))
            } catch (_: RuntimeException) {
                null // Contenu illisible envoyé par une autre app.
            }
        }

        fun words(context: Context, notice: Notice): Pair<String, String> {
            val locale = context.resources.configuration.locales[0]
            fun named(name: String, text: Int) = context.getString(text).let { if (name.isEmpty()) it else "$name · $it" }
            return when (notice) {
                is Notice.Climb -> named(notice.name, R.string.alerts_up) to listOf(
                    "#${notice.place.spot.rank}", context.getString(notice.place.board.title),
                    notice.place.province?.let { provinceName(context, it) } ?: context.getString(R.string.rankings_scope_canada),
                ).joinToString(" · ")
                is Notice.Leader -> context.getString(R.string.alerts_new_leader) to
                    "${context.getString(notice.board.title)} · ${Format.whole(notice.rating, locale)}"
                is Notice.Video -> named(notice.name, R.string.alerts_clip) to context.getString(R.string.alerts_clip_body)
                is Notice.News -> context.getString(R.string.alerts_headline) to context.getString(R.string.alerts_headline_body)
                is Notice.Journal -> {
                    val month = notice.latest.name?.text(locale.english).orEmpty()
                    // « d’avril », « de mai ».
                    val of = if (locale.english) month else if (month.firstOrNull()?.lowercaseChar() in listOf('a', 'o')) "d’$month" else "de $month"
                    if (notice.featured) named(notice.name, R.string.alerts_journal_you) to context.getString(R.string.alerts_journal_you_body, of)
                    else context.getString(R.string.alerts_journal) to context.getString(R.string.alerts_journal_body, of)
                }
            }
        }
    }
}
