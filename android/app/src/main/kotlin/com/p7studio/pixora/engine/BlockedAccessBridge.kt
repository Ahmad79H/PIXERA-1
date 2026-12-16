package com.p7studio.pixora.engine

import android.content.Context

/**
 * Bridge between the native engine's "this account is blocked" decision and
 * the Flutter UI.
 *
 * Why this exists: the native engine owns the authoritative block observer
 * (`FocusSyncService.observeBlockGate`), but it writes into
 * `pixora_sync_prefs` — a file the Dart side never reads. The Dart gate
 * (`BlockedGate`, rendered above the whole shell) reads the
 * `shared_preferences` file instead, so the blocked user was never actually
 * locked out of the app: the engine stopped, the UI kept working.
 *
 * Two channels now carry the same fact:
 *
 *  1. This bridge mirrors the uid into the `FlutterSharedPreferences` file
 *     under the key the Dart `shared_preferences` package uses
 *     (`flutter.` + `blocked_access_uid`), so a cold app start already knows.
 *  2. `SyncMethodChannel.getStatus` reports `blockedUid` in the snapshot, so
 *     a live app learns about a block without waiting for a restart.
 */
object BlockedAccessBridge {

    /** The shared_preferences file used by the Flutter plugin on Android. */
    private const val FLUTTER_PREFS_NAME = "FlutterSharedPreferences"

    /** Dart reads `blocked_access_uid`; the plugin prefixes keys with `flutter.`. */
    private const val BLOCKED_UID_KEY = "flutter.blocked_access_uid"

    /** Mirrors the blocked uid into the Dart-visible preferences. */
    fun setBlocked(context: Context, uid: String?) {
        runCatching {
            val prefs = context.applicationContext
                .getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit().apply {
                if (uid.isNullOrBlank()) remove(BLOCKED_UID_KEY) else putString(BLOCKED_UID_KEY, uid)
            }.apply()
        }
    }

    /** The blocked uid cached for the Dart layer, if any. */
    fun blockedUid(context: Context): String? = runCatching {
        context.applicationContext
            .getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE)
            .getString(BLOCKED_UID_KEY, null)
            ?.takeIf { it.isNotBlank() }
    }.getOrNull()
}
