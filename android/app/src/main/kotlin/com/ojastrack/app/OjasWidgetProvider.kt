package com.ojastrack.app

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import java.util.Locale

/**
 * The Today widget: the Day Score, what's on now or next, and water and
 * protein, with buttons to add your one-tap water size and to tick off the
 * current activity.
 *
 * The app saves what to show as one JSON string (lib/features/widget/), which
 * [OjasState] reads; this class only draws it.
 */
class OjasWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val views = render(context)
        for (id in appWidgetIds) appWidgetManager.updateAppWidget(id, views)
    }

    private fun render(context: Context): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.ojas_widget)
        val s = OjasState(context)
        val items = s.items

        views.setProgressBar(R.id.score_ring, 100, s.score, false)
        views.setTextViewText(R.id.score, s.score.toString())

        val current = s.current()
        val next = s.next()
        val (label, title, subtitle) = when {
            items == null -> Triple("TODAY", "Open OjasTrack", "to see your day")
            current != null -> Triple(
                "NOW · UNTIL ${s.time(current.end).uppercase(Locale.getDefault())}",
                current.title,
                next?.let { "Then ${it.title} at ${s.time(it.start)}" } ?: s.summary(),
            )
            next != null -> Triple(
                "NEXT · ${s.time(next.start).uppercase(Locale.getDefault())}",
                next.title,
                s.summary(),
            )
            items.isEmpty() -> Triple("TODAY", "A free day", "Nothing planned")
            items.all { it.done } -> Triple("TODAY", "All done for today", s.summary())
            else -> Triple("TODAY", "That’s the day", s.summary())
        }
        views.setTextViewText(R.id.label, label)
        views.setTextViewText(R.id.title, title)
        views.setTextViewText(R.id.subtitle, subtitle)

        // Done ticks off what's on now, without opening the app.
        if (current != null) {
            views.setViewVisibility(R.id.done, View.VISIBLE)
            views.setOnClickPendingIntent(R.id.done, OjasState.done(context, current, s.today))
        } else {
            views.setViewVisibility(R.id.done, View.GONE)
        }

        // No goal means nothing to show yet: not set up, or everything erased.
        if (s.ready) {
            views.setViewVisibility(R.id.water_row, View.VISIBLE)
            views.setTextViewText(
                R.id.water_text,
                "${OjasState.litres(s.waterMl)} of ${OjasState.litres(s.waterGoalMl)} L water",
            )
            views.setProgressBar(R.id.water_bar, s.waterGoalMl, s.waterMl.coerceIn(0, s.waterGoalMl), false)
            views.setTextViewText(R.id.add_water, "+${OjasState.ml(s.waterTapMl)} ml")
            views.setOnClickPendingIntent(R.id.add_water, OjasState.addWater(context, s.waterTapMl))
        } else {
            views.setViewVisibility(R.id.water_row, View.GONE)
        }

        if (s.proteinOn && s.proteinGoalG > 0) {
            views.setViewVisibility(R.id.protein_row, View.VISIBLE)
            views.setTextViewText(R.id.protein_text, "${s.proteinG} of ${s.proteinGoalG} g protein")
            views.setProgressBar(R.id.protein_bar, s.proteinGoalG, s.proteinG.coerceIn(0, s.proteinGoalG), false)
        } else {
            views.setViewVisibility(R.id.protein_row, View.GONE)
        }

        views.setOnClickPendingIntent(android.R.id.background, OjasState.open(context))
        return views
    }
}
