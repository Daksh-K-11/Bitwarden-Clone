package app.citadel.vault

import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * FlutterFragmentActivity (not FlutterActivity) is required by BiometricPrompt
 * and by the local_auth plugin.
 */
class MainActivity : FlutterFragmentActivity() {
    private var security: SecurityChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Never let the system capture a recents-screen snapshot of the vault
        // (Android 13+). Screenshots themselves stay governed by the
        // "Block screenshots" setting (FLAG_SECURE).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(false)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        security = SecurityChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onDestroy() {
        security?.dispose()
        security = null
        super.onDestroy()
    }
}
