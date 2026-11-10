package com.shieldnet.shieldnet

import android.content.Context
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.util.Log
import androidx.annotation.RequiresApi

/**
 * Tuile native du panneau de Configuration Rapide Android (Quick Settings Tile).
 * Permet d'activer ou de désactiver le Mode Bouclier Strict (Contacts Uniquement)
 * en un seul geste depuis le volet de notifications Android.
 */
@RequiresApi(Build.VERSION_CODES.N)
class ShieldNetTileService : TileService() {

    companion object {
        private const val TAG = "ShieldNetTileService"
    }

    override fun onStartListening() {
        super.onStartListening()
        syncTileState()
    }

    override fun onClick() {
        super.onClick()
        try {
            val currentStrict = isStrictShieldActive()
            val nextStrict = !currentStrict
            setStrictShieldActive(nextStrict)
            syncTileState(nextStrict)
        } catch (e: Exception) {
            Log.e(TAG, "Erreur lors du basculement de la tuile ShieldNet: ${e.message}")
        }
    }

    private fun isStrictShieldActive(): Boolean {
        val flutterPrefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (flutterPrefs.getSafeBoolean("flutter.settings_contacts_only", false)) {
            return true
        }
        val nativePrefs = getSharedPreferences("shieldnet_prefs", Context.MODE_PRIVATE)
        return nativePrefs.getSafeBoolean("contacts_only_mode", false)
    }

    private fun setStrictShieldActive(enabled: Boolean) {
        val flutterPrefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        flutterPrefs.edit().putBoolean("flutter.settings_contacts_only", enabled).apply()

        val nativePrefs = getSharedPreferences("shieldnet_prefs", Context.MODE_PRIVATE)
        nativePrefs.edit().putBoolean("contacts_only_mode", enabled).apply()
    }

    private fun syncTileState(overrideState: Boolean? = null) {
        val tile = qsTile ?: return
        val isStrict = overrideState ?: isStrictShieldActive()

        tile.state = if (isStrict) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = "Bouclier Strict"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = if (isStrict) "Contacts seuls" else "Standard"
        }
        tile.updateTile()
    }
}

