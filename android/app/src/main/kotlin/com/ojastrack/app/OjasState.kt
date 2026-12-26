package com.ojastrack.app

import android.app.PendingIntent
import android.content.Context
import android.net.Uri
import android.text.format.DateFormat
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/**
 * What the app saved for its widgets and quick-panel tiles
 * (lib/features/widget/widget_snapshot.dart), read for the moment it is drawn.
 *
 * "Now" and "next" come from the clock, so they stay right between the app's
 * updates, and after midnight the new day's plan shows before the app has run.
 */
class OjasState(context: Context, now: Calendar = Calendar.getInstance()) {
    class Item(val id: String, val title: String, val start: Int, val end: Int, val done: Boolean)

    private val state: JSONObject = try {
        JSONObject(HomeWidgetPlugin.getData(context).getString(STATE_KEY, null) ?: "{}")
    } catch (e: Exception) {
        JSONObject()
    }

    /** Today as the app writes days: 2026-12-26. */
    val today: String = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(now.time)
    private val nowMin = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)
    private val clock24 = DateFormat.is24HourFormat(context)

    /** Whether the numbers are today's; once the date turns they wait for the app. */
    private val isToday = state.optString("day") == today

    /** Today's plan: the saved one, or the next day's once the date has turned. Null before the app has saved one. */
    val items: List<Item>? = when {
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
    val proteinOn = state.optBoolean("proteinOn", false)

    /** Your one-tap water size: what the water buttons show and add. */
    val waterTapMl = state.optInt("waterTapMl", 250).coerceIn(50, 2000)

    /** Set up, with a water goal. Before onboarding, or once everything is erased, the widgets ask to open the app. */
    val ready get() = waterGoalMl > 0

    /** What's on now, leaving out [skip] (ids just ticked off from a tile). */
    fun current(skip: Set<String> = emptySet()): Item? =
        items?.firstOrNull { !it.done && it.id !in skip && it.start <= nowMin && nowMin < it.end }

    /** What starts next today. */
    fun next(skip: Set<String> = emptySet()): Item? =
        items?.filter { !it.done && it.id !in skip && it.start > nowMin }?.minByOrNull { it.start }

    /** Something to try saying, a different one every 20 minutes. */
    fun hint(): String {
        val hints = state.optJSONArray("hints")
        val count = hints?.length() ?: 0
        if (hints == null || count == 0) return "Drank 2 glasses of water"
        val slot = (System.currentTimeMillis() / (20 * 60 * 1000L)) % count
        return hints.optString(slot.toInt(), "Drank 2 glasses of water")
    }

    /** Minutes of the day as the phone shows times: 7:30 PM or 19:30. */
    fun time(minuteOfDay: Int): String {
        val m = ((minuteOfDay % 1440) + 1440) % 1440
        val h = m / 60
        val mm = (m % 60).toString().padStart(2, '0')
        if (clock24) return "$h:$mm"
        val h12 = if (h % 12 == 0) 12 else h % 12
        return "$h12:$mm ${if (h < 12) "AM" else "PM"}"
    }

    /** "3 of 7 done · 5-day streak" */
    fun summary(): String {
        val list = items ?: return ""
        val done = "${list.count { it.done }} of ${list.size} done"
        return if (streak > 1) "$done · $streak-day streak" else done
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

    companion object {
        /** Where the app saves the state (kWidgetStateKey in Dart). */
        const val STATE_KEY = "ojas_state"

        /** Millilitres as litres the way the app writes them: 1.2, 3. */
        fun litres(ml: Int): String {
            val l = ml / 1000.0
            return if (l == Math.floor(l)) String.format(Locale.US, "%.0f", l) else String.format(Locale.US, "%.1f", l)
        }

        /** 1,000 */
        fun ml(ml: Int): String = String.format(Locale.US, "%,d", ml)

        /** Opens the app, and with [action] does something at once (QuickAction in Dart): say, meal, water, water-day, focus, remind. */
        fun link(action: String? = null): Uri =
            Uri.parse(if (action == null) "ojastrack://widget/open" else "ojastrack://widget/open?do=$action")

        fun open(context: Context, action: String? = null): PendingIntent =
            HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, link(action))

        /** Adds [ml] of water in the background, without opening the app. */
        fun addWater(context: Context, ml: Int): PendingIntent =
            HomeWidgetBackgroundIntent.getBroadcast(context, Uri.parse("ojastrack://widget/water?ml=$ml"))

        /** Ticks [item] off in the background. */
        fun done(context: Context, item: Item, day: String): PendingIntent =
            HomeWidgetBackgroundIntent.getBroadcast(
                context,
                Uri.parse("ojastrack://widget/done?id=${Uri.encode(item.id)}&day=$day"),
            )
    }
}
