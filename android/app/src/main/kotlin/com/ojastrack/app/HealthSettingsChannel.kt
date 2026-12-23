package com.ojastrack.app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Opens Health Connect, where the owner sees and removes what OjasTrack may
 * read: OjasTrack's own page where the phone allows it, else Health
 * Connect's main screen, else its app info. The health plugin has no call
 * for this.
 */
class HealthSettingsChannel(private val activity: Activity) {
    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.ojastrack.app/health").setMethodCallHandler { call, result ->
            when (call.method) {
                "openHealthConnect" -> result.success(openHealthConnect())
                else -> result.notImplemented()
            }
        }
    }

    private fun openHealthConnect(): Boolean {
        val tries = mutableListOf<Intent>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            // Android 14 and later: Health Connect is part of the system.
            tries += Intent("android.health.connect.action.MANAGE_HEALTH_PERMISSIONS")
                .putExtra(Intent.EXTRA_PACKAGE_NAME, activity.packageName)
            tries += Intent("android.health.connect.action.HEALTH_HOME_SETTINGS")
        }
        // Android 13 and earlier: the Health Connect app.
        tries += Intent("androidx.health.ACTION_HEALTH_CONNECT_SETTINGS")
        tries += Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$HEALTH_CONNECT"))
        return tries.any { open(it) }
    }

    private fun open(intent: Intent): Boolean = try {
        activity.startActivity(intent)
        true
    } catch (e: ActivityNotFoundException) {
        false
    } catch (e: SecurityException) {
        false
    }

    private companion object {
        const val HEALTH_CONNECT = "com.google.android.apps.healthdata"
    }
}
