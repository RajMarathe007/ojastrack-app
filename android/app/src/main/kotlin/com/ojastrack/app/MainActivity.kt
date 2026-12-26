package com.ojastrack.app

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * A FlutterFragmentActivity, because fingerprint unlock (local_auth) and the
 * Health Connect permission screen (health) both need a ComponentActivity.
 */
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        SystemChannel(this).attach(messenger)
        VoiceChannel(this).attach(messenger)
        SecureChannel(this).attach(messenger)
        BackupChannel(this).attach(messenger)
        LinkChannel(this).attach(messenger)
        HealthSettingsChannel(this).attach(messenger)
        QuickChannel(this).attach(messenger)
        Shortcuts.publish(this)
    }
}
