package com.shieldnet.shieldnet

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.util.Log
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import java.io.File
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

object ShieldNetDatabaseHelper {

    private const val TAG = "ShieldNetDBHelper"
    const val DEFAULT_SALT = "dev-local-hash-salt-test-do-not-use-in-prod"

    @Volatile
    private var cachedSalt: String? = null

    @Volatile
    private var cachedDbFile: File? = null

    /**
     * Permet d'alimenter immédiatement le cache mémoire du sel.
     */
    fun setCachedSalt(salt: String) {
        cachedSalt = salt
    }

    /**
     * Recherche le fichier de base de données SQLite créé par Flutter/Sqflite
     * à travers tous les emplacements possibles sur Android.
     * Utilise le cache en mémoire RAM après la première détection.
     */
    fun findDatabaseFile(context: Context): File? {
        val existing = cachedDbFile
        if (existing != null && existing.exists() && existing.canRead()) {
            return existing
        }

        val candidatePaths = listOf(
            File(context.getDir("flutter", Context.MODE_PRIVATE), "shieldnet_cache.db"),
            File(context.filesDir, "shieldnet_cache.db"),
            context.getDatabasePath("shieldnet_cache.db"),
            File(context.applicationInfo.dataDir, "databases/shieldnet_cache.db"),
            File(context.applicationInfo.dataDir, "app_flutter/shieldnet_cache.db")
        )

        for (candidate in candidatePaths) {
            if (candidate.exists() && candidate.canRead()) {
                Log.d(TAG, "Base SQLite détectée avec succès: ${candidate.absolutePath}")
                cachedDbFile = candidate
                return candidate
            }
        }

        Log.w(TAG, "Aucun fichier shieldnet_cache.db trouvé parmi les chemins candidats.")
        return null
    }

