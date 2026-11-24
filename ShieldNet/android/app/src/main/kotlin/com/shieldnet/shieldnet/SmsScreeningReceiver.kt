package com.shieldnet.shieldnet

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Telephony
import android.util.Log
import androidx.core.app.NotificationCompat
import java.text.Normalizer
import java.util.regex.Pattern

class SmsScreeningReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "ShieldNetSms"
        private const val CHANNEL_ID = "shieldnet_phishing_alerts"
        private const val NOTIFICATION_ID = 2027

        // Motifs suspects bilingues (FR / EN) : colis, banques, péages, organismes fiscaux, urgence
        private val SUSPICIOUS_PATTERNS = listOf(
            Pattern.compile("(?i)(interac|virement|e-transfer|etransfer|wire[ -]?transfer|zelle|venmo|cash[ -]?app|paypal)"),
            Pattern.compile("(?i)(desjardins|accesd|scotiabank|rbc|td|bmo|cibc|banque|bank|chase|wellsfargo|citibank)"),
            Pattern.compile("(?i)(remboursement|refund|rebate|bloqu[eé]|suspendu|suspended|locked|restricted|unauthorized)"),
            Pattern.compile("(?i)(colis|package|parcel|livraison|delivery|shipment|tracking|usps|canadapost|postes[ -]?canada|purolator|fedex|ups|dhl)"),
            Pattern.compile("(?i)(frais[ -]?de[ -]?douane|customs[ -]?fee|delivery[ -]?fee|frais[ -]?de[ -]?port|adresse[ -]?incorrecte|failed[ -]?delivery)"),
            Pattern.compile("(?i)(peage|toll|407[ -]?etr|sunpass|ezpass|e-zpass|fastrak|txtag|amende|contravention|infraction)"),
            Pattern.compile("(?i)(arc|cra|revenu[ -]?qu[eé]bec|saaq|ramq|service[ -]?canada|irs|internal[ -]?revenue|social[ -]?security|medicare)"),
            Pattern.compile("(?i)(urgent|imm[eé]diat|immediate|action[ -]?requise|action[ -]?required|24h|24[ -]?hours|final[ -]?notice|derniere[ -]?relance)"),
            Pattern.compile("(?i)(cliquez|click[ -]?here|click[ -]?link|update[ -]?now|mettre[ -]?a[ -]?jour|r[eé]clamer|claim)")
        )

        private val SUSPICIOUS_LINK_PATTERN = Pattern.compile(
            "(?i)(https?:\\/\\/|www\\.|bit\\.ly|tinyurl\\.com|t\\.co|is\\.gd|rb\\.gy|cutt\\.ly|ow\\.ly|shorturl|\\.xyz|\\.top|\\.click|\\.club|\\.sbs|\\.rest|\\.online|\\.site|@)"
        )
    }

    private fun isContact(context: Context, phoneNumber: String): Boolean {
        return try {
            val uri = android.net.Uri.withAppendedPath(
                android.provider.ContactsContract.PhoneLookup.CONTENT_FILTER_URI,
                android.net.Uri.encode(phoneNumber)
            )
            val projection = arrayOf(android.provider.ContactsContract.PhoneLookup._ID)
            context.contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
                cursor.moveToFirst()
            } ?: false
        } catch (e: Exception) {
            false
        }
    }

    private fun normalizeText(text: String): String {
        val normalized = Normalizer.normalize(text, Normalizer.Form.NFD)
        return Pattern.compile("\\p{InCombiningDiacriticalMarks}+").matcher(normalized).replaceAll("").lowercase()
    }

    private fun isSmishingSuspicious(body: String?): Boolean {
        if (body.isNullOrBlank()) return false
        val cleanBody = normalizeText(body)

        val hasLink = SUSPICIOUS_LINK_PATTERN.matcher(cleanBody).find()
        val keywordMatches = SUSPICIOUS_PATTERNS.count { it.matcher(cleanBody).find() }

        // Si le message a un lien suspect ET au moins un mot clé suspect, ou au moins 2 indicateurs forts
        return (hasLink && keywordMatches >= 1) || (keywordMatches >= 2)
    }

    private fun safeAbortBroadcast() {
        try {
            if (isOrderedBroadcast) {
                abortBroadcast()
            }
        } catch (e: Exception) {
            Log.w(TAG, "Interruption de diffusion non supportée: ${e.message}")
        }
    }

    private fun notifySuspiciousSms(context: Context, rawSender: String, snippet: String) {
        try {
            val notificationManager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "Alertes Anti-Phishing ShieldNet",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Avertissements immédiats en cas de SMS suspect ou tentative de smishing"
                    enableLights(true)
                    enableVibration(true)
                }
                notificationManager.createNotificationChannel(channel)
            }

            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(
                context,
                0,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val cleanSnippet = if (snippet.length > 80) "${snippet.take(77)}..." else snippet

            val notification = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle("Alerte ShieldNet : SMS Suspect Détecté")
                .setContentText("Message suspect intercepté. Ne cliquez sur aucun lien.")
                .setStyle(NotificationCompat.BigTextStyle().bigText("Expéditeur: $rawSender\nContenu suspect: $cleanSnippet\n\nShieldNet vous recommande de ne cliquer sur aucun lien et de ne transmettre aucun renseignement personnel."))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_ALARM)
                .setAutoCancel(true)
                .setContentIntent(pendingIntent)
                .build()

            notificationManager.notify(NOTIFICATION_ID, notification)
        } catch (e: Exception) {
            Log.e(TAG, "Erreur lors de l'émission de la notification d'alerte: ${e.message}")
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Telephony.Sms.Intents.SMS_RECEIVED_ACTION) {
            val messages = Telephony.Sms.Intents.getMessagesFromIntent(intent)
            
            for (sms in messages) {
                val rawNumber = sms.displayOriginatingAddress
                val body = sms.messageBody
                if (!rawNumber.isNullOrEmpty()) {
                    val phoneHash = ShieldNetDatabaseHelper.hashPhoneNumber(context, rawNumber)
                    Log.d(TAG, "SMS entrant analysé localement par le filtre de sécurité ShieldNet")

                    // 1. Immunité d'urgence absolue
                    if (ShieldNetDatabaseHelper.isEmergencyNumber(context, rawNumber, phoneHash)) {
                        Log.i(TAG, "SMS autorisé : Service prioritaire certifié")
                        continue
                    }
                    
                    // 2. Blocage si numéro sur liste noire
                    if (ShieldNetDatabaseHelper.isNumberBlacklisted(context, phoneHash)) {
                        Log.w(TAG, "SMS indésirable bloqué par la liste de filtrage locale")
                        safeAbortBroadcast()
                        notifySuspiciousSms(context, rawNumber, body ?: "")
                        return
                    }

                    // 3. Détection de Smishing heuristique sur inconnu
                    if (!isContact(context, rawNumber) && isSmishingSuspicious(body)) {
                        Log.w(TAG, "SMS suspect de type hameçonnage/smishing intercepté localement")
                        safeAbortBroadcast()
                        notifySuspiciousSms(context, rawNumber, body ?: "")
                        return
                    }
                }
            }
        }
    }
}

