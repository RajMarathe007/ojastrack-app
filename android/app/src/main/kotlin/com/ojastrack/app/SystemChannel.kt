package com.ojastrack.app

import android.app.Activity
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Tells the app whether the phone can make a sound right now (silent mode,
 * Do not disturb) and opens the settings screens that fix it.
 */
class SystemChannel(private val activity: Activity) {
    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.ojastrack.app/system").setMethodCallHandler { call, result ->
            when (call.method) {
                "soundState" -> result.success(soundState())
                "openNotificationSettings" -> {
                    val channel = call.argument<String>("channel")
                    val intent = if (channel != null) {
                        Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                            .putExtra(Settings.EXTRA_CHANNEL_ID, channel)
                    } else {
                        Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                    }
                    result.success(open(intent))
                }
                "openDndSettings" -> result.success(
                    open(Intent("android.settings.ZEN_MODE_SETTINGS")) || open(Intent(Settings.ACTION_SOUND_SETTINGS))
                )
                else -> result.notImplemented()
            }
        }
    }

    private fun soundState(): Map<String, Any> {
        val audio = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val notifications = activity.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val ringer = when (audio.ringerMode) {
            AudioManager.RINGER_MODE_SILENT -> "silent"
            AudioManager.RINGER_MODE_VIBRATE -> "vibrate"
            else -> "normal"
        }
        val filter = notifications.currentInterruptionFilter
        val dnd = filter != NotificationManager.INTERRUPTION_FILTER_ALL &&
            filter != NotificationManager.INTERRUPTION_FILTER_UNKNOWN
        return mapOf("ringer" to ringer, "dnd" to dnd)
    }

    private fun open(intent: Intent): Boolean = try {
        activity.startActivity(intent)
        true
    } catch (e: ActivityNotFoundException) {
        false
    }
}