    /**
     * Récupère le sel cryptographique depuis la RAM (<0.001ms) ou EncryptedSharedPreferences.
     * Ne met jamais en cache un sel de repli afin de permettre la lecture du Keystore dès déverrouillage.
     */
    fun getCryptoSalt(context: Context): String {
        cachedSalt?.takeIf { it.isNotEmpty() }?.let { return it }

        try {
            val masterKey = MasterKey.Builder(context)
                .setKeyScheme(MasterKey.KeyScheme.AES256_GCM)
                .build()

            val prefs = EncryptedSharedPreferences.create(
                context,
                "shieldnet_secure_prefs",
                masterKey,
                EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
                EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM
            )

            val salt = prefs.getString("crypto_salt", null)
            if (!salt.isNullOrEmpty()) {
                cachedSalt = salt
                return salt
            }
        } catch (e: Exception) {
            Log.w(TAG, "Lecture Keystore impossible: ${e.message}")
        }
        val isDebuggable = (context.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0
        return if (isDebuggable) {
            DEFAULT_SALT
        } else {
            // Fail-Secure (CWE-798) : aucun sel de repli statique en release.
            // Si le Keystore n'est pas encore initialisé, hashPhoneNumber() renvoie "" sans crash.
            ""
        }
    }

    /**
     * Extrait uniquement la portion téléphonique d'un identifiant Telecom / VoLTE / IMS.
     * Élimine les suffixes opérateurs (ex: ";phone-context=+1" ou "@ims.mnc490.mcc302...")
     * qui corrompraient l'extraction des chiffres sur Android 15-17 / Samsung One UI.
     */
    fun extractCleanPhone(rawInput: String): String {
        var cleaned = rawInput.trim()
        if (cleaned.startsWith("tel:", ignoreCase = true)) {
            cleaned = cleaned.substring(4).trim()
        } else if (cleaned.startsWith("sip:", ignoreCase = true)) {
            cleaned = cleaned.substring(4).trim()
        }
        cleaned = cleaned.substringBefore(';').substringBefore('@').trim()
        return cleaned
    }

    /**
     * Normalisation identique au format E.164 de CryptoUtils.dart
     */
    fun normalizePhoneNumber(rawNumber: String): String {
        val cleaned = extractCleanPhone(rawNumber)
        val hasPlus = cleaned.startsWith("+")
        val digitsOnly = cleaned.replace(Regex("\\D"), "")
        if (digitsOnly.isEmpty()) return ""

        return when {
            hasPlus -> "+$digitsOnly"
            digitsOnly.length == 10 -> "+1$digitsOnly"
            digitsOnly.length == 11 && digitsOnly.startsWith("1") -> "+$digitsOnly"
            else -> "+$digitsOnly"
        }
    }

    /**
     * Génère toutes les variantes canoniques d'un numéro pour comparaison rapide en mémoire partagée.
     */
    fun buildNumberVariants(rawNumber: String): Set<String> {
        val cleaned = extractCleanPhone(rawNumber)
        val digits = cleaned.replace(Regex("\\D"), "")
        if (digits.isEmpty()) return emptySet()

        val variants = mutableSetOf(digits, "+$digits")
        if (digits.length == 10) {
            variants.add("1$digits")
            variants.add("+1$digits")
        } else if (digits.length == 11 && digits.startsWith("1")) {
            val ten = digits.substring(1)
            variants.add(ten)
            variants.add("+$ten")
        }
        return variants
    }

    /**
     * Ouvre la base SQLite en mode compatible WAL (OPEN_READWRITE permet à SQLite Android
     * de lire les transactions récentes présentes dans le fichier -wal/-shm).
     */
    private fun openSqliteWalSafe(dbFile: File): SQLiteDatabase {
        return try {
            SQLiteDatabase.openDatabase(
                dbFile.absolutePath,
                null,
                SQLiteDatabase.OPEN_READWRITE or SQLiteDatabase.NO_LOCALIZED_COLLATORS
            )
        } catch (_: Exception) {
            SQLiteDatabase.openDatabase(
                dbFile.absolutePath,
                null,
                SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS
            )
        }
    }

    /**
     * Calcul du HMAC-SHA256 strictement identique à CryptoUtils.hashPhoneNumber() en Dart
     */
    fun hashPhoneNumber(context: Context, rawNumber: String): String {
        val normalized = normalizePhoneNumber(rawNumber)
        val salt = getCryptoSalt(context)
        if (salt.isBlank()) {
            Log.w(TAG, "Sel cryptographique non initialisé ou vide. Hachage impossible (fail-safe).")
            return ""
        }

        return try {
            val mac = Mac.getInstance("HmacSHA256")
            val secretKey = SecretKeySpec(salt.toByteArray(Charsets.UTF_8), "HmacSHA256")
            mac.init(secretKey)
            val bytes = mac.doFinal(normalized.toByteArray(Charsets.UTF_8))
            bytes.joinToString("") { "%02x".format(it) }
        } catch (e: Exception) {
            Log.e(TAG, "Erreur lors du calcul HMAC-SHA256: ${e.message}")
            ""
        }
    }

    /**
     * Vérifie directement dans la mémoire partagée et la base SQLite locale si le hash est présent et actif
     */
    fun isNumberBlacklisted(context: Context, phoneHash: String): Boolean {
        if (phoneHash.isBlank()) return false

        // 1. Vérification ultra-rapide en mémoire RAM / SharedPreferences (standard + Direct Boot)
        try {
            val prefs = context.getSharedPreferences("shieldnet_prefs", Context.MODE_PRIVATE)
            val synced = prefs.getStringSet("synced_blocked_numbers", null)
            if (synced != null && synced.contains(phoneHash)) {
                Log.d(TAG, "Correspondance trouvée dans le cache de filtrage synchronisé")
                return true
            }
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.N) {
                val dpContext = context.createDeviceProtectedStorageContext()
                val dpPrefs = dpContext.getSharedPreferences("shieldnet_prefs", Context.MODE_PRIVATE)
                val dpSynced = dpPrefs.getStringSet("synced_blocked_numbers", null)
                if (dpSynced != null && dpSynced.contains(phoneHash)) {
                    Log.d(TAG, "Correspondance trouvée dans le cache Direct-Boot synchronisé")
                    return true
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "Erreur lecture synced_blocked_numbers: ${e.message}")
        }

        // 2. Vérification dans la base SQLite persistante (WAL-safe)
        val dbFile = findDatabaseFile(context) ?: return false
        var db: SQLiteDatabase? = null

        return try {
            db = openSqliteWalSafe(dbFile)

            val cursor = db.query(
                "blacklist",
                arrayOf("phone_hash"),
                "phone_hash = ?",
                arrayOf(phoneHash),
                null, null, null
            )

            val count = cursor.count
            cursor.close()
            Log.d(TAG, "Vérification base locale terminée -> Bloqué: ${count > 0}")
            count > 0
        } catch (e: Exception) {
            Log.e(TAG, "Erreur lors de la lecture SQLite native: ${e.message}")
            false
        } finally {
            try { db?.close() } catch (_: Exception) {}
        }
    }

    /**
     * Calcule le SHA-256 hexadécimal d'une chaîne (utilisé pour indexer les variantes sans stocker de numéro en clair).
     */
    fun sha256Hex(input: String): String {
        return try {
            val digest = java.security.MessageDigest.getInstance("SHA-256")
            val bytes = digest.digest(input.toByteArray(Charsets.UTF_8))
            bytes.joinToString("") { "%02x".format(it) }
        } catch (_: Exception) {
            ""
        }
    }

    /**
     * Vérifie si un numéro brut ou ses variantes numériques (E.164, 10 chiffres, 11 chiffres)
     * figurent dans la liste synchronisée nativement par Flutter (empreintes liées "$phoneHash:$sha256").
     */
    fun isRawNumberBlocked(context: Context, rawNumber: String): Boolean {
        try {
            val variants = buildNumberVariants(rawNumber)
            if (variants.isEmpty()) return false
            val variantDigests = variants.mapNotNull { v -> sha256Hex(v).takeIf { it.isNotEmpty() } }.toSet()

            fun matchesSet(set: Set<String>?): Boolean {
                if (set.isNullOrEmpty()) return false
                for (entry in set) {
                    if (variants.contains(entry)) return true
                    val sepIdx = entry.indexOf(':')
                    if (sepIdx > 0 && sepIdx + 1 < entry.length) {
                        val suffix = entry.substring(sepIdx + 1)
                        if (variantDigests.contains(suffix)) return true
                    }
                }
                return false
            }

            val prefs = context.getSharedPreferences("shieldnet_prefs", Context.MODE_PRIVATE)
            if (matchesSet(prefs.getStringSet("synced_blocked_numbers", null))) {
                return true
            }

            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.N) {
                val dpContext = context.createDeviceProtectedStorageContext()
                val dpPrefs = dpContext.getSharedPreferences("shieldnet_prefs", Context.MODE_PRIVATE)
                if (matchesSet(dpPrefs.getStringSet("synced_blocked_numbers", null))) {
                    return true
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "Erreur isRawNumberBlocked: ${e.message}")
        }
        return false
    }

    private val STANDARD_EMERGENCY_NUMBERS = setOf("911", "112", "811", "988", "211", "311", "511")

    /**
     * Vérifie si un numéro est explicitement marqué comme bloqué manuellement par l'utilisateur (is_user_reported = 1).
     */
    fun isUserExplicitlyBlocked(context: Context, phoneHash: String): Boolean {
        if (phoneHash.isBlank()) return false
        val dbFile = findDatabaseFile(context) ?: return false
        var db: SQLiteDatabase? = null
        return try {
            db = openSqliteWalSafe(dbFile)
            val cursor = db.query(
                "blacklist",
                arrayOf("phone_hash"),
                "phone_hash = ? AND is_user_reported = 1",
                arrayOf(phoneHash),
                null, null, null
            )
            val found = cursor.count > 0
            cursor.close()
            found
        } catch (_: Exception) {
            false
        } finally {
            try { db?.close() } catch (_: Exception) {}
        }
    }

    /**
     * Vérifie si un numéro est un service d'urgence critique ou un contact en liste blanche prioritaire
     */
    fun isEmergencyNumber(context: Context, rawNumber: String, phoneHash: String): Boolean {
        val cleaned = extractCleanPhone(rawNumber)
        var cleanDigits = cleaned.replace(Regex("\\D"), "")
        if (cleanDigits.length == 4 && cleanDigits.startsWith("1")) {
            cleanDigits = cleanDigits.substring(1)
        }
        if (STANDARD_EMERGENCY_NUMBERS.contains(cleanDigits) || STANDARD_EMERGENCY_NUMBERS.contains(cleaned)) {
            Log.i(TAG, "Numéro identifié comme service d'urgence officiel nord-américain: $cleaned")
            return true
        }

        if (phoneHash.isBlank()) return false
        val dbFile = findDatabaseFile(context) ?: return false
        var db: SQLiteDatabase? = null

        return try {
            db = openSqliteWalSafe(dbFile)

            val cursor = db.query(
                "emergency_whitelist",
                arrayOf("phone_hash"),
                "phone_hash = ?",
                arrayOf(phoneHash),
                null, null, null
            )

            val isWhitelisted = cursor.count > 0
            cursor.close()
            if (isWhitelisted) {
                Log.i(TAG, "Numéro trouvé dans la liste blanche d'urgence (bénéficie de l'immunité): $phoneHash")
            }
            isWhitelisted
        } catch (e: Exception) {
            Log.e(TAG, "Erreur vérification liste blanche SQLite: ${e.message}")
            false
        } finally {
            try { db?.close() } catch (_: Exception) {}
        }
    }

    // Buffer circulaire thread-safe en mémoire pour détecter les rafales de robocalls rotatifs (NPA-NXX)
    private val recentUnknownPrefixes = java.util.concurrent.CopyOnWriteArrayList<Triple<String, String, Long>>()
    private const val PREFIX_BURST_WINDOW_MS = 10 * 60 * 1000L // 10 minutes

    /**
     * Calcule l'empreinte anonymisée SHA-256 du préfixe NPA-NXX (6 premiers chiffres nord-américains).
     * Aucune donnée nominative n'est conservée en clair.
     */
    fun extractNanpPrefixHash(rawNumber: String): String {
        val cleaned = extractCleanPhone(rawNumber)
        val digits = cleaned.replace(Regex("\\D"), "")
        val ten = when {
            digits.length == 10 -> digits
            digits.length == 11 && digits.startsWith("1") -> digits.substring(1)
            else -> return ""
        }
        return sha256Hex("npanxx:${ten.substring(0, 6)}")
    }

    /**
     * Enregistre un appel inconnu de manière anonymisée et détecte une rafale de robocall rotatif
     * (>= 2 numéros différents partageant le même préfixe NPA-NXX dans une fenêtre de 10 minutes).
     */
    fun recordAndDetectPrefixBurst(rawNumber: String, phoneHash: String): Boolean {
        val prefixHash = extractNanpPrefixHash(rawNumber)
        if (prefixHash.isEmpty() || phoneHash.isEmpty()) return false

        val now = System.currentTimeMillis()
        recentUnknownPrefixes.removeAll { now - it.third > PREFIX_BURST_WINDOW_MS }

        val distinctRecentSamePrefix = recentUnknownPrefixes
            .filter { it.first == prefixHash && it.second != phoneHash }
            .map { it.second }
            .toSet()

        recentUnknownPrefixes.add(Triple(prefixHash, phoneHash, now))
        while (recentUnknownPrefixes.size > 20) {
            recentUnknownPrefixes.removeAt(0)
        }

        return distinctRecentSamePrefix.isNotEmpty()
    }

    /**
     * Enregistre de manière anonymisée (zéro PII / Loi 25) la dernière décision de filtrage natif
     * afin de fournir une transparence complète dans l'écran de diagnostic.
     */
    fun recordScreeningDecision(context: Context, blocked: Boolean, reason: String) {
        try {
            val prefs = context.getSharedPreferences("shieldnet_prefs", Context.MODE_PRIVATE)
            val editor = prefs.edit()
                .putString("last_screening_decision", if (blocked) "BLOCKED" else "ALLOWED")
                .putString("last_screening_reason", reason)
                .putLong("last_screening_ts", System.currentTimeMillis())
            if (blocked) {
                val currentCount = prefs.getInt("total_native_blocked_count", 0)
                editor.putInt("total_native_blocked_count", currentCount + 1)
            }
            editor.apply()
        } catch (_: Exception) {}
    }

    /**
     * Évalue un numéro avec exactement la même hiérarchie de priorité que ShieldNetCallScreeningService
     * (utilisé par le pont de diagnostic checkNumber).
     */
    fun evaluateNumberBlockStatus(context: Context, rawNumber: String): Boolean {
        val cleaned = extractCleanPhone(rawNumber)
        if (cleaned.isBlank()) return false
        val cleanDigits = cleaned.replace(Regex("\\D"), "")
        val shortCode = if (cleanDigits.length == 4 && cleanDigits.startsWith("1")) cleanDigits.substring(1) else cleanDigits
        if (STANDARD_EMERGENCY_NUMBERS.contains(shortCode)) return false

        val phoneHash = hashPhoneNumber(context, cleaned)
        if (isRawNumberBlocked(context, cleaned) || isUserExplicitlyBlocked(context, phoneHash)) {
            return true
        }
        if (isEmergencyNumber(context, cleaned, phoneHash)) {
            return false
        }
        return phoneHash.isNotEmpty() && isNumberBlacklisted(context, phoneHash)
    }

    /**
     * Diagnostic complet du pont SQLite pour l'écran de réglages Flutter
     */
    fun getBridgeDiagnostic(context: Context): Map<String, Any> {
        val prefs = context.getSharedPreferences("shieldnet_prefs", Context.MODE_PRIVATE)
        val lastDecision = prefs.getString("last_screening_decision", "NONE") ?: "NONE"
        val lastReason = prefs.getString("last_screening_reason", "NONE") ?: "NONE"
        val nativeBlockedCount = prefs.getInt("total_native_blocked_count", 0)

        val dbFile = findDatabaseFile(context)
        if (dbFile == null) {
            return mapOf(
                "connected" to false,
                "path" to "Introuvable",
                "count" to 0,
                "lastDecision" to lastDecision,
                "lastReason" to lastReason,
                "nativeBlockedCount" to nativeBlockedCount,
                "message" to "Le fichier shieldnet_cache.db n'a pas encore été initialisé par Flutter."
            )
        }

        var count = 0
        var readable = false
        var db: SQLiteDatabase? = null

        try {
            db = openSqliteWalSafe(dbFile)
            val cursor = db.rawQuery("SELECT COUNT(*) FROM blacklist", null)
            if (cursor.moveToFirst()) {
                count = cursor.getInt(0)
            }
            cursor.close()
            readable = true
        } catch (e: Exception) {
            Log.e(TAG, "Diagnostic DB Erreur: ${e.message}")
        } finally {
            try { db?.close() } catch (_: Exception) {}
        }

        return mapOf(
            "connected" to readable,
            "path" to dbFile.absolutePath,
            "count" to count,
            "lastDecision" to lastDecision,
            "lastReason" to lastReason,
            "nativeBlockedCount" to nativeBlockedCount,
            "message" to if (readable) "Pont SQLite <-> Kotlin opérationnel ($count numéros)." else "Fichier trouvé mais illisible."
        )
    }
}
