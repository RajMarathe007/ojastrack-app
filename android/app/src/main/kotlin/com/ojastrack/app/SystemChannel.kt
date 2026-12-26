package com.ojastrack.app

import android.app.Activity
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Tells the app whether the phone can make a sound right now (silent mode,
 * Do not disturb), opens the settings screens that fix it, and plays alert
 * sounds so you can pick one.
 */
class SystemChannel(private val activity: Activity) {
    private var player: MediaPlayer? = null

    /** Whether a buzz this channel started may still be going. */
    private var buzzing = false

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
                "playTone" -> result.success(
                    playTone(
                        call.argument<String>("file"),
                        call.argument<Boolean>("alarm") == true,
                        call.argument<LongArray>("buzz"),
                    )
                )
                "stopTone" -> {
                    stopTone()
                    result.success(null)
                }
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

    /**
     * Plays the sound res/raw/[file] the way an alert would: on the alarm
     * volume for timers, else the notification volume. With [buzz], buzzes
     * that pattern instead. Answers "playing", "muted" (it plays, but nothing
     * will be heard now: volume, sound mode or Do not disturb) or "failed".
     */
    private fun playTone(file: String?, alarm: Boolean, buzz: LongArray?): String {
        stopTone()
        if (buzz != null) {
            // An alert doesn't buzz on silent, or while Do not disturb holds
            // it back: nor does the preview, which says why instead.
            if (stilled(alarm)) return "muted"
            return if (vibrate(buzz)) "playing" else "failed"
        }
        if (file == null) return "failed"
        val p = MediaPlayer()
        return try {
            p.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(if (alarm) AudioAttributes.USAGE_ALARM else AudioAttributes.USAGE_NOTIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            p.setDataSource(activity, Uri.parse("android.resource://${activity.packageName}/raw/$file"))
            p.setOnCompletionListener {
                it.release()
                if (player === it) player = null
            }
            p.prepare()
            p.start()
            player = p
            if (silenced(alarm)) "muted" else "playing"
        } catch (e: Exception) {
            if (player === p) player = null
            p.release()
            "failed"
        }
    }

    /**
     * Whether a sound played as an alarm, or as a notification, goes unheard
     * right now: its volume is off, the phone is on silent or vibrate
     * (notifications only), or Do not disturb holds it back (notifications;
     * alarms only in total silence).
     */
    private fun silenced(alarm: Boolean): Boolean {
        val audio = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        return if (alarm) {
            audio.getStreamVolume(AudioManager.STREAM_ALARM) == 0 || heldBack(alarm)
        } else {
            audio.getStreamVolume(AudioManager.STREAM_NOTIFICATION) == 0 ||
                audio.ringerMode != AudioManager.RINGER_MODE_NORMAL ||
                heldBack(alarm)
        }
    }

    /**
     * Whether an alert's buzz is held back right now: Android doesn't buzz
     * for any alert with the phone on silent, nor for one Do not disturb
     * holds back.
     */
    private fun stilled(alarm: Boolean): Boolean {
        val audio = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val silent = audio.ringerMode == AudioManager.RINGER_MODE_SILENT
        if (!alarm) return silent || heldBack(alarm)
        // Do not disturb tells apps the phone is silent even when it lets
        // alarms through, and they still buzz then. Alarms only, or total
        // silence, makes the phone silent for them too.
        return when (interruptionFilter()) {
            NotificationManager.INTERRUPTION_FILTER_NONE,
            NotificationManager.INTERRUPTION_FILTER_ALARMS -> true
            NotificationManager.INTERRUPTION_FILTER_PRIORITY -> false
            else -> silent
        }
    }

    /** Whether Do not disturb holds back an alert: alarms only in total silence. */
    private fun heldBack(alarm: Boolean): Boolean {
        val filter = interruptionFilter()
        return if (alarm) {
            filter == NotificationManager.INTERRUPTION_FILTER_NONE
        } else {
            filter != NotificationManager.INTERRUPTION_FILTER_ALL &&
                filter != NotificationManager.INTERRUPTION_FILTER_UNKNOWN
        }
    }

    private fun interruptionFilter(): Int =
        (activity.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).currentInterruptionFilter

    private fun stopTone() {
        if (buzzing) {
            buzzing = false
            vibrator().cancel()
        }
        val p = player ?: return
        player = null
        try {
            p.stop()
        } catch (e: IllegalStateException) {
            // Already finished.
        }
        p.release()
    }

    private fun vibrator(): Vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        (activity.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
    } else {
        @Suppress("DEPRECATION")
        activity.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
    }

    private fun vibrate(pattern: LongArray): Boolean {
        val vibrator = vibrator()
        if (!vibrator.hasVibrator()) return false
        vibrator.vibrate(VibrationEffect.createWaveform(pattern, -1))
        buzzing = true
        return true
    }

    private fun open(intent: Intent): Boolean = try {
        activity.startActivity(intent)
        true
    } catch (e: ActivityNotFoundException) {
        false
    }
}
