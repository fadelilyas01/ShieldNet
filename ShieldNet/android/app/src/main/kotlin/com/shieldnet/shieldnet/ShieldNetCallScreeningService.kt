package com.shieldnet.shieldnet

import android.content.Context
import android.content.pm.ApplicationInfo
import android.os.Build
import android.os.SystemClock
import android.telecom.Call
import android.telecom.CallScreeningService
import android.util.Log
import androidx.annotation.RequiresApi
import java.util.Calendar
import kotlin.math.log2

@RequiresApi(Build.VERSION_CODES.Q)
class ShieldNetCallScreeningService : CallScreeningService() {

    companion object {
        private const val TAG = "ShieldNetScreening"

        // Clusters régionaux d'indicatifs téléphoniques superposés (Overlays canadiens et nord-américains)
        private val REGIONAL_OVERLAY_CLUSTERS = listOf(
            setOf("514", "438", "263"), // Montréal
            setOf("418", "581", "367"), // Québec
            setOf("450", "579", "354"), // Laval / Montérégie
            setOf("819", "873", "468"), // Gatineau / Sherbrooke / Estrie / Mauricie
            setOf("416", "647", "437"), // Toronto Central
            setOf("905", "289", "365"), // GTA Couronne
            setOf("613", "343", "753"), // Ottawa / Région de l'Est
            setOf("604", "778", "236", "672"), // Vancouver
            setOf("403", "587", "825"), // Calgary
            setOf("780", "587", "825")  // Edmonton
        )

        // Codes pays et préfixes hautement frauduleux (Arnaques Wangiri à rappel surtaxé)
        private val WANGIRI_HIGH_RISK_PREFIXES = setOf(
            "247", // Île de l'Ascension
            "290", // Sainte-Hélène
            "881", "882", "883", // Réseaux satellites et internationaux
            "870", // Inmarsat maritime
            "676", // Tonga
            "685", // Samoa
            "674", // Nauru
            "688", // Tuvalu
            "682", // Îles Cook
            "232", // Sierra Leone
            "252", // Somalie
            "220", // Gambie
            "235", // Tchad
            "245", // Guinée-Bissau
            "269", // Comores
            "387", // Bosnie (numéros spéciaux surtaxés)
            "371"  // Lettonie (numéros spéciaux surtaxés)
        )

        // Services d'urgence et d'assistance institutionnels prioritaires (Immunité totale)
        private val INSTITUTIONAL_SHORT_CODES = setOf("911", "112", "811", "988", "211", "311", "511")
        private val INSTITUTIONAL_LONG_CODES = setOf(
            "18002678097", // Agence du revenu du Canada (ARC)
            "18009598281", // ARC Particuliers
            "18002676299"  // Revenu Québec
        )
    }

    /**
     * Vérifie si le mode Contacts Uniquement (Mode Bouclier Strict) est activé.
     */
    private fun isContactsOnlyEnabled(): Boolean {
        return try {
            val flutterPrefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            if (flutterPrefs.getSafeBoolean("flutter.settings_contacts_only", false)) {
                return true
            }
            val nativePrefs = getSharedPreferences("shieldnet_prefs", Context.MODE_PRIVATE)
            nativePrefs.getBoolean("contacts_only_mode", false)
        } catch (e: Exception) {
            false
        }
    }

