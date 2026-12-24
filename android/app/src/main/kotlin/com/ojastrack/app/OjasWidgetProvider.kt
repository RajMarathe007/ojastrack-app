package com.ojastrack.app

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.text.format.DateFormat
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/**
 * The home-screen widget: the Day Score, what's on now or next, and water and
 * protein, with buttons to add your one-tap water size and to tick off the
 * current activity.
 *
 * The app saves what to show as one JSON string (lib/features/widget/); this
 * class only draws it. It picks "now" and "next" from the clock itself, so the
 * widget stays right between the app's updates, and after midnight it shows
 * the new day's plan before the app has run.
 */
class OjasWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val views = render(context, widgetData)
        for (id in appWidgetIds) appWidgetManager.updateAppWidget(id, views)
    }

    private class Item(val id: String, val title: String, val start: Int, val end: Int, val done: Boolean)

    private fun render(context: Context, data: SharedPreferences): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.ojas_widget)
        val state = try {
            JSONObject(data.getString(STATE_KEY, null) ?: "{}")
        } catch (e: Exception) {
            JSONObject()
        }
        val now = Calendar.getInstance()
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(now.time)
        val nowMin = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)
        val clock24 = DateFormat.is24HourFormat(context)

        // Today's numbers, or the next day's plan once the date has turned.
        val isToday = state.optString("day") == today
        val items = when {
            isToday -> items(state.optJSONArray("items"))
            state.optString("nextDay") == today -> items(state.optJSONArray("nextItems"))
            else -> null
        }
        val score = if (isToday) state.optInt("score", 0).coerceIn(0, 100) else 0
        val streak = state.optInt("streak", 0)
        val waterMl = if (isToday) state.optInt("waterMl", 0) else 0
        val waterGoalMl = state.optInt("waterGoalMl", 0)
        val proteinG = if (isToday) state.optInt("proteinG", 0) else 0
        val proteinGoalG = state.optInt("proteinGoalG", 0)
        // Your one-tap water size: what the water button shows and adds.
        val waterTapMl = state.optInt("waterTapMl", 250).coerceIn(50, 2000)

        views.setProgressBar(R.id.score_ring, 100, score, false)
        views.setTextViewText(R.id.score, score.toString())

        val current = items?.firstOrNull { !it.done && it.start <= nowMin && nowMin < it.end }
        val next = items?.filter { !it.done && it.start > nowMin }?.minByOrNull { it.start }
        val (label, title, subtitle) = when {
            items == null -> Triple("TODAY", "Open OjasTrack", "to see your day")
            current != null -> Triple(
                "NOW · UNTIL ${time(current.end, clock24).uppercase(Locale.getDefault())}",
                current.title,
                next?.let { "Then ${it.title} at ${time(it.start, clock24)}" } ?: summary(items, streak),
            )
            next != null -> Triple(
                "NEXT · ${time(next.start, clock24).uppercase(Locale.getDefault())}",
                next.title,
                summary(items, streak),
            )
            items.isEmpty() -> Triple("TODAY", "A free day", "Nothing planned")
            items.all { it.done } -> Triple("TODAY", "All done for today", summary(items, streak))
            else -> Triple("TODAY", "That’s the day", summary(items, streak))
        }
        views.setTextViewText(R.id.label, label)
        views.setTextViewText(R.id.title, title)
        views.setTextViewText(R.id.subtitle, subtitle)

        // Done ticks off what's on now, without opening the app.
        if (current != null) {
            views.setViewVisibility(R.id.done, View.VISIBLE)
            views.setOnClickPendingIntent(
                R.id.done,
                HomeWidgetBackgroundIntent.getBroadcast(
                    context,
                    Uri.parse("ojastrack://widget/done?id=${Uri.encode(current.id)}&day=$today"),
                ),
            )
        } else {
            views.setViewVisibility(R.id.done, View.GONE)
        }

        // No goal means nothing to show yet: not set up, or everything erased.
        if (waterGoalMl > 0) {
            views.setViewVisibility(R.id.water_row, View.VISIBLE)
            views.setTextViewText(R.id.water_text, "${litres(waterMl)} of ${litres(waterGoalMl)} L water")
            views.setProgressBar(R.id.water_bar, waterGoalMl, waterMl.coerceIn(0, waterGoalMl), false)
            views.setTextViewText(R.id.add_water, "+${String.format(Locale.US, "%,d", waterTapMl)} ml")
            views.setOnClickPendingIntent(
                R.id.add_water,
                HomeWidgetBackgroundIntent.getBroadcast(context, Uri.parse("ojastrack://widget/water?ml=$waterTapMl")),
            )
        } else {
            views.setViewVisibility(R.id.water_row, View.GONE)
        }

        if (state.optBoolean("proteinOn", false) && proteinGoalG > 0) {
            views.setViewVisibility(R.id.protein_row, View.VISIBLE)
            views.setTextViewText(R.id.protein_text, "$proteinG of $proteinGoalG g protein")
            views.setProgressBar(R.id.protein_bar, proteinGoalG, proteinG.coerceIn(0, proteinGoalG), false)
        } else {
            views.setViewVisibility(R.id.protein_row, View.GONE)
        }

        views.setOnClickPendingIntent(
            android.R.id.background,
            HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("ojastrack://widget/open")),
        )
        return views
    }

    private fun items(array: JSONArray?): List<Item> {
        if (array == null) return emptyList()
        val list = ArrayList<Item>(array.length())
        for (i in 0 until array.length()) {
            val o = array.optJSONObject(i) ?: continue
            list.add(Item(o.optString("id"), o.optString("t"), o.optInt("s"), o.optInt("e"), o.optBoolean("d")))
        }
        return list
    }

    /** "3 of 7 done · 5-day streak" */
    private fun summary(items: List<Item>, streak: Int): String {
        val done = "${items.count { it.done }} of ${items.size} done"
        return if (streak > 1) "$done · $streak-day streak" else done
    }

    /** Minutes of the day as the phone shows times: 7:30 PM or 19:30. */
    private fun time(minuteOfDay: Int, clock24: Boolean): String {
        val m = ((minuteOfDay % 1440) + 1440) % 1440
        val h = m / 60
        val mm = (m % 60).toString().padStart(2, '0')
        if (clock24) return "$h:$mm"
        val h12 = if (h % 12 == 0) 12 else h % 12
        return "$h12:$mm ${if (h < 12) "AM" else "PM"}"
    }

    /** Millilitres as litres the way the app writes them: 1.2, 3. */
    private fun litres(ml: Int): String {
        val l = ml / 1000.0
        return if (l == Math.floor(l)) String.format(Locale.US, "%.0f", l) else String.format(Locale.US, "%.1f", l)
    }

    companion object {
        /** Where the app saves the widget's state (kWidgetStateKey in Dart). */
        const val STATE_KEY = "ojas_state"
    }
}
