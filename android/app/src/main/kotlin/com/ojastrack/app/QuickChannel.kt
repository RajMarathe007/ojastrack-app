package com.ojastrack.app

import android.app.Activity
import android.app.StatusBarManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build
import android.util.Log
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Adds the quick-panel tiles (QuickTiles.kt) on request: Android 13 and newer
 * ask you in a dialog of their own. Answers "added", "already", "declined",
 * or "unsupported" when it has to be done by hand.
 */
class QuickChannel(private val activity: Activity) {
    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.ojastrack.app/quick").setMethodCallHandler { call, result ->
            when (call.method) {
                "addTile" -> addTile(call.argument<String>("tile"), result)
                else -> result.notImplemented()
            }
        }
    }

    private fun addTile(name: String?, result: MethodChannel.Result) {
        val (service, label, icon) = when (name) {
            "water" -> Triple(WaterTileService::class.java, R.string.tile_water, R.drawable.ic_quick_water)
            "now" -> Triple(NowTileService::class.java, R.string.tile_now, R.drawable.ic_quick_check)
            "say" -> Triple(SayTileService::class.java, R.string.tile_say, R.drawable.ic_quick_mic)
            else -> {
                result.error("tile", "No tile called $name", null)
                return
            }
        }
        if (Build.VERSION.SDK_INT < 33) {
            result.success("unsupported")
            return
        }
        val bar = activity.getSystemService(StatusBarManager::class.java)
        if (bar == null) {
            result.success("unsupported")
            return
        }
        try {
            bar.requestAddTileService(
                ComponentName(activity, service),
                activity.getString(label),
                Icon.createWithResource(activity, icon),
                activity.mainExecutor,
            ) { code ->
                result.success(
                    when (code) {
                        StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED -> "added"
                        StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED -> "already"
                        StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_NOT_ADDED -> "declined"
                        else -> "unsupported"
                    },
                )
            }
        } catch (e: Exception) {
            Log.w("OjasTrack", "Could not ask to add the tile", e)
            result.success("unsupported")
        }
    }
}

/**
 * The shortcuts you get by touching and holding the app icon. They are
 * dynamic, not in the manifest: Android clears the app's screens when a
 * manifest shortcut opens it, and these open it as it is, like a widget tap.
 */
object Shortcuts {
    private class Shortcut(val id: String, val short: String, val long: String, val icon: Int)

    private val all = listOf(
        Shortcut("say", "Say it", "Log by voice", R.drawable.shortcut_say),
        Shortcut("water", "Log water", "Log water", R.drawable.shortcut_water),
        Shortcut("meal", "Log meal", "Log a meal", R.drawable.shortcut_meal),
        Shortcut("remind", "Remind me", "Set a reminder", R.drawable.shortcut_remind),
        Shortcut("focus", "Focus", "Start a focus session", R.drawable.shortcut_focus),
    )

    fun publish(context: Context) {
        val manager = context.getSystemService(ShortcutManager::class.java) ?: return
        val shortcuts = all.take(manager.maxShortcutCountPerActivity).mapIndexed { rank, s ->
            ShortcutInfo.Builder(context, s.id)
                .setShortLabel(s.short)
                .setLongLabel(s.long)
                .setIcon(Icon.createWithResource(context, s.icon))
                .setRank(rank)
                .setIntent(
                    Intent(context, MainActivity::class.java)
                        .setAction(HomeWidgetLaunchIntent.HOME_WIDGET_LAUNCH_ACTION)
                        .setData(OjasState.link(s.id)),
                )
                .build()
        }
        try {
            manager.dynamicShortcuts = shortcuts
        } catch (e: Exception) {
            // Too many changes too quickly; the ones set before stay.
            Log.w("OjasTrack", "Shortcuts not set", e)
        }
    }
}
