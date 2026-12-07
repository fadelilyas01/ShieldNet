package com.shieldnet.shieldnet

import android.app.role.RoleManager
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val CALL_CHANNEL = "com.shieldnet.shieldnet/call_screening"
    private val SECURITY_CHANNEL = "com.shieldnet.security"
    private var pendingRoleResult: MethodChannel.Result? = null
    private val REQUEST_ROLE_CODE = 1001

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        maybeRunDebugLatencyBenchmark(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        maybeRunDebugLatencyBenchmark(intent)
    }

    /**
     * Exécute un banc de latence matériel (N=250) sur le pipeline de filtrage local
     * UNIQUEMENT en build debug lorsque l'extra d'intent `run_latency_bench=true` est fourni via ADB.
     */
    private fun maybeRunDebugLatencyBenchmark(intent: Intent?) {
        val isDebug = (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0
        if (!isDebug || intent?.getBooleanExtra("run_latency_bench", false) != true) return

        Thread {
            try {
                // Warmup du Keystore et du fichier SQLite (5 passages hors mesure)
                val samples = listOf(
                    "+18198097469",
                    "tel:+15142345678;phone-context=+1",
                    "4386219842@ims.mnc490.mcc302.3gppnetwork.org",
                    "+14187394812",
                    "911"
                )
                repeat(5) { i ->
                    ShieldNetDatabaseHelper.evaluateNumberBlockStatus(applicationContext, samples[i % samples.size])
                }

                val iterations = 250
                val timingsUs = DoubleArray(iterations)
                for (i in 0 until iterations) {
                    val num = samples[i % samples.size]
                    val t0 = android.os.SystemClock.elapsedRealtimeNanos()
                    ShieldNetDatabaseHelper.evaluateNumberBlockStatus(applicationContext, num)
                    val t1 = android.os.SystemClock.elapsedRealtimeNanos()
                    timingsUs[i] = (t1 - t0) / 1_000.0
                }
                timingsUs.sort()
                val p50 = timingsUs[(iterations * 0.50).toInt().coerceAtMost(iterations - 1)]
                val p90 = timingsUs[(iterations * 0.90).toInt().coerceAtMost(iterations - 1)]
                val p95 = timingsUs[(iterations * 0.95).toInt().coerceAtMost(iterations - 1)]
                val p99 = timingsUs[(iterations * 0.99).toInt().coerceAtMost(iterations - 1)]
                val maxVal = timingsUs[iterations - 1]
                val avg = timingsUs.average()

                android.util.Log.i(
                    "ShieldNetBench",
                    "S24_HARDWARE_BENCH N=$iterations | avg=%.3f ms | p50=%.3f ms | p90=%.3f ms | p95=%.3f ms | p99=%.3f ms | max=%.3f ms"
                        .format(avg / 1000.0, p50 / 1000.0, p90 / 1000.0, p95 / 1000.0, p99 / 1000.0, maxVal / 1000.0)
                )
            } catch (e: Exception) {
                android.util.Log.e("ShieldNetBench", "Erreur benchmark matériel: ${e.message}", e)
            }
        }.start()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CALL_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "requestCallScreeningRole" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        val roleManager = getSystemService(Context.ROLE_SERVICE) as? RoleManager
                        if (roleManager != null && roleManager.isRoleAvailable(RoleManager.ROLE_CALL_SCREENING)) {
                            val isHeld = roleManager.isRoleHeld(RoleManager.ROLE_CALL_SCREENING)
                            if (isHeld) {
                                result.success(true)
                            } else {
                                pendingRoleResult = result
                                val intent = roleManager.createRequestRoleIntent(RoleManager.ROLE_CALL_SCREENING)
                                startActivityForResult(intent, REQUEST_ROLE_CODE)
                            }
                        } else {
                            result.success(true)
                        }
                    } else {
                        result.success(true)
                    }
                }
                "isCallScreeningActive" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        val roleManager = getSystemService(Context.ROLE_SERVICE) as? RoleManager
                        if (roleManager != null && roleManager.isRoleAvailable(RoleManager.ROLE_CALL_SCREENING)) {
                            result.success(roleManager.isRoleHeld(RoleManager.ROLE_CALL_SCREENING))
                        } else {
                            result.success(true)
                        }
                    } else {
                        result.success(true)
                    }
                }
                "testDatabaseBridge" -> {
                    val diag = ShieldNetDatabaseHelper.getBridgeDiagnostic(applicationContext)
                    result.success(diag)
                }
                "checkNumber" -> {
                    val number = call.argument<String>("number")
                    if (number != null) {
                        val isBlocked = ShieldNetDatabaseHelper.evaluateNumberBlockStatus(applicationContext, number)
                        result.success(isBlocked)
                    } else {
                        result.error("INVALID_ARGUMENT", "number parameter is required", null)
                    }
                }
                "setContactsOnlyMode" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    val prefs = getSharedPreferences("shieldnet_prefs", Context.MODE_PRIVATE)
                    prefs.edit().putBoolean("contacts_only_mode", enabled).apply()
                    result.success(true)
                }
                "isContactsOnlyMode" -> {
                    val prefs = getSharedPreferences("shieldnet_prefs", Context.MODE_PRIVATE)
                    result.success(prefs.getBoolean("contacts_only_mode", false))
                }
                "syncBlockedNumbersToExtension" -> {
                    try {
                        val numbersList = call.argument<List<Any>>("numbers") ?: emptyList()
                        val numberStrings = numbersList.map { it.toString().trim() }.filter { it.isNotEmpty() }
                        val expanded = HashSet<String>()
                        for (item in numberStrings) {
                            if (item.length >= 32) {
                                expanded.add(item)
                            } else {
                                val pHash = ShieldNetDatabaseHelper.hashPhoneNumber(applicationContext, item)
                                for (v in ShieldNetDatabaseHelper.buildNumberVariants(item)) {
                                    val vSha = ShieldNetDatabaseHelper.sha256Hex(v)
                                    if (vSha.isNotEmpty() && pHash.isNotEmpty()) {
                                        expanded.add("$pHash:$vSha")
                                    }
                                }
                            }
                        }
                        persistBlockedSetAtomically(expanded, mergeWithExisting = true)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SYNC_ERROR", e.message, null)
                    }
                }
                "syncSingleBlockedNumber" -> {
                    try {
                        val phoneHash = call.argument<String>("phoneHash")?.trim()
                        val rawNumber = call.argument<String>("rawNumber")?.trim()
                        val additions = HashSet<String>()
                        if (!phoneHash.isNullOrEmpty()) {
                            additions.add(phoneHash)
                            if (!rawNumber.isNullOrEmpty()) {
                                for (v in ShieldNetDatabaseHelper.buildNumberVariants(rawNumber)) {
                                    val vSha = ShieldNetDatabaseHelper.sha256Hex(v)
                                    if (vSha.isNotEmpty()) {
                                        additions.add("$phoneHash:$vSha")
                                    }
                                }
                            }
                        }
                        persistBlockedSetAtomically(additions, mergeWithExisting = true)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SYNC_ERROR", e.message, null)
                    }
                }
                "removeSingleBlockedNumber" -> {
                    try {
                        val phoneHash = call.argument<String>("phoneHash")?.trim()
                        val rawNumber = call.argument<String>("rawNumber")?.trim()
                        removeBlockedEntryByHashOrRaw(phoneHash, rawNumber)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SYNC_ERROR", e.message, null)
                    }
                }
                "reloadCallDirectoryExtension" -> {
                    result.success(true)
                }
                "updateAppWidget" -> {
                    try {
                        val appWidgetManager = AppWidgetManager.getInstance(applicationContext)
                        val widgetComponent = ComponentName(applicationContext, ShieldNetAppWidgetProvider::class.java)
                        val widgetIds = appWidgetManager.getAppWidgetIds(widgetComponent)
                        if (widgetIds != null && widgetIds.isNotEmpty()) {
                            val updateIntent = Intent(applicationContext, ShieldNetAppWidgetProvider::class.java).apply {
                                action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
                                putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, widgetIds)
                            }
                            applicationContext.sendBroadcast(updateIntent)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURITY_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "setCryptoSalt" -> {
                    val salt = call.argument<String>("salt")
                    if (salt != null) {
                        ShieldNetDatabaseHelper.setCachedSalt(salt)
                        Thread {
                            try {
                                writeSaltToEncryptedPrefs(salt)
                                runOnUiThread { result.success(true) }
                            } catch (e: Exception) {
                                // Auto-réparation si le Keystore a invalidé l'ancien fichier XML après mise à jour
                                try {
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                                        applicationContext.deleteSharedPreferences("shieldnet_secure_prefs")
                                    }
                                    writeSaltToEncryptedPrefs(salt)
                                    runOnUiThread { result.success(true) }
                                } catch (retryEx: Exception) {
                                    runOnUiThread { result.error("KEYSTORE_ERROR", retryEx.message, null) }
                                }
                            }
                        }.start()
                    } else {
                        result.error("INVALID_ARGUMENT", "Salt cannot be null", null)
                    }
                }
                "getStrongBiometricCapabilities" -> {
                    try {
                        val biometricManager = BiometricManager.from(applicationContext)
                        val strongStatus = biometricManager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)
                        val weakStatus = biometricManager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_WEAK)
                        val hasFingerprintFeature = packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)
                        val isStrongAvailable = (strongStatus == BiometricManager.BIOMETRIC_SUCCESS)

                        result.success(
                            mapOf(
                                "isStrongAvailable" to isStrongAvailable,
                                "hasStrongFingerprint" to (isStrongAvailable && hasFingerprintFeature),
                                "hasWeakBiometricOnly" to (!isStrongAvailable && weakStatus == BiometricManager.BIOMETRIC_SUCCESS)
                            )
                        )
                    } catch (e: Exception) {
                        result.success(
                            mapOf(
                                "isStrongAvailable" to false,
                                "hasStrongFingerprint" to false,
                                "hasWeakBiometricOnly" to false
                            )
                        )
                    }
                }
                "authenticateStrongBiometric" -> {
                    val title = call.argument<String>("title") ?: "Sécurité Biométrique ShieldNet"
                    val subtitle = call.argument<String>("subtitle") ?: "Confirmez votre empreinte pour déverrouiller ShieldNet"
                    val description = call.argument<String>("description") ?: "Posez votre doigt sur le capteur d'empreinte certifié"
                    val cancelText = call.argument<String>("cancelText") ?: "Mot de passe"

                    val biometricManager = BiometricManager.from(applicationContext)
                    val canAuthStrong = biometricManager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)
                    if (canAuthStrong != BiometricManager.BIOMETRIC_SUCCESS) {
                        result.success("not_available")
                        return@setMethodCallHandler
                    }

                    var isCompleted = false
                    val executor = ContextCompat.getMainExecutor(this)
                    val biometricPrompt = BiometricPrompt(
                        this,
                        executor,
                        object : BiometricPrompt.AuthenticationCallback() {
                            override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult) {
                                super.onAuthenticationSucceeded(authResult)
                                if (!isCompleted) {
                                    isCompleted = true
                                    result.success("authenticated")
                                }
                            }

                            override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                                super.onAuthenticationError(errorCode, errString)
                                if (!isCompleted) {
                                    isCompleted = true
                                    val status = when (errorCode) {
                                        BiometricPrompt.ERROR_USER_CANCELED,
                                        BiometricPrompt.ERROR_NEGATIVE_BUTTON,
                                        BiometricPrompt.ERROR_CANCELED -> "user_canceled"
                                        BiometricPrompt.ERROR_LOCKOUT -> "locked_out"
                                        BiometricPrompt.ERROR_LOCKOUT_PERMANENT -> "permanently_locked_out"
                                        BiometricPrompt.ERROR_HW_NOT_PRESENT,
                                        BiometricPrompt.ERROR_HW_UNAVAILABLE,
                                        BiometricPrompt.ERROR_NO_BIOMETRICS -> "not_available"
                                        else -> "failed"
                                    }
                                    result.success(status)
                                }
                            }

                            override fun onAuthenticationFailed() {
                                super.onAuthenticationFailed()
                                // L'utilisateur a posé un doigt non reconnu : BiometricPrompt reste ouvert
                                // et affiche l'indication native jusqu'à réussite, annulation ou lockout (5 essais).
                            }
                        }
                    )

                    try {
                        val promptInfo = BiometricPrompt.PromptInfo.Builder()
                            .setTitle(title)
                            .setSubtitle(subtitle)
                            .setDescription(description)
                            .setNegativeButtonText(cancelText)
                            .setConfirmationRequired(true)
                            // Exige strictement un capteur matériel Class 3 (BIOMETRIC_STRONG, ex: capteur ultrasonique S24).
                            // Bannit la caméra faciale 2D Class 2 (BIOMETRIC_WEAK, oemStrength 255) et interdit tout
                            // contournement par DEVICE_CREDENTIAL.
                            .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
                            .build()

                        biometricPrompt.authenticate(promptInfo)
                    } catch (e: Exception) {
                        if (!isCompleted) {
                            isCompleted = true
                            result.success("failed")
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun writeSaltToEncryptedPrefs(salt: String) {
        val masterKey = MasterKey.Builder(applicationContext)
            .setKeyScheme(MasterKey.KeyScheme.AES256_GCM)
            .build()

        val sharedPreferences = EncryptedSharedPreferences.create(
            applicationContext,
            "shieldnet_secure_prefs",
            masterKey,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM
        )

        sharedPreferences.edit().putString("crypto_salt", salt).commit()
    }

    /**
     * Contourne le bug connu de SharedPreferences.putStringSet sous Android en supprimant
     * d'abord la clé puis en écrivant une nouvelle instance HashSet via commit() synchrone,
     * à la fois dans le contexte standard et Direct-Boot (DeviceProtectedStorageContext).
     */
    private fun persistBlockedSetAtomically(items: Set<String>, mergeWithExisting: Boolean) {
        if (items.isEmpty() && mergeWithExisting) return
        val prefs = getSharedPreferences("shieldnet_prefs", Context.MODE_PRIVATE)
        val updated = HashSet<String>()
        if (mergeWithExisting) {
            prefs.getStringSet("synced_blocked_numbers", null)?.forEach { existingItem ->
                // Purger les anciens numéros en clair résiduels (< 32 caractères) pour conformité Loi 25 et cohérence déblocage
                if (existingItem.length >= 32) {
                    updated.add(existingItem)
                }
            }
        }
        updated.addAll(items)
        prefs.edit().remove("synced_blocked_numbers").commit()
        prefs.edit().putStringSet("synced_blocked_numbers", updated).commit()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            try {
                val dpContext = applicationContext.createDeviceProtectedStorageContext()
                val dpPrefs = dpContext.getSharedPreferences("shieldnet_prefs", Context.MODE_PRIVATE)
                dpPrefs.edit().remove("synced_blocked_numbers").commit()
                dpPrefs.edit().putStringSet("synced_blocked_numbers", HashSet(updated)).commit()
            } catch (_: Exception) {}
        }
    }

    private fun removeBlockedEntryByHashOrRaw(phoneHash: String?, rawNumber: String?) {
        val prefs = getSharedPreferences("shieldnet_prefs", Context.MODE_PRIVATE)
        val existing = prefs.getStringSet("synced_blocked_numbers", null) ?: return
        val rawVariants = if (!rawNumber.isNullOrEmpty()) {
            ShieldNetDatabaseHelper.buildNumberVariants(rawNumber)
        } else {
            emptySet()
        }
        val rawDigests = rawVariants.mapNotNull { v -> ShieldNetDatabaseHelper.sha256Hex(v).takeIf { it.isNotEmpty() } }.toSet()

        val updated = existing.filterTo(HashSet()) { entry ->
            if (entry.length < 32) return@filterTo false // Purge anciens numéros bruts non hachés
            if (!phoneHash.isNullOrEmpty() && (entry == phoneHash || entry.startsWith("$phoneHash:"))) {
                return@filterTo false
            }
            if (rawVariants.contains(entry)) return@filterTo false
            val sep = entry.indexOf(':')
            if (sep > 0 && sep + 1 < entry.length && rawDigests.contains(entry.substring(sep + 1))) {
                return@filterTo false
            }
            true
        }

        prefs.edit().remove("synced_blocked_numbers").commit()
        prefs.edit().putStringSet("synced_blocked_numbers", updated).commit()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            try {
                val dpContext = applicationContext.createDeviceProtectedStorageContext()
                val dpPrefs = dpContext.getSharedPreferences("shieldnet_prefs", Context.MODE_PRIVATE)
                dpPrefs.edit().remove("synced_blocked_numbers").commit()
                dpPrefs.edit().putStringSet("synced_blocked_numbers", HashSet(updated)).commit()
            } catch (_: Exception) {}
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_ROLE_CODE) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val roleManager = getSystemService(Context.ROLE_SERVICE) as? RoleManager
                val isHeld = roleManager?.isRoleHeld(RoleManager.ROLE_CALL_SCREENING) ?: false
                pendingRoleResult?.success(isHeld)
            } else {
                pendingRoleResult?.success(resultCode == RESULT_OK)
            }
            pendingRoleResult = null
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        try {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        } catch (e: IllegalStateException) {
            android.util.Log.w("MainActivity", "Caught duplicate reply from plugin: ${e.message}")
        } catch (e: Exception) {
            android.util.Log.e("MainActivity", "Error in onRequestPermissionsResult: ${e.message}")
        }
    }
}

