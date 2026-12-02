package com.sheersh.arrdeck

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * Home-screen widget: active downloads with progress, total speed and the next release.
 * The Flutter side (lib/data/surfaces.dart) writes the values; this only draws them.
 */
class DownloadsWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.downloads_widget)
            bind(views, widgetData)
            views.setOnClickPendingIntent(
                R.id.widget_root,
                HomeWidgetLaunchIntent.getActivity(
                    context,
                    MainActivity::class.java,
                    Uri.parse("arrdeck://downloads?homeWidget=1"),
                ),
            )
            rows.forEachIndexed { index, row ->
                val link = widgetData.getString("item${index}_link", "").orEmpty()
                if (link.isNotEmpty()) {
                    views.setOnClickPendingIntent(
                        row.container,
                        HomeWidgetLaunchIntent.getActivity(
                            context,
                            MainActivity::class.java,
                            Uri.parse(link),
                        ),
                    )
                }
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }

    private fun bind(v: RemoteViews, d: SharedPreferences) {
        val updated = number(d, "updated")
        if (updated == 0L) {
            v.setTextViewText(R.id.headline, "Open ArrDeck to load downloads")
            v.setTextViewText(R.id.speed, "")
            for (row in rows) v.setViewVisibility(row.container, View.GONE)
            v.setViewVisibility(R.id.next, View.GONE)
            return
        }
        v.setTextViewText(R.id.headline, d.getString("headline", "") ?: "")
        v.setTextViewText(R.id.speed, d.getString("speed", "") ?: "")
        val problems = number(d, "problems")
        v.setViewVisibility(R.id.problems, if (problems > 0) View.VISIBLE else View.GONE)
        v.setTextViewText(
            R.id.problems,
            if (problems == 1L) "1 service not connected" else "$problems services not connected",
        )

        rows.forEachIndexed { i, row ->
            val title = d.getString("item${i}_title", "") ?: ""
            if (title.isEmpty()) {
                v.setViewVisibility(row.container, View.GONE)
            } else {
                v.setViewVisibility(row.container, View.VISIBLE)
                v.setTextViewText(row.title, title)
                v.setTextViewText(row.sub, d.getString("item${i}_sub", "") ?: "")
                v.setProgressBar(row.progress, 100, number(d, "item${i}_progress").toInt(), false)
            }
        }

        val next = d.getString("next_title", "") ?: ""
        if (next.isEmpty()) {
            v.setViewVisibility(R.id.next, View.GONE)
        } else {
            val sub = d.getString("next_sub", "") ?: ""
            v.setViewVisibility(R.id.next, View.VISIBLE)
            v.setTextViewText(R.id.next, if (sub.isEmpty()) "Next: $next" else "Next: $next · $sub")
        }
    }

    /** Dart ints arrive as Int or Long depending on size. */
    private fun number(d: SharedPreferences, key: String): Long =
        when (val x = d.all[key]) {
            is Int -> x.toLong()
            is Long -> x
            is Float -> x.toLong()
            else -> 0L
        }

    private data class Row(val container: Int, val title: Int, val sub: Int, val progress: Int)

    private val rows = listOf(
        Row(R.id.item0, R.id.item0_title, R.id.item0_sub, R.id.item0_progress),
        Row(R.id.item1, R.id.item1_title, R.id.item1_sub, R.id.item1_progress),
        Row(R.id.item2, R.id.item2_title, R.id.item2_sub, R.id.item2_progress),
    )
}
