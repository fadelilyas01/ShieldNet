package com.shieldnet.shieldnet

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Tests unitaires JVM vérifiant les invariants natifs de normalisation VoLTE/IMS,
 * de variantes canoniques sans PII, et de détection de rafales NPA-NXX.
 */
class ShieldNetDecisionEngineJvmTest {

    @Test
    fun `extractCleanPhone and normalizePhoneNumber handle VoLTE and IMS suffixes`() {
        val variants = listOf(
            "+18198097469",
            "18198097469",
            "8198097469",
            "(819) 809-7469",
            "tel:+18198097469;phone-context=+1",
            "sip:18198097469@ims.mnc490.mcc302.3gppnetwork.org",
            "+18198097469;isub=9876"
        )
        for (raw in variants) {
            assertEquals("Failed for $raw", "+18198097469", ShieldNetDatabaseHelper.normalizePhoneNumber(raw))
        }
    }

    @Test
    fun `buildNumberVariants generates 10-digit, 11-digit and E164 variants`() {
        val variants = ShieldNetDatabaseHelper.buildNumberVariants("tel:+18198097469;phone-context=+1")
        assertTrue(variants.contains("18198097469"))
        assertTrue(variants.contains("+18198097469"))
        assertTrue(variants.contains("8198097469"))
        assertTrue(variants.contains("+8198097469"))
    }

    @Test
    fun `sha256Hex and extractNanpPrefixHash are deterministic and non-empty`() {
        val p1 = ShieldNetDatabaseHelper.extractNanpPrefixHash("+18193421111")
        val p2 = ShieldNetDatabaseHelper.extractNanpPrefixHash("819-342-9999")
        val p3 = ShieldNetDatabaseHelper.extractNanpPrefixHash("+15142345678")
        assertEquals(64, p1.length)
        assertEquals(p1, p2)
        assertFalse(p1 == p3)
    }

    @Test
    fun `recordAndDetectPrefixBurst detects rotating robocall on same NPA-NXX`() {
        val first = ShieldNetDatabaseHelper.recordAndDetectPrefixBurst("+14386211001", "hash_rot_1")
        assertFalse(first)
        val second = ShieldNetDatabaseHelper.recordAndDetectPrefixBurst("+14386219999", "hash_rot_2")
        assertTrue(second)
    }
}
