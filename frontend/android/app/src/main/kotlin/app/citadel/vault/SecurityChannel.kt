package app.citadel.vault

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.security.keystore.StrongBoxUnavailableException
import android.util.Log
import android.view.WindowManager
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG
import androidx.biometric.BiometricManager.Authenticators.DEVICE_CREDENTIAL
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Platform security bridge.
 *
 * Biometric unlock design: a 256-bit AES-GCM key lives in the Android Keystore
 * (StrongBox when available) with `setUserAuthenticationRequired(true)`. The
 * key material never leaves secure hardware and the OS will only perform an
 * encrypt/decrypt with it inside a BiometricPrompt authenticated with a
 * CryptoObject. The vault key (VEK) is wrapped with this key; the wrapped blob
 * is stored by Dart. A successful fingerprint therefore *releases a key* - it is
 * not a boolean gate that could be bypassed by patching the app.
 *
 * The key is invalidated by the OS when biometrics are re-enrolled, which
 * forces a master-password unlock.
 */
class SecurityChannel(
    private val activity: MainActivity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL)

    // Clipboard auto-clear runs natively so it fires even while the app is in
    // the background (the usual case: copy, switch app, paste).
    private val mainHandler = Handler(Looper.getMainLooper())
    private var clearTask: Runnable? = null
    private var ourClipSha256: String? = null

    init {
        channel.setMethodCallHandler(this)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "setSecureScreen" -> {
                    setSecureScreen(call.argument<Boolean>("enabled") ?: true)
                    result.success(null)
                }
                "copyToClipboard" -> {
                    copyToClipboard(
                        call.argument<String>("text") ?: "",
                        call.argument<Boolean>("sensitive") ?: true,
                        call.argument<Int>("clearAfterMs") ?: 0,
                    )
                    result.success(null)
                }
                "clearClipboardIfMatches" ->
                    result.success(clearClipboardIfMatches(call.argument<String>("sha256") ?: "", force = false))
                // Per app-signing-key + user-profile id that survives reinstalls.
                // Only ever used hashed with the account id (device dedupe).
                "installTagSource" -> result.success(
                    Settings.Secure.getString(activity.contentResolver, Settings.Secure.ANDROID_ID)
                )
                "biometricStatus" -> result.success(biometricStatus())
                "biometricEncrypt" -> biometricEncrypt(call, result)
                "biometricDecrypt" -> biometricDecrypt(call, result)
                "biometricDeleteKey" -> {
                    val alias = call.argument<String>("alias")
                    if (alias != null) deleteKey(alias) else deleteAllKeys()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            // Never include payloads in error messages.
            result.error("native_error", e.javaClass.simpleName, null)
        }
    }

    // ---------------------------------------------------------------- screen

    private fun setSecureScreen(enabled: Boolean) {
        activity.runOnUiThread {
            if (enabled) {
                activity.window.setFlags(
                    WindowManager.LayoutParams.FLAG_SECURE,
                    WindowManager.LayoutParams.FLAG_SECURE,
                )
            } else {
                activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
        }
    }

    // ------------------------------------------------------------- clipboard

    private fun clipboard(): ClipboardManager =
        activity.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager

    private fun copyToClipboard(text: String, sensitive: Boolean, clearAfterMs: Int) {
        val clip = ClipData.newPlainText("Citadel", text)
        if (sensitive) {
            // Hides the value from the Android 13+ clipboard preview overlay
            // and keyboard clipboard suggestions that honour the flag.
            clip.description.extras = PersistableBundle().apply {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
                } else {
                    putBoolean("android.content.extra.IS_SENSITIVE", true)
                }
            }
        }
        clipboard().setPrimaryClip(clip)
        ourClipSha256 = sha256Hex(text)
        clearTask?.let { mainHandler.removeCallbacks(it) }
        clearTask = null
        if (clearAfterMs > 0) {
            val task = Runnable {
                clearTask = null
                val hash = ourClipSha256 ?: return@Runnable
                val r = clearClipboardIfMatches(hash, force = true)
                if (isDebuggable()) Log.i(LOG_TAG, "clipboard auto-clear: $r")
            }
            clearTask = task
            mainHandler.postDelayed(task, clearAfterMs.toLong())
        }
    }

    private fun isDebuggable(): Boolean =
        (activity.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0

    private fun sha256Hex(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }

    private fun wipeClipboard() {
        val cm = clipboard()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            cm.clearPrimaryClip()
        } else {
            cm.setPrimaryClip(ClipData.newPlainText("", ""))
        }
        ourClipSha256 = null
    }

    /**
     * Clears the clipboard if it still holds the value we copied (compared by
     * SHA-256 so the plaintext never crosses the channel twice).
     *
     * Android 10+ hides the clipboard from apps without window focus - even
     * `hasPrimaryClip()` reports false - so "empty" cannot be trusted then.
     * Without focus we either report "unreadable" or, when [force] is set
     * (the scheduled auto-clear), wipe it blind: for a password manager a
     * lingering secret is worse than clearing something copied moments later.
     *
     * Returns: "cleared", "cleared_blind", "changed", "empty" or "unreadable".
     */
    private fun clearClipboardIfMatches(expectedSha256: String, force: Boolean): String {
        val cm = clipboard()
        val canRead = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || activity.hasWindowFocus()
        if (!canRead) {
            if (!force) return "unreadable"
            wipeClipboard()
            return "cleared_blind"
        }
        if (!cm.hasPrimaryClip()) return "empty"
        val clip = cm.primaryClip ?: return "unreadable"
        if (clip.itemCount == 0) return "empty"
        val text = clip.getItemAt(0).coerceToText(activity)?.toString() ?: return "unreadable"
        if (!MessageDigest.isEqual(sha256Hex(text).toByteArray(), expectedSha256.lowercase().toByteArray())) {
            return "changed"
        }
        wipeClipboard()
        return "cleared"
    }

    // ------------------------------------------------------------- biometric

    private fun authenticators(allowDeviceCredential: Boolean): Int =
        if (allowDeviceCredential && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            BIOMETRIC_STRONG or DEVICE_CREDENTIAL
        } else {
            BIOMETRIC_STRONG
        }

    private fun biometricStatus(): Map<String, Any> {
        val bm = BiometricManager.from(activity)
        val strong = bm.canAuthenticate(BIOMETRIC_STRONG)
        val withCredential =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                bm.canAuthenticate(BIOMETRIC_STRONG or DEVICE_CREDENTIAL)
            } else {
                BiometricManager.BIOMETRIC_ERROR_UNSUPPORTED
            }
        return mapOf(
            "strongBiometric" to (strong == BiometricManager.BIOMETRIC_SUCCESS),
            "strongBiometricCode" to strong,
            "deviceCredential" to (withCredential == BiometricManager.BIOMETRIC_SUCCESS),
            "noneEnrolled" to (strong == BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED),
            "keyExists" to keyExists(),
        )
    }

    private fun keyStore(): KeyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }

    private fun ourAliases(): List<String> =
        keyStore().aliases().toList().filter { it.startsWith(KEY_PREFIX) || it == LEGACY_ALIAS }

    private fun keyExists(): Boolean = ourAliases().isNotEmpty()

    private fun deleteKey(alias: String) {
        val ks = keyStore()
        if (ks.containsAlias(alias)) ks.deleteEntry(alias)
    }

    private fun deleteAllKeys() = ourAliases().forEach(::deleteKey)

    /**
     * Each enrollment gets its own alias. The previous key is only deleted by
     * Dart *after* the new wrapped blob has been persisted, so an interrupted
     * enrollment can never leave a blob that no longer matches its key.
     */
    private fun createKey(alias: String, allowDeviceCredential: Boolean): SecretKey {
        fun build(strongBox: Boolean): KeyGenParameterSpec {
            val b = KeyGenParameterSpec.Builder(
                alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setUserAuthenticationRequired(true)
                .setInvalidatedByBiometricEnrollment(true)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val types = if (allowDeviceCredential) {
                    KeyProperties.AUTH_BIOMETRIC_STRONG or KeyProperties.AUTH_DEVICE_CREDENTIAL
                } else {
                    KeyProperties.AUTH_BIOMETRIC_STRONG
                }
                // 0 seconds = every single use requires a fresh authentication.
                b.setUserAuthenticationParameters(0, types)
            }
            if (strongBox && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                b.setIsStrongBoxBacked(true)
            }
            return b.build()
        }

        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        // Prefer StrongBox (dedicated secure element). Many devices lack it or
        // reject some parameter combinations there, so fall back to the TEE.
        return try {
            generator.init(build(strongBox = true))
            generator.generateKey()
        } catch (e: StrongBoxUnavailableException) {
            generator.init(build(strongBox = false))
            generator.generateKey()
        } catch (e: java.security.ProviderException) {
            generator.init(build(strongBox = false))
            generator.generateKey()
        }
    }

    private fun loadKey(alias: String): SecretKey? = keyStore().getKey(alias, null) as? SecretKey

    private fun biometricEncrypt(call: MethodCall, result: MethodChannel.Result) {
        val plain = call.argument<ByteArray>("data") ?: return result.error("bad_args", "data", null)
        val allowCred = call.argument<Boolean>("allowDeviceCredential") ?: false
        val alias = KEY_PREFIX + java.util.UUID.randomUUID().toString()
        val key = createKey(alias, allowCred)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, key)
        prompt(call, cipher, allowCred, result, onFailure = { deleteKey(alias) }) { c ->
            val ct = c.doFinal(plain)
            mapOf("iv" to c.iv, "ct" to ct, "alias" to alias)
        }
    }

    private fun biometricDecrypt(call: MethodCall, result: MethodChannel.Result) {
        val iv = call.argument<ByteArray>("iv") ?: return result.error("bad_args", "iv", null)
        val ct = call.argument<ByteArray>("ct") ?: return result.error("bad_args", "ct", null)
        val allowCred = call.argument<Boolean>("allowDeviceCredential") ?: false
        val alias = call.argument<String>("alias") ?: LEGACY_ALIAS
        val key = loadKey(alias) ?: return result.error("no_key", "Biometric key missing", null)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        try {
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv))
        } catch (e: KeyPermanentlyInvalidatedException) {
            deleteKey(alias)
            return result.error("invalidated", "Biometric enrollment changed", null)
        }
        prompt(call, cipher, allowCred, result) { c -> c.doFinal(ct) }
    }

    private fun prompt(
        call: MethodCall,
        cipher: Cipher,
        allowDeviceCredential: Boolean,
        result: MethodChannel.Result,
        onFailure: () -> Unit = {},
        onCipher: (Cipher) -> Any,
    ) {
        val title = call.argument<String>("title") ?: "Unlock vault"
        val subtitle = call.argument<String>("subtitle")
        val builder = BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setConfirmationRequired(false)
            .setAllowedAuthenticators(authenticators(allowDeviceCredential))
        if (subtitle != null) builder.setSubtitle(subtitle)
        if (!(allowDeviceCredential && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R)) {
            builder.setNegativeButtonText(call.argument<String>("cancel") ?: "Use master password")
        }

        var replied = false
        val callback = object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(res: BiometricPrompt.AuthenticationResult) {
                if (replied) return
                replied = true
                try {
                    val c = res.cryptoObject?.cipher
                    if (c == null) {
                        onFailure()
                        return result.error("no_cipher", "No crypto object", null)
                    }
                    result.success(onCipher(c))
                } catch (e: Exception) {
                    onFailure()
                    result.error("crypto_failed", e.javaClass.simpleName, null)
                }
            }

            override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                if (replied) return
                replied = true
                onFailure()
                val code = when (errorCode) {
                    BiometricPrompt.ERROR_USER_CANCELED,
                    BiometricPrompt.ERROR_NEGATIVE_BUTTON,
                    BiometricPrompt.ERROR_CANCELED -> "cancelled"
                    BiometricPrompt.ERROR_LOCKOUT,
                    BiometricPrompt.ERROR_LOCKOUT_PERMANENT -> "lockout"
                    else -> "auth_error"
                }
                result.error(code, errString.toString(), errorCode)
            }
        }
        activity.runOnUiThread {
            BiometricPrompt(activity, ContextCompat.getMainExecutor(activity), callback)
                .authenticate(builder.build(), BiometricPrompt.CryptoObject(cipher))
        }
    }

    companion object {
        private const val LOG_TAG = "Citadel"
        const val CHANNEL = "app.citadel.vault/security"
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val LEGACY_ALIAS = "citadel_biometric_vek_wrap_v1"
        private const val KEY_PREFIX = "citadel_bio_v2_"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
    }
}
