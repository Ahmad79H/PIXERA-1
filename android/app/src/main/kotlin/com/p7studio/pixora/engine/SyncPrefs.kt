package com.p7studio.pixora.engine

import android.content.Context
import android.content.SharedPreferences
import android.os.Build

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
    /** The newest wake-up request this device already answered. */
    var lastWakeHandledAtMs: Long
        get() = prefs.getLong(KEY_LAST_WAKE_HANDLED_AT, 0L)
        set(value) = prefs.edit().putLong(KEY_LAST_WAKE_HANDLED_AT, value).apply()

    /** Who asked for the last wake-up (shown in the notification). */
    var lastWakeFromUid: String?
        get() = prefs.getString(KEY_LAST_WAKE_FROM, null)
        set(value) {
            prefs.edit().apply {
                if (value == null) remove(KEY_LAST_WAKE_FROM) else putString(KEY_LAST_WAKE_FROM, value)
            }.apply()
        }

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

    /**
     * Installed build number of this app (9 for `6.3.0+9`).
     *
     * It is published with every live slot so the partner can see that a
     * stale card comes from an outdated app, not from a broken room.
     */
    val appVersionCode: Int = runCatching {
        val app = context.applicationContext
        val info = app.packageManager.getPackageInfo(app.packageName, 0)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode.toInt()
        } else {
            @Suppress("DEPRECATION")
            info.versionCode
        }
    }.getOrDefault(0)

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

    /** Slow "still locked, still alive" beacon while the screen is off. On by default. */
    var presencePingEnabled: Boolean
        get() = prefs.getBoolean(KEY_PRESENCE_ENABLED, true)
        set(value) = prefs.edit().putBoolean(KEY_PRESENCE_ENABLED, value).apply()

    /**
     * Continuous mode: keep the engine awake and publishing even while the
     * screen is off and the app is swiped away. Off = the battery friendly
     * "locked presence beacon" behaviour.
     */
    var liveMode: Boolean
        get() = prefs.getBoolean(KEY_LIVE_MODE, true)
        set(value) = prefs.edit().putBoolean(KEY_LIVE_MODE, value).apply()

    /** Liveness ping written by the service on every tick. */
    var serviceHeartbeatAtMs: Long
        get() = prefs.getLong(KEY_SERVICE_HEARTBEAT, 0L)
        set(value) = prefs.edit().putLong(KEY_SERVICE_HEARTBEAT, value).apply()

    /**
     * PID of the process that owns the foreground service. The keep-alive
     * alarm uses it to tell "the engine died" apart from "the engine is
     * asleep in Doze" — only the first one needs a restart.
     */
    var servicePid: Int
        get() = prefs.getInt(KEY_SERVICE_PID, 0)
        set(value) = prefs.edit().putInt(KEY_SERVICE_PID, value).apply()

    /** Last time the keep-alive alarm fired (diagnostics + freshness proof). */
    var keepAliveTickAtMs: Long
        get() = prefs.getLong(KEY_KEEPALIVE_TICK, 0L)
        set(value) = prefs.edit().putLong(KEY_KEEPALIVE_TICK, value).apply()

    /** How many times the keep-alive alarm had to resurrect the service. */
    var serviceRestartCount: Int
        get() = prefs.getInt(KEY_RESTART_COUNT, 0)
        set(value) = prefs.edit().putInt(KEY_RESTART_COUNT, value).apply()

    /** Why the engine stopped last time ("user", "auth", "gate", ...). */
    var lastStopReason: String
        get() = prefs.getString(KEY_LAST_STOP_REASON, "").orEmpty()
        set(value) = prefs.edit().putString(KEY_LAST_STOP_REASON, value).apply()

    /**
     * Set when the user really signed out (confirmed by the auth listener).
     * A transient null currentUser (process restart before the Firebase
     * session is restored) must never wipe the room session.
     */
    var signedOutAtMs: Long
        get() = prefs.getLong(KEY_SIGNED_OUT_AT, 0L)
        set(value) = prefs.edit().putLong(KEY_SIGNED_OUT_AT, value).apply()

    /** Rung of the presence ladder since the last lock. */
    var presenceAttempt: Int
        get() = prefs.getInt(KEY_PRESENCE_ATTEMPT, 0)
        set(value) = prefs.edit().putInt(KEY_PRESENCE_ATTEMPT, value).apply()

    var lastPresenceAtMs: Long
        get() = prefs.getLong(KEY_LAST_PRESENCE, 0L)
        set(value) = prefs.edit().putLong(KEY_LAST_PRESENCE, value).apply()

    /**
     * The four daily wake-ups (00:00 / 06:00 / 12:00 / 18:00) are armed.
     *
     * They revive the engine when an OEM battery manager froze it for hours.
     */
    var dailyWakeupEnabled: Boolean
        get() = prefs.getBoolean(KEY_DAILY_WAKEUP_ENABLED, true)
        set(value) = prefs.edit().putBoolean(KEY_DAILY_WAKEUP_ENABLED, value).apply()

    /** When the last daily wake-up fired. */
    var lastDailyWakeupAtMs: Long
        get() = prefs.getLong(KEY_LAST_DAILY_WAKEUP, 0L)
        set(value) = prefs.edit().putLong(KEY_LAST_DAILY_WAKEUP, value).apply()

    /** Last known 24h screen time so a presence ping never publishes 0. */
    var lastScreenTime24hMs: Long
        get() = prefs.getLong(KEY_LAST_SCREEN_TIME, 0L)
        set(value) = prefs.edit().putLong(KEY_LAST_SCREEN_TIME, value).apply()

    fun clearSession() {
        prefs.edit()
            .remove(KEY_ROOM_CODE)
            .remove(KEY_PASSWORD)
            .remove(KEY_UID)
            .remove(KEY_USAGE_JSON)
            .remove(KEY_PRESENCE_ATTEMPT)
            .remove(KEY_LAST_SCREEN_TIME)
            .putBoolean(KEY_SYNC_ENABLED, true)
            .putBoolean(KEY_LIVE_MODE, true)
            .putLong(KEY_SERVICE_HEARTBEAT, 0L)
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
        private const val KEY_PRESENCE_ENABLED = "presence_ping_enabled"
        private const val KEY_PRESENCE_ATTEMPT = "presence_attempt"
        private const val KEY_LIVE_MODE = "live_mode"
        private const val KEY_SERVICE_HEARTBEAT = "service_heartbeat_at_ms"
        private const val KEY_SERVICE_PID = "service_pid"
        private const val KEY_KEEPALIVE_TICK = "keepalive_tick_at_ms"
        private const val KEY_RESTART_COUNT = "service_restart_count"
        private const val KEY_LAST_STOP_REASON = "last_stop_reason"
        private const val KEY_SIGNED_OUT_AT = "signed_out_at_ms"
        private const val KEY_LAST_PRESENCE = "last_presence_at_ms"
        private const val KEY_LAST_SCREEN_TIME = "last_screen_time_24h_ms"
        private const val KEY_DAILY_WAKEUP_ENABLED = "daily_wakeup_enabled"
        private const val KEY_LAST_DAILY_WAKEUP = "last_daily_wakeup_at_ms"
        private const val KEY_LAST_WAKE_HANDLED_AT = "last_wake_handled_at_ms"
        private const val KEY_LAST_WAKE_FROM = "last_wake_from_uid"
    }
}
