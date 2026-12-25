package com.arvind595.melora

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.time.LocalDate
import kotlin.math.roundToInt

/**
 * What the app has laid out for its widgets: lists of records and a picture of
 * each. Written by lib/ui/home_screen.dart. Widgets show nothing but this, so
 * they work while the app is closed.
 */
private class Shelf(context: Context) {
    private val folder = File(context.filesDir, "widgets")
    private val content: JSONObject = try {
        JSONObject(File(folder, "widgets.json").readText())
    } catch (_: IOException) {
        JSONObject()
    } catch (_: JSONException) {
        JSONObject()
    }

    /** Every look but Solid lets the wallpaper through. */
    val ground = if (content.optBoolean("seeThrough")) R.drawable.widget_ground_clear else R.drawable.widget_ground

    fun records(list: String): List<JSONObject> {
        val all = content.optJSONArray(list) ?: JSONArray()
        return (0 until all.length()).mapNotNull(all::optJSONObject)
    }

    fun picture(record: JSONObject) = BitmapFactory.decodeFile(File(folder, record.optString("picture")).path)
}

private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

/** Opens Melora and has it do [action]. See _do in lib/ui/shell/shell.dart. */
private fun ask(context: Context, action: String): PendingIntent = PendingIntent.getActivity(
    context, 0,
    Intent(context, MainActivity::class.java).setAction(MainActivity.ACTION_DO)
        .setData(Uri.fromParts("melora", action, null))
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
    FLAGS,
)

/** Shows one saved record a day. The button beside Play brings another. */
class RediscoverWidget : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != NEXT) return super.onReceive(context, intent)
        val kept = context.getSharedPreferences(KEPT, Context.MODE_PRIVATE)
        kept.edit().putInt(SKIPPED, kept.getInt(SKIPPED, 0) + 1).apply()
        Widgets.refresh(context)
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val shelf = Shelf(context)
        val records = shelf.records("rediscover")
        val views = RemoteViews(context.packageName, R.layout.widget_rediscover)
        views.setInt(android.R.id.background, "setBackgroundResource", shelf.ground)
        // The launcher keeps the view it has, so everything is said both ways.
        views.setViewVisibility(R.id.buttons, if (records.isEmpty()) View.GONE else View.VISIBLE)
        views.setInt(R.id.by, "setMaxLines", if (records.isEmpty()) 3 else 2)
        if (records.isEmpty()) {
            views.setTextViewText(R.id.title, context.getString(R.string.widget_rediscover))
            views.setTextViewText(R.id.by, context.getString(R.string.widget_empty))
            views.setImageViewResource(R.id.cover, R.drawable.widget_sample)
            views.setInt(R.id.glow, "setColorFilter", 0xff7a5cc0.toInt())
            views.setOnClickPendingIntent(android.R.id.background, ask(context, "search"))
        } else {
            val skipped = context.getSharedPreferences(KEPT, Context.MODE_PRIVATE).getInt(SKIPPED, 0)
            val record = records[Math.floorMod(LocalDate.now().toEpochDay() + skipped, records.size)]
            views.setTextViewText(R.id.title, record.optString("title"))
            views.setTextViewText(R.id.by, record.optString("by"))
            views.setImageViewBitmap(R.id.cover, shelf.picture(record))
            views.setInt(R.id.glow, "setColorFilter", record.optLong("color").toInt())
            views.setOnClickPendingIntent(android.R.id.background, ask(context, "item/${record.optString("key")}"))
            views.setOnClickPendingIntent(R.id.next, another(context))
            val link = record.optString("link")
            views.setViewVisibility(R.id.play, if (link.isEmpty()) View.GONE else View.VISIBLE)
            if (link.isNotEmpty()) {
                val open = Intent(context, OpenActivity::class.java).setData(Uri.parse(link))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                record.optString("app").takeIf { it.isNotEmpty() }?.let { open.putExtra(OpenActivity.APP, it) }
                views.setOnClickPendingIntent(R.id.play, PendingIntent.getActivity(context, 0, open, FLAGS))
            }
        }
        manager.updateAppWidget(ids, views)
    }

    private fun another(context: Context) = PendingIntent.getBroadcast(
        context, 0, Intent(context, RediscoverWidget::class.java).setAction(NEXT), FLAGS,
    )

    private companion object {
        const val NEXT = "com.arvind595.melora.NEXT"
        const val KEPT = "widgets"
        const val SKIPPED = "skipped"
    }
}

/** What was saved last, standing on a shelf: as many as there is room for. */
class ShelfWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) draw(context, manager, id, manager.getAppWidgetOptions(id))
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) =
        draw(context, manager, id, options)

    private fun draw(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        val shelf = Shelf(context)
        // Upright, a widget is as narrow and as tall as it gets.
        val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 320) - 24
        val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 90) - 31
        val room = (width / maxOf(height, 40).toFloat()).roundToInt().coerceIn(2, PLACES.size)
        val records = shelf.records("recent").take(room)

        val views = RemoteViews(context.packageName, R.layout.widget_shelf)
        views.setInt(android.R.id.background, "setBackgroundResource", shelf.ground)
        views.setViewVisibility(R.id.empty, if (records.isEmpty()) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.covers, if (records.isEmpty()) View.GONE else View.VISIBLE)
        PLACES.forEachIndexed { i, place ->
            val record = records.getOrNull(i)
            // A short row keeps the size it would have when full.
            views.setViewVisibility(place, if (i >= room) View.GONE else if (record == null) View.INVISIBLE else View.VISIBLE)
            if (record == null) return@forEachIndexed
            views.setImageViewBitmap(place, shelf.picture(record))
            views.setContentDescription(place, "${record.optString("title")}, ${record.optString("by")}")
            views.setOnClickPendingIntent(place, ask(context, "item/${record.optString("key")}"))
        }
        views.setOnClickPendingIntent(android.R.id.background, ask(context, if (records.isEmpty()) "search" else "library"))
        manager.updateAppWidget(id, views)
    }

    private companion object {
        val PLACES = intArrayOf(
            R.id.cover1, R.id.cover2, R.id.cover3, R.id.cover4, R.id.cover5, R.id.cover6, R.id.cover7, R.id.cover8,
        )
    }
}

class SearchWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val views = RemoteViews(context.packageName, R.layout.widget_search)
        views.setOnClickPendingIntent(R.id.search, ask(context, "search"))
        views.setOnClickPendingIntent(R.id.scan, ask(context, "scan"))
        manager.updateAppWidget(ids, views)
    }
}

object Widgets {
    /** Draws the widgets that show records again. */
    fun refresh(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        for (kind in listOf(RediscoverWidget::class.java, ShelfWidget::class.java)) {
            val ids = manager.getAppWidgetIds(ComponentName(context, kind))
            if (ids.isEmpty()) continue
            context.sendBroadcast(
                Intent(context, kind).setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                    .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
            )
        }
    }
}
