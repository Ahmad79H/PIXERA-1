package com.p7studio.pixora.engine

import android.content.Context
import android.content.SharedPreferences

/**
 * Native session store. Kept independent from the Dart-side stores because the
 * foreground service must keep working with the Flutter engine (and app process)
 * killed.
 */
class SyncPrefs(context: Context) {

    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences(FILE_NAME, Context.MODE_PRIVATE)

    var roomCode: String?
        get() = prefs.getString(KEY_ROOM_CODE, null)?.takeIf { it.isNotBlank() }
        set(value) {
            prefs.edit().apply {
                if (value == null) remove(KEY_ROOM_CODE) else putString(KEY_ROOM_CODE, value)
            }.apply()
        }

    var password: String?
        get() = prefs.getString(KEY_PASSWORD, null)?.takeIf { it.isNotBlank() }
        set(value) {
            prefs.edit().apply {
                if (value == null) remove(KEY_PASSWORD) else putString(KEY_PASSWORD, value)
            }.apply()
        }

    var uid: String?
        get() = prefs.getString(KEY_UID, null)?.takeIf { it.isNotBlank() }
        set(value) {
            prefs.edit().apply {
                if (value == null) remove(KEY_UID) else putString(KEY_UID, value)
            }.apply()
        }

    var syncEnabled: Boolean
        get() = prefs.getBoolean(KEY_SYNC_ENABLED, true)
        set(value) = prefs.edit().putBoolean(KEY_SYNC_ENABLED, value).apply()

    var consentAccepted: Boolean
        get() = prefs.getBoolean(KEY_CONSENT, false)
        set(value) = prefs.edit().putBoolean(KEY_CONSENT, value).apply()

    /** True when a room session exists AND consent was recorded. */
    val hasActiveSession: Boolean
        get() = !roomCode.isNullOrBlank() && !password.isNullOrBlank() && consentAccepted

    var blockedUid: String?
        get() = prefs.getString(KEY_BLOCKED_UID, null)
        set(value) {
            prefs.edit().apply {
                if (value == null) remove(KEY_BLOCKED_UID) else putString(KEY_BLOCKED_UID, value)
            }.apply()
        }

    /** Cached release gate, written by the service so boot recovery can gate offline. */
    var releaseMinSupportedVersionCode: Int
        get() = prefs.getInt(KEY_MIN_SUPPORTED, 0)
        set(value) = prefs.edit().putInt(KEY_MIN_SUPPORTED, value).apply()

    var releaseLatestVersionCode: Int
        get() = prefs.getInt(KEY_LATEST_VERSION, 0)
        set(value) = prefs.edit().putInt(KEY_LATEST_VERSION, value).apply()

    var releaseForceUpdate: Boolean
        get() = prefs.getBoolean(KEY_FORCE_UPDATE, false)
        set(value) = prefs.edit().putBoolean(KEY_FORCE_UPDATE, value).apply()

    var releaseDatabaseStopped: Boolean
        get() = prefs.getBoolean(KEY_DB_STOPPED, false)
        set(value) = prefs.edit().putBoolean(KEY_DB_STOPPED, value).apply()

    var releaseDownloadUrl: String
        get() = prefs.getString(KEY_DOWNLOAD_URL, "").orEmpty()
        set(value) = prefs.edit().putString(KEY_DOWNLOAD_URL, value).apply()

    /** Cached usage history so a restarted service resumes with real durations. */
    var cachedUsageJson: String?
        get() = prefs.getString(KEY_USAGE_JSON, null)
        set(value) {
            prefs.edit().apply {
                if (value == null) remove(KEY_USAGE_JSON) else putString(KEY_USAGE_JSON, value)
            }.apply()
        }

    /** Durable "leave the room" job so a disconnect survives offline/restarts. */
    var pendingLeaveRoomCode: String?
        get() = prefs.getString(KEY_PENDING_LEAVE, null)
        set(value) {
            prefs.edit().apply {
                if (value == null) remove(KEY_PENDING_LEAVE) else putString(KEY_PENDING_LEAVE, value)
            }.apply()
        }

    fun clearSession() {
        prefs.edit()
            .remove(KEY_ROOM_CODE)
            .remove(KEY_PASSWORD)
            .remove(KEY_UID)
            .remove(KEY_USAGE_JSON)
            .putBoolean(KEY_SYNC_ENABLED, true)
            .apply()
    }

    companion object {
        private const val FILE_NAME = "pixora_sync_prefs"
        private const val KEY_ROOM_CODE = "room_code"
        private const val KEY_PASSWORD = "room_password"
        private const val KEY_UID = "uid"
        private const val KEY_SYNC_ENABLED = "sync_enabled"
        private const val KEY_CONSENT = "consent_accepted"
        private const val KEY_BLOCKED_UID = "blocked_uid"
        private const val KEY_MIN_SUPPORTED = "release_min_supported_version_code"
        private const val KEY_LATEST_VERSION = "release_latest_version_code"
        private const val KEY_FORCE_UPDATE = "release_force_update"
        private const val KEY_DB_STOPPED = "release_database_stopped"
        private const val KEY_DOWNLOAD_URL = "release_download_url"
        private const val KEY_USAGE_JSON = "cached_usage_json"
        private const val KEY_PENDING_LEAVE = "pending_leave_room_code"
    }
}
