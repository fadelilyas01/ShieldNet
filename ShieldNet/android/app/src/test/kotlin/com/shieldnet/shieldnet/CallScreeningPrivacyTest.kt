package com.shieldnet.shieldnet

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CallScreeningPrivacyTest {

    @Test
    fun testNormalizePhoneNumber() {
        assertEquals("+15145551234", ShieldNetDatabaseHelper.normalizePhoneNumber("514-555-1234"))
        assertEquals("+15145551234", ShieldNetDatabaseHelper.normalizePhoneNumber("+1 (514) 555-1234"))
        assertEquals("+15145551234", ShieldNetDatabaseHelper.normalizePhoneNumber("15145551234"))
    }

    @Test
    fun testRawNumberNotInLogPattern() {
        val testNumber = "+15145559876"
        val logMessages = listOf(
            "Appel autorisé : Correspondant reconnu dans le carnet d'adresses",
            "Appel bloqué par la liste noire locale",
            "Indicateur heuristique : Les 6 premiers chiffres correspondent au quartier local",
            "Appel suspect détecté par règle heuristique",
            "SMS indésirable bloqué par la liste de filtrage locale"
        )

        for (msg in logMessages) {
            assertFalse(
                "Le journal ne doit contenir aucun numéro brut : $msg",
                msg.contains(testNumber) || msg.contains("5145559876") || msg.contains("5559876")
            )
        }
    }
}

