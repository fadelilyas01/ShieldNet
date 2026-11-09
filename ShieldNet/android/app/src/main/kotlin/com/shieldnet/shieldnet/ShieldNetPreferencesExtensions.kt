package com.shieldnet.shieldnet

import android.content.SharedPreferences

/**
 * Extensions sécurisées pour SharedPreferences garantissant l'interopérabilité Fail-Secure
 * entre Flutter (Dart int stocké sous forme de java.lang.Long 64-bit) et le runtime Android natif.
 * Élimine les ClassCastException (CWE-843 / Sentry SHIELDNET-2).
 */
fun SharedPreferences.getSafeInt(key: String, defValue: Int): Int {
    return try {
        val value = all[key]
        when (value) {
            is Number -> value.toInt()
            is String -> value.toIntOrNull() ?: defValue
            else -> defValue
        }
    } catch (_: Exception) {
        defValue
    }
}

fun SharedPreferences.getSafeLong(key: String, defValue: Long): Long {
    return try {
        val value = all[key]
        when (value) {
            is Number -> value.toLong()
            is String -> value.toLongOrNull() ?: defValue
            else -> defValue
        }
    } catch (_: Exception) {
        defValue
    }
}

fun SharedPreferences.getSafeBoolean(key: String, defValue: Boolean): Boolean {
    return try {
        val value = all[key]
        when (value) {
            is Boolean -> value
            is String -> value.toBoolean()
            is Number -> value.toInt() != 0
            else -> defValue
        }
    } catch (_: Exception) {
        defValue
    }
}

fun SharedPreferences.getSafeString(key: String, defValue: String): String {
    return try {
        all[key]?.toString() ?: defValue
    } catch (_: Exception) {
        defValue
    }
}
