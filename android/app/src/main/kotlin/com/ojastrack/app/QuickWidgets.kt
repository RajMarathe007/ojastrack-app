package com.ojastrack.app

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * The water widget: today's water against your goal, a button that adds your
 * one-tap size without opening the app, and a tap anywhere else for the day's
 * water in the app.
 */
class WaterWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val s = OjasState(context)
        val views = RemoteViews(context.packageName, R.layout.water_widget)
        if (s.ready) {
            views.setTextViewText(R.id.water_amount, OjasState.litres(s.waterMl))
            views.setTextViewText(R.id.water_goal, "of ${OjasState.litres(s.waterGoalMl)} L")
            views.setViewVisibility(R.id.water_bar, View.VISIBLE)
            views.setProgressBar(R.id.water_bar, s.waterGoalMl, s.waterMl.coerceIn(0, s.waterGoalMl), false)
            views.setTextViewText(R.id.add_water, "+${OjasState.ml(s.waterTapMl)} ml")
            views.setContentDescription(R.id.add_water, "Add ${OjasState.ml(s.waterTapMl)} ml water")
            views.setOnClickPendingIntent(R.id.add_water, OjasState.addWater(context, s.waterTapMl))
            views.setOnClickPendingIntent(android.R.id.background, OjasState.open(context, "water-day"))
        } else {
            // Not set up yet, or everything erased.
            views.setTextViewText(R.id.water_amount, "0")
            views.setTextViewText(R.id.water_goal, "Set up in OjasTrack")
            views.setViewVisibility(R.id.water_bar, View.GONE)
            views.setTextViewText(R.id.add_water, "Open OjasTrack")
            views.setContentDescription(R.id.add_water, null)
            views.setOnClickPendingIntent(R.id.add_water, OjasState.open(context))
            views.setOnClickPendingIntent(android.R.id.background, OjasState.open(context))
        }
        for (id in appWidgetIds) appWidgetManager.updateAppWidget(id, views)
    }
}

/**
 * Say it: a tap opens OjasTrack listening, and what you say goes in by itself
 * (meals, water, workouts, plans, reminders), with Undo. It suggests something
 * to say, a different line now and then.
 */
class SayWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val s = OjasState(context)
        val views = RemoteViews(context.packageName, R.layout.say_widget)
        views.setTextViewText(R.id.hint, "“${s.hint()}”")
        views.setContentDescription(android.R.id.background, "Say it: log by voice")
        views.setOnClickPendingIntent(android.R.id.background, OjasState.open(context, "say"))
        for (id in appWidgetIds) appWidgetManager.updateAppWidget(id, views)
    }
}

/**
 * The quick bar: Say it, your one-tap water (added in the background, with
 * today's water as a ring around it), a meal, focus and a reminder.
 */
class QuickWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val s = OjasState(context)
        val views = RemoteViews(context.packageName, R.layout.quick_widget)
        views.setOnClickPendingIntent(R.id.q_say, OjasState.open(context, "say"))
        if (s.ready) {
            val tap = OjasState.ml(s.waterTapMl)
            views.setTextViewText(R.id.q_water_text, "+$tap ml")
            views.setProgressBar(R.id.q_water_ring, s.waterGoalMl, s.waterMl.coerceIn(0, s.waterGoalMl), false)
            views.setContentDescription(
                R.id.q_water,
                "Add $tap ml water. ${OjasState.litres(s.waterMl)} of ${OjasState.litres(s.waterGoalMl)} litres today",
            )
            views.setOnClickPendingIntent(R.id.q_water, OjasState.addWater(context, s.waterTapMl))
        } else {
            views.setTextViewText(R.id.q_water_text, "Water")
            views.setProgressBar(R.id.q_water_ring, 100, 0, false)
            views.setContentDescription(R.id.q_water, "Log water")
            views.setOnClickPendingIntent(R.id.q_water, OjasState.open(context, "water"))
        }
        views.setOnClickPendingIntent(R.id.q_meal, OjasState.open(context, "meal"))
        views.setOnClickPendingIntent(R.id.q_focus, OjasState.open(context, "focus"))
        views.setOnClickPendingIntent(R.id.q_remind, OjasState.open(context, "remind"))
        for (id in appWidgetIds) appWidgetManager.updateAppWidget(id, views)
    }
}
