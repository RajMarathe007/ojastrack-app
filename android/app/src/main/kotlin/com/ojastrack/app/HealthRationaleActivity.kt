package com.ojastrack.app

import android.app.Activity
import android.app.AlertDialog
import android.content.res.Configuration
import android.os.Bundle

/**
 * Health Connect opens this from its permission screens to show why
 * OjasTrack reads health data. A short note that closes again, instead of a
 * second copy of the app.
 */
class HealthRationaleActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val night = (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES
        val theme = if (night) {
            android.R.style.Theme_DeviceDefault_Dialog_Alert
        } else {
            android.R.style.Theme_DeviceDefault_Light_Dialog_Alert
        }
        AlertDialog.Builder(this, theme)
            .setTitle(R.string.health_rationale_title)
            .setMessage(R.string.health_rationale_text)
            .setPositiveButton(android.R.string.ok) { _, _ -> finish() }
            .setOnCancelListener { finish() }
            .show()
    }
}
