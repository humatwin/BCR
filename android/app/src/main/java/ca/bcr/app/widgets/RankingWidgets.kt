package ca.bcr.app.widgets

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import ca.bcr.app.BcrApp
import ca.bcr.app.R
import ca.bcr.app.account.provinceName
import ca.bcr.app.alerts.AlertWorker
import ca.bcr.app.alerts.PhoneAlerts
import ca.bcr.app.alerts.Topic
import ca.bcr.app.design.Format
import java.time.Instant
import java.time.ZoneId
import kotlin.math.abs
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/** « Mon classement BCR ». */
internal class RatingWidget : RankingWidget()

/** « Mes points au Canada ». */
internal class NationalWidget : RankingWidget()

/** Le widget montre le dernier résumé gardé par l’app. Il ne lit jamais le réseau. */
internal abstract class RankingWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = draw(context, manager, ids)

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) =
        draw(context, manager, intArrayOf(id))

    override fun onEnabled(context: Context) = AlertWorker.soon(context.applicationContext)

    private fun draw(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val app = context.applicationContext as BcrApp
        val pending = goAsync()
        CoroutineScope(Dispatchers.Default).launch {
            try {
                val summary = app.services.summary.read()
                for (id in ids) {
                    val size = manager.getAppWidgetOptions(id)
                    val wide = size.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) >= Wide
                    // Zéro tant que l’écran d’accueil n’a rien annoncé.
                    val height = size.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT).takeIf { it > 0 } ?: Tall
                    manager.updateAppWidget(id, views(app, summary, this@RankingWidget is NationalWidget, wide, height))
                }
            } finally {
                pending.finish()
            }
        }
    }

    companion object {
        private const val Wide = 230
        private const val Tall = 140

        fun views(app: Context, summary: Summary?, national: Boolean, wide: Boolean, height: Int = Tall): RemoteViews {
            val context = PhoneAlerts.spoken(app)
            // Trop bas pour la taille du texte : la date et la troisième discipline cèdent leur place.
            val short = height < Tall * scale(context)
            val rows = summary?.let { if (national) it.national else it.bcr }.orEmpty()
            val views = when {
                rows.isEmpty() -> RemoteViews(app.packageName, R.layout.widget_message).apply {
                    setTextViewText(R.id.widget_message, context.getString(if (summary == null) R.string.widget_connect else R.string.widget_empty))
                }
                wide && rows.size > 1 -> RemoteViews(app.packageName, R.layout.widget_list).apply {
                    setTextViewText(R.id.widget_edition, day(context, summary!!.updated))
                    size(context, R.id.widget_edition to 12)
                    removeAllViews(R.id.widget_rows)
                    for (row in rows.take(if (short) 2 else 3)) {
                        addView(R.id.widget_rows, RemoteViews(app.packageName, R.layout.widget_row).apply {
                            fill(context, row, national)
                            size(context, R.id.widget_rank to 17, R.id.widget_move to 11, R.id.widget_discipline to 12, R.id.widget_value to 12)
                        })
                    }
                }
                else -> RemoteViews(app.packageName, R.layout.widget_one).apply {
                    val row = rows.first()
                    fill(context, row, national)
                    size(context, R.id.widget_move to 12, R.id.widget_discipline to 12, R.id.widget_value to 14, R.id.widget_edition to 11)
                    setViewVisibility(R.id.widget_edition, if (short) View.GONE else View.VISIBLE)
                    val edition = row.edition?.let { if (national) it else Format.day(it, context.resources.configuration.locales[0]) }
                    setTextViewText(R.id.widget_edition, edition ?: day(context, summary!!.updated))
                }
            }
            views.setTextViewText(R.id.widget_source, if (national) "Badminton Canada" else "BCR")
            views.setOnClickPendingIntent(android.R.id.background, PhoneAlerts.opening(app, Topic.Progress, null, Code))
            return views
        }

        /** Un widget ne défile pas : le texte suit la taille du téléphone jusqu’à 125 %, sans rien couper. */
        private fun RemoteViews.size(context: Context, vararg texts: Pair<Int, Int>) {
            for ((id, size) in texts) setTextViewTextSize(id, TypedValue.COMPLEX_UNIT_DIP, size * scale(context))
        }

        private fun scale(context: Context) = context.resources.configuration.fontScale.coerceIn(1f, 1.25f)

        private fun RemoteViews.fill(context: Context, row: Summary.Row, national: Boolean) {
            val locale = context.resources.configuration.locales[0]
            val name = row.pool?.title ?: row.board?.title
            val area = when {
                national -> null
                row.rank == null -> if (row.provisional) context.getString(R.string.rating_provisional) else null
                else -> row.province?.let { provinceName(context, it) } ?: context.getString(R.string.rankings_scope_canada)
            }
            setTextViewText(R.id.widget_discipline, listOfNotNull(name?.let(context::getString), area).joinToString(" · "))
            setTextViewText(R.id.widget_rank, row.rank?.let { "#$it" } ?: "—")
            val value = row.value?.let { Format.whole(it, locale) }
            setTextViewText(R.id.widget_value, value?.let { context.getString(if (national) R.string.widget_points else R.string.widget_rating, it) }.orEmpty())
            val moved = if (row.rank != null && row.previous != null) row.previous - row.rank else 0
            setViewVisibility(R.id.widget_move, if (moved == 0) View.GONE else View.VISIBLE)
            if (moved != 0) {
                setTextViewText(R.id.widget_move, "${if (moved > 0) "↑" else "↓"} ${abs(moved)}")
                setTextColor(R.id.widget_move, if (moved > 0) Gain else Loss)
                setContentDescription(R.id.widget_move, context.getString(if (moved > 0) R.string.widget_up else R.string.widget_down, abs(moved)))
            }
        }

        private fun day(context: Context, time: Long) = Format.shortDay(
            Instant.ofEpochMilli(time).atZone(ZoneId.systemDefault()).toLocalDate().toString(), context.resources.configuration.locales[0],
        )

        private const val Code = 100
        private const val Gain = 0xFF73D194.toInt()
        private const val Loss = 0xFFFFB067.toInt()
    }
}

internal class PhoneWidgets(private val app: Context) : WidgetDevice {
    private val manager: AppWidgetManager? = AppWidgetManager.getInstance(app)
    private fun ids(kind: Class<out RankingWidget>) = manager?.getAppWidgetIds(ComponentName(app, kind)) ?: IntArray(0)

    override fun placed() = ids(RatingWidget::class.java).isNotEmpty() || ids(NationalWidget::class.java).isNotEmpty()

    override fun redraw() {
        for (kind in listOf(RatingWidget::class.java, NationalWidget::class.java)) {
            val ids = ids(kind)
            if (ids.isNotEmpty()) {
                app.sendBroadcast(
                    Intent(app, kind).setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE).putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids),
                )
            }
        }
    }
}