    /**
     * Vérifie si le numéro appelant figure dans le carnet de contacts de l'utilisateur.
     */
    private fun isContact(phoneNumber: String): Boolean {
        return try {
            val uri = android.net.Uri.withAppendedPath(
                android.provider.ContactsContract.PhoneLookup.CONTENT_FILTER_URI,
                android.net.Uri.encode(phoneNumber)
            )
            val projection = arrayOf(android.provider.ContactsContract.PhoneLookup._ID)
            contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
                cursor.moveToFirst()
            } ?: false
        } catch (e: Exception) {
            Log.e(TAG, "Erreur vérification contact: ${e.message}")
            false
        }
    }

    /**
     * Vérifie si le numéro est un service public ou gouvernemental certifié exempt de filtrage.
     */
    private fun isInstitutionalNumber(rawNumber: String): Boolean {
        val digits = rawNumber.replace(Regex("\\D"), "")
        val national3 = if (digits.length == 4 && digits.startsWith("1")) digits.substring(1) else digits
        if (national3.length == 3 && INSTITUTIONAL_SHORT_CODES.contains(national3)) {
            return true
        }
        val national11 = if (digits.length == 10) "1$digits" else digits
        for (inst in INSTITUTIONAL_LONG_CODES) {
            if (national11.startsWith(inst)) {
                return true
            }
        }
        return false
    }

    /**
     * Détecte les fraudes Wangiri (appels internationaux surtaxés visant un rappel coûteux).
     */
    private fun isWangiriTrap(rawNumber: String): Boolean {
        val trimmed = rawNumber.trim()
        val digits = trimmed.replace(Regex("\\D"), "")
        if (trimmed.startsWith("+") && !trimmed.startsWith("+1")) {
            for (prefix in WANGIRI_HIGH_RISK_PREFIXES) {
                if (digits.startsWith(prefix)) {
                    return true
                }
            }
        }
        return false
    }

    /**
     * Calcule l'entropie de Shannon des chiffres d'un numéro nord-américain à 10 chiffres.
     * Une entropie inférieure à 2.2 bits révèle une distribution artificielle
     * typique des générateurs automatiques VoIP / robocallers (ex: 819-111-2222).
     */
    private fun calculateDigitEntropy(rawNumber: String): Double {
        val digits = rawNumber.replace(Regex("\\D"), "")
        val tenDigits = when {
            digits.length == 10 -> digits
            digits.length == 11 && digits.startsWith("1") -> digits.substring(1)
            else -> return 3.0 // Hors format NANP standard, ne pas biaiser
        }

        val counts = IntArray(10)
        for (c in tenDigits) {
            val d = c - '0'
            if (d in 0..9) counts[d]++
        }

        var entropy = 0.0
        val total = tenDigits.length.toDouble()
        for (cnt in counts) {
            if (cnt > 0) {
                val p = cnt / total
                entropy -= p * (log2(p))
            }
        }
        return entropy
    }

    /**
     * Détecte les suites arithmétiques évidentes (croissantes, décroissantes ou répétition de 4 chiffres).
     * Les automates VoIP exploitent souvent ces motifs pour générer des numéros à la volée.
     */
    private fun hasArithmeticPattern(rawNumber: String): Boolean {
        val digits = rawNumber.replace(Regex("\\D"), "")
        val tenDigits = when {
            digits.length == 10 -> digits
            digits.length == 11 && digits.startsWith("1") -> digits.substring(1)
            else -> return false
        }

        if (tenDigits.length < 5) return false

        // 1. Suite arithmétique de 5 chiffres consécutifs
        for (i in 0..(tenDigits.length - 5)) {
            var isAsc = true
            var isDesc = true
            for (j in 0 until 4) {
                val d1 = tenDigits[i + j] - '0'
                val d2 = tenDigits[i + j + 1] - '0'
                if (d2 != d1 + 1) isAsc = false
                if (d2 != d1 - 1) isDesc = false
            }
            if (isAsc) {
                val slice = tenDigits.substring(i, i + 5)
                if (slice == "01234") {
                    if (i + 5 < tenDigits.length && tenDigits[i + 5] == '5') return true
                } else {
                    return true
                }
            }
            if (isDesc) return true
        }

        // 2. Bloc de 4 chiffres identiques consécutifs (ex: 8888, 0000)
        for (i in 0..(tenDigits.length - 4)) {
            val c = tenDigits[i]
            if (tenDigits[i + 1] == c && tenDigits[i + 2] == c && tenDigits[i + 3] == c) {
                return true
            }
        }

        return false
    }

    /**
     * Détecte les faux numéros impossibles selon le plan de numérotation nord-américain (NANP).
     */
    private fun isInvalidNanpFormat(rawNumber: String): Boolean {
        val digits = rawNumber.replace(Regex("\\D"), "")
        val tenDigits = when {
            digits.length == 10 -> digits
            digits.length == 11 && digits.startsWith("1") -> digits.substring(1)
            else -> null
        } ?: return false

        // 1. NPA ne commence pas par 0 ou 1
        if (tenDigits[0] == '0' || tenDigits[0] == '1') return true

        // 2. NXX ne commence pas par 0 ou 1
        if (tenDigits[3] == '0' || tenDigits[3] == '1') return true

        // 3. Fictions 555-0100 à 555-0199
        if (tenDigits.substring(3, 6) == "555") return true

        return false
    }

    /**
     * Récupère le numéro de l'utilisateur avec multi-niveaux de repli :
     * 1. Flutter SharedPreferences (saisi par l'utilisateur)
     * 2. Préférences natives
     * 3. TelephonyManager système
     */
    private fun getUserPhoneNumber(context: Context): String {
        try {
            val flutterPrefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val flutterUserNumber = flutterPrefs.getSafeString("flutter.user_phone_number", "").takeIf { it.isNotBlank() }
                ?: flutterPrefs.getSafeString("flutter.user_phone", "").takeIf { it.isNotBlank() }
            if (!flutterUserNumber.isNullOrBlank()) {
                return flutterUserNumber
            }

            val nativePrefs = context.getSharedPreferences("shieldnet_prefs", Context.MODE_PRIVATE)
            val nativeUserNumber = nativePrefs.getString("user_phone_number", null)
            if (!nativeUserNumber.isNullOrBlank()) {
                return nativeUserNumber
            }

            val telephonyManager = context.getSystemService(Context.TELEPHONY_SERVICE) as? android.telephony.TelephonyManager
            val simNumber = telephonyManager?.line1Number ?: ""
            if (simNumber.isNotBlank()) {
                return simNumber
            }
        } catch (_: Exception) {}
        return ""
    }

    /**
     * Détecte le "Neighbor Spoofing" et le "Cluster Spoofing" par grappes régionales.
     */
    private fun isNeighborSpoofing(context: Context, rawNumber: String): Boolean {
        return try {
            val userNumber = getUserPhoneNumber(context)
            if (userNumber.isBlank()) return false

            val userDigits = userNumber.replace(Regex("\\D"), "")
            val rawDigits = rawNumber.replace(Regex("\\D"), "")

            val user10 = if (userDigits.length == 11 && userDigits.startsWith("1")) userDigits.substring(1) else userDigits
            val raw10 = if (rawDigits.length == 11 && rawDigits.startsWith("1")) rawDigits.substring(1) else rawDigits

            if (user10.length == 10 && raw10.length == 10 && user10 != raw10) {
                // 1. Usurpation directe des 6 premiers chiffres (NPA + NXX)
                if (user10.substring(0, 6) == raw10.substring(0, 6)) {
                    Log.w(TAG, "Indicateur heuristique : Les 6 premiers chiffres correspondent au quartier local")
                    return true
                }

                // 2. Usurpation par grappe régionale superposée (Overlay Cluster Spoofing)
                val userNpa = user10.substring(0, 3)
                val rawNpa = raw10.substring(0, 3)
                val userNxx = user10.substring(3, 6)
                val rawNxx = raw10.substring(3, 6)

                if (userNpa != rawNpa && userNxx == rawNxx) {
                    for (cluster in REGIONAL_OVERLAY_CLUSTERS) {
                        if (cluster.contains(userNpa) && cluster.contains(rawNpa)) {
                            Log.w(TAG, "Indicateur heuristique : Indicatif superposé régional détecté")
                            return true
                        }
                    }
                }
            }
            false
        } catch (e: Exception) {
            false
        }
    }

    /**
     * Vérifie si le mode Bouclier Nuit (Night Shield) est actif à la minute courante.
     */
    private fun isNightShieldActive(): Boolean {
        return try {
            val flutterPrefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val isEnabled = flutterPrefs.getSafeBoolean("flutter.settings_night_shield_enabled", false)
            if (!isEnabled) return false

            val startH = flutterPrefs.getSafeInt("flutter.settings_night_start_h", 22)
            val startM = flutterPrefs.getSafeInt("flutter.settings_night_start_m", 0)
            val endH = flutterPrefs.getSafeInt("flutter.settings_night_end_h", 7)
            val endM = flutterPrefs.getSafeInt("flutter.settings_night_end_m", 0)

            val now = Calendar.getInstance()
            val nowMinutes = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)
            val startMinutes = startH * 60 + startM
            val endMinutes = endH * 60 + endM

            if (startMinutes < endMinutes) {
                nowMinutes in startMinutes until endMinutes
            } else {
                nowMinutes >= startMinutes || nowMinutes < endMinutes
            }
        } catch (e: Exception) {
            false
        }
    }

    private fun isDebugBuild(): Boolean =
        (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0

    override fun onScreenCall(callDetails: Call.Details) {
        val startNanos = if (isDebugBuild()) SystemClock.elapsedRealtimeNanos() else 0L
        try {
            // Ne jamais filtrer ni bloquer un appel sortant émis par l'utilisateur
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                callDetails.callDirection == Call.Details.DIRECTION_OUTGOING
            ) {
                respondToCall(callDetails, CallResponse.Builder().build())
                return
            }

            val handle = callDetails.handle
            val rawHandle = handle?.schemeSpecificPart?.trim()
            val rawNumber = if (!rawHandle.isNullOrBlank()) {
                ShieldNetDatabaseHelper.extractCleanPhone(rawHandle)
            } else {
                rawHandle
            }
            val isHiddenOrAnonymous = rawNumber.isNullOrBlank() ||
                rawNumber.equals("anonymous", ignoreCase = true) ||
                rawNumber.equals("private", ignoreCase = true) ||
                rawNumber.equals("unknown", ignoreCase = true) ||
                rawNumber.equals("restricted", ignoreCase = true)

            // Neutralisation stricte des numéros masqués/privés si l'usager a activé le mode Bouclier Strict ou Nuit
            if (isHiddenOrAnonymous) {
                if (isContactsOnlyEnabled() || isNightShieldActive()) {
                    Log.w(TAG, "Appel masqué ou privé neutralisé par la politique active de l'usager")
                    val response = CallResponse.Builder()
                        .setDisallowCall(true)
                        .setRejectCall(true)
                        .setSilenceCall(true)
                        .setSkipCallLog(false)
                        .setSkipNotification(false)
                        .build()
                    respondToCall(callDetails, response)
                    return
                }
                Log.d(TAG, "Appel masqué autorisé sans blocage (politique stricte inactive)")
                respondToCall(callDetails, CallResponse.Builder().build())
                return
            }

            // =========================================================================
            // PALIER 1 : COUPE-CIRCUIT ULTRA-RAPIDE EN MÉMOIRE VIVE (< 0.05 ms)
            // =========================================================================

            // 1. IMMUNITÉ ABSOLUE : Urgences officielles (911, 811, 988, 211, 311) et lignes d'État (ARC, Revenu Québec)
            if (isInstitutionalNumber(rawNumber)) {
                Log.i(TAG, "Appel autorisé : Service officiel ou ligne d'urgence prioritaire")
                respondToCall(callDetails, CallResponse.Builder().build())
                return
            }

            // Calcul du hash cryptographique pour vérification locale
            val phoneHash = ShieldNetDatabaseHelper.hashPhoneNumber(applicationContext, rawNumber)

            // 2. BLOCAGE EXPLICITE DE L'UTILISATEUR (Priorité absolue sur les anciens déblocages non-critiques et contacts)
            val isRawBlocked = ShieldNetDatabaseHelper.isRawNumberBlocked(applicationContext, rawNumber)
            val isUserBlocked = ShieldNetDatabaseHelper.isUserExplicitlyBlocked(applicationContext, phoneHash)
            if (isRawBlocked || isUserBlocked) {
                Log.w(TAG, "Appel rejeté immédiatement : Numéro bloqué personnellement par l'utilisateur (rawBlocked=$isRawBlocked, userBlocked=$isUserBlocked)")
                ShieldNetDatabaseHelper.recordScreeningDecision(applicationContext, true, "USER_BLACKLIST")
                val response = CallResponse.Builder()
                    .setDisallowCall(true)
                    .setRejectCall(true)
                    .setSilenceCall(true)
                    .setSkipCallLog(false)
                    .setSkipNotification(true)
                    .build()
                respondToCall(callDetails, response)
                return
            }

            // 3. LISTE BLANCHE LOCALE : Contacts d'urgence personnalisés ou faux positifs communautaires blanchis
            if (ShieldNetDatabaseHelper.isEmergencyNumber(applicationContext, rawNumber, phoneHash)) {
                Log.i(TAG, "Appel autorisé : Numéro présent dans la liste blanche locale d'urgence")
                ShieldNetDatabaseHelper.recordScreeningDecision(applicationContext, false, "EMERGENCY_WHITELIST")
                respondToCall(callDetails, CallResponse.Builder().build())
                return
            }

            // 4. LISTE NOIRE COMMUNAUTAIRE / THREAT INTEL : Numéros frauduleux synchronisés
            val isHashBlocked = phoneHash.isNotEmpty() && ShieldNetDatabaseHelper.isNumberBlacklisted(applicationContext, phoneHash)
            if (isHashBlocked) {
                Log.w(TAG, "Appel bloqué par la liste noire Threat Intel locale")
                ShieldNetDatabaseHelper.recordScreeningDecision(applicationContext, true, "THREAT_INTEL")
                val response = CallResponse.Builder()
                    .setDisallowCall(true)
                    .setRejectCall(true)
                    .setSilenceCall(true)
                    .setSkipCallLog(false)
                    .setSkipNotification(true)
                    .build()
                respondToCall(callDetails, response)
                return
            }

            // 4. CONTACTS FAMILIERS : Si le correspondant est dans le carnet d'adresses personnel (et non bloqué)
            val inContacts = isContact(rawNumber)
            if (inContacts) {
                Log.d(TAG, "Appel autorisé : Correspondant reconnu dans le carnet d'adresses")
                respondToCall(callDetails, CallResponse.Builder().build())
                return
            }

            // 5. BOUCLIER STRICT (Mode Contacts Uniquement) :
            if (isContactsOnlyEnabled()) {
                Log.w(TAG, "Appel inconnu neutralisé par la politique stricte de l'utilisateur")
                val response = CallResponse.Builder()
                    .setDisallowCall(true)
                    .setRejectCall(true)
                    .setSkipCallLog(false)
                    .setSkipNotification(false)
                    .build()
                respondToCall(callDetails, response)
                return
            }

            // 6. BOUCLIER NUIT (Night Shield) :
            if (isNightShieldActive()) {
                Log.w(TAG, "Appel nocturne inconnu neutralisé silencieusement")
                val response = CallResponse.Builder()
                    .setDisallowCall(true)
                    .setRejectCall(true)
                    .setSkipCallLog(false)
                    .setSkipNotification(false)
                    .build()
                respondToCall(callDetails, response)
                return
            }

            // B) Piège Wangiri international (surtaxe prouvée)
            if (isWangiriTrap(rawNumber)) {
                Log.w(TAG, "Appel bloqué : Indicatif international à surtaxe abusive (Wangiri)")
                val response = CallResponse.Builder()
                    .setDisallowCall(true)
                    .setRejectCall(true)
                    .setSkipCallLog(false)
                    .setSkipNotification(true)
                    .build()
                respondToCall(callDetails, response)
                return
            }

            // C) Attestation Télécom STIR/SHAKEN échouée (Usurpation confirmée par le transporteur)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val verificationStatus = callDetails.callerNumberVerificationStatus
                if (verificationStatus == android.telecom.Connection.VERIFICATION_STATUS_FAILED) {
                    Log.w(TAG, "Appel bloqué : Échec d'attestation cryptographique réseau STIR/SHAKEN")
                    val response = CallResponse.Builder()
                        .setDisallowCall(true)
                        .setRejectCall(true)
                        .setSkipCallLog(false)
                        .setSkipNotification(true)
                        .build()
                    respondToCall(callDetails, response)
                    return
                }
            }

            // =========================================================================
            // PALIER 3 : ÉVALUATION PAR NIVEAUX DES SIGNAUX HEURISTIQUES
            // Une heuristique isolée ne bloque JAMAIS seule pour prévenir les faux positifs
            // =========================================================================
            var heuristicSignalsCount = 0
            var heuristicScore = 0

            // Heuristique 1 : Format NANP impossible (commence par 0/1 ou 555-01xx)
            if (isInvalidNanpFormat(rawNumber)) {
                heuristicSignalsCount++
                heuristicScore += 40
            }

            // Heuristique 2 : Usurpation locale présumée (Neighbor / Cluster Spoofing)
            if (isNeighborSpoofing(applicationContext, rawNumber)) {
                heuristicSignalsCount++
                heuristicScore += 30
            }

            // Heuristique 3 : Entropie artificielle ou motif arithmétique VoIP
            val entropy = calculateDigitEntropy(rawNumber)
            val hasArithmetic = hasArithmeticPattern(rawNumber)
            if (entropy < 2.0) {
                heuristicSignalsCount++
                heuristicScore += 25
            }
            if (hasArithmetic) {
                heuristicSignalsCount++
                heuristicScore += 25
            }

            // Heuristique 4 : Rafale de robocall rotatif (plusieurs numéros inconnus du même préfixe NPA-NXX en < 10 min)
            val isStirShakenPassed = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                callDetails.callerNumberVerificationStatus == android.telecom.Connection.VERIFICATION_STATUS_PASSED
            if (!isStirShakenPassed && ShieldNetDatabaseHelper.recordAndDetectPrefixBurst(rawNumber, phoneHash)) {
                heuristicSignalsCount++
                heuristicScore += 35
            }

            // RÈGLE ANTI-FAUX POSITIFS :
            // Pour bloquer automatiquement (RISQUE ÉLEVÉ), il faut AU MOINS 2 signaux indépendants et un score >= 60.
            // Si un seul signal est présent (score entre 25 et 55), il s'agit d'un RISQUE INTERMÉDIAIRE :
            // On NE bloque PAS l'appel, on le laisse sonner pour ne pas priver l'utilisateur d'un appel légitime (livraison, médecin, voisin).
            if (heuristicSignalsCount >= 2 && heuristicScore >= 60) {
                Log.w(TAG, "Appel bloqué : Multiples signaux heuristiques concordants ($heuristicSignalsCount signaux)")
                ShieldNetDatabaseHelper.recordScreeningDecision(applicationContext, true, "HEURISTIC_MULTI_SIGNAL")
                val response = CallResponse.Builder()
                    .setDisallowCall(true)
                    .setRejectCall(true)
                    .setSilenceCall(true)
                    .setSkipCallLog(false)
                    .setSkipNotification(true)
                    .build()
                respondToCall(callDetails, response)
                return
            }

            if (heuristicSignalsCount == 1) {
                Log.d(TAG, "Risque intermédiaire détecté : appel autorisé sans blocage pour prévenir un faux positif")
                ShieldNetDatabaseHelper.recordScreeningDecision(applicationContext, false, "HEURISTIC_SINGLE_SIGNAL_ALLOWED")
                respondToCall(callDetails, CallResponse.Builder().build())
                return
            }

            Log.d(TAG, "Appel autorisé par l'analyse locale")
            ShieldNetDatabaseHelper.recordScreeningDecision(applicationContext, false, "ALLOWED_CLEAN")
            respondToCall(callDetails, CallResponse.Builder().build())
        } catch (e: Exception) {
            // Fail-Safe robuste : En cas d'erreur imprévue ou d'absence de sel Keystore, ne jamais bloquer l'appel ni crasher le service OS
            Log.e(TAG, "Erreur inattendue dans onScreenCall (comportement fail-safe, appel autorisé): ${e.message}", e)
            respondToCall(callDetails, CallResponse.Builder().build())
        } finally {
            if (startNanos > 0L) {
                val elapsedUs = (SystemClock.elapsedRealtimeNanos() - startNanos) / 1_000.0
                Log.d(TAG, "[DEBUG_BENCH] onScreenCall_latency_us=%.2f".format(elapsedUs))
            }
        }
    }
}
