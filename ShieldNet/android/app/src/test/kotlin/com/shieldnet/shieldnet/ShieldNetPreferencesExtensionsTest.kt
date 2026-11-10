package com.shieldnet.shieldnet

import android.content.SharedPreferences
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ShieldNetPreferencesExtensionsTest {

    private class FakeSharedPreferences(private val data: Map<String, Any?>) : SharedPreferences {
        override fun getAll(): Map<String, *> = data
        override fun getString(key: String?, defValue: String?): String? = data[key] as? String ?: defValue
        override fun getStringSet(key: String?, defValues: Set<String>?): Set<String>? = defValues
        override fun getInt(key: String?, defValue: Int): Int = (data[key] as? Int) ?: defValue
        override fun getLong(key: String?, defValue: Long): Long = (data[key] as? Long) ?: defValue
        override fun getFloat(key: String?, defValue: Float): Float = (data[key] as? Float) ?: defValue
        override fun getBoolean(key: String?, defValue: Boolean): Boolean = (data[key] as? Boolean) ?: defValue
        override fun contains(key: String?): Boolean = data.containsKey(key)
        override fun edit(): SharedPreferences.Editor = throw UnsupportedOperationException()
        override fun registerOnSharedPreferenceChangeListener(listener: SharedPreferences.OnSharedPreferenceChangeListener?) {}
        override fun unregisterOnSharedPreferenceChangeListener(listener: SharedPreferences.OnSharedPreferenceChangeListener?) {}
    }

    @Test
    fun testGetSafeIntHandlesLongFromFlutterDart() {
        // En Flutter, les entiers Dart sont sérialisés sous forme de java.lang.Long
        val prefs = FakeSharedPreferences(mapOf(
            "flutter.widget_blocked_count" to 42L,
            "widget_blocked_count" to 128L
        ))
        val countWithPrefix = prefs.getSafeInt("flutter.widget_blocked_count", 0)
        val countWithoutPrefix = prefs.getSafeInt("widget_blocked_count", 0)
        assertEquals(42, countWithPrefix)
        assertEquals(128, countWithoutPrefix)
    }

    @Test
    fun testGetSafeIntHandlesStandardInt() {
        val prefs = FakeSharedPreferences(mapOf("test_int" to 15))
        val result = prefs.getSafeInt("test_int", 0)
        assertEquals(15, result)
    }

    @Test
    fun testGetSafeIntHandlesStringNumber() {
        val prefs = FakeSharedPreferences(mapOf("str_count" to "88"))
        val result = prefs.getSafeInt("str_count", 0)
        assertEquals(88, result)
    }

    @Test
    fun testGetSafeIntReturnsDefaultOnMissingKey() {
        val prefs = FakeSharedPreferences(emptyMap())
        val result = prefs.getSafeInt("missing_key", 99)
        assertEquals(99, result)
    }

    @Test
    fun testGetSafeLongHandlesIntAndLong() {
        val prefs = FakeSharedPreferences(mapOf("long_val" to 1000L, "int_val" to 500))
        assertEquals(1000L, prefs.getSafeLong("long_val", 0L))
        assertEquals(500L, prefs.getSafeLong("int_val", 0L))
    }

    @Test
    fun testGetSafeBooleanHandlesBooleansAndStrings() {
        val prefs = FakeSharedPreferences(mapOf(
            "flutter.widget_shield_active" to true,
            "str_bool" to "true",
            "int_bool" to 1
        ))
        assertTrue(prefs.getSafeBoolean("flutter.widget_shield_active", false))
        assertTrue(prefs.getSafeBoolean("str_bool", false))
        assertTrue(prefs.getSafeBoolean("int_bool", false))
        assertFalse(prefs.getSafeBoolean("absent_key", false))
    }

    @Test
    fun testGetSafeString() {
        val prefs = FakeSharedPreferences(mapOf(
            "flutter.widget_last_sync" to "Mis à jour à 12:45",
            "num_str" to 1234
        ))
        assertEquals("Mis à jour à 12:45", prefs.getSafeString("flutter.widget_last_sync", ""))
        assertEquals("1234", prefs.getSafeString("num_str", ""))
        assertEquals("default", prefs.getSafeString("missing", "default"))
    }
}
