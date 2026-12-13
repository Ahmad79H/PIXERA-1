package com.p7studio.pixora.engine

import android.content.Context
import android.util.Log
import com.google.firebase.auth.FirebaseAuth
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Tiny "still locked, still alive" beacon written while the screen is off.
 *
 * It only refreshes the member's live slot (never the usage slot), so the
 * partner sees `Locked · just now` instead of a stale card. It is not a sync:
 * the 6-second cadence stays asleep. Woken by [PresenceAlarmReceiver] with a
 * Doze-allowed wakeup alarm.
 */
object PresencePinger {
    private const val TAG = "PresencePing"
    private const val MINUTE_MS = 60_000L
    private const val PING_TOTAL_TIMEOUT_MS = 9_000L

    /**
     * Backoff ladder while locked. Attempt 0 is the first ping after locking.
     *
     * The first rungs are deliberately short (5/10/15 min): the previous
     * ladder jumped straight to 30 minutes, so a phone locked for half an
     * hour legitimately showed "Locked · 29m ago" as its freshest state —
     * inside the owner's acceptance window. Long rungs still protect the
     * battery overnight; charging keeps the dense 5-minute cadence.
     */
    fun nextDelayMs(attempt: Int, isCharging: Boolean): Long {
        if (isCharging) return 5 * MINUTE_MS
        return when (attempt.coerceAtLeast(0)) {
            0 -> 5 * MINUTE_MS
            1 -> 10 * MINUTE_MS
            2, 3, 4 -> 15 * MINUTE_MS
            5 -> 30 * MINUTE_MS
            else -> 60 * MINUTE_MS
        }
    }

    /** Writes one encrypted live-slot update. Returns true on a confirmed write. */
    suspend fun ping(context: Context): Boolean {
        val app = context.applicationContext
        val prefs = SyncPrefs(app)
        if (!prefs.presencePingEnabled || !prefs.hasActiveSession || !prefs.syncEnabled) return false
        val user = FirebaseAuth.getInstance().currentUser ?: return false
        val uid = prefs.uid ?: user.uid
        val roomCode = prefs.roomCode ?: return false
        val password = prefs.password ?: return false

        val client = FirestoreRoomClient()
        return withTimeoutOrNull(PING_TOTAL_TIMEOUT_MS) {
            val room = runCatching { client.roomRef(roomCode).get().await() }.getOrNull()
                ?: return@withTimeoutOrNull false
            if (!room.exists()) return@withTimeoutOrNull false
            val members = (room.get("memberUids") as? List<*>)
                ?.mapNotNull { it as? String }
                .orEmpty()
            if (uid !in members) return@withTimeoutOrNull false

            val tracker = UsageTelemetryTracker(app)
            val battery = tracker.readBatteryStatus()
            val now = System.currentTimeMillis()
            val payload = LiveTelemetryPayload(
                packageName = "",
                appLabel = "Screen Locked",
                appOpenedAtMs = now,
                isScreenLocked = true,
                isInCall = tracker.isDeviceInCall(),
                syncPaused = !prefs.syncEnabled,
                hasUsagePermission = PermissionHelper.hasUsageAccess(app),
                batteryPercent = battery.percent,
                isCharging = battery.isCharging,
                screenTime24hMs = prefs.lastScreenTime24hMs,
                updatedAtMs = now,
                appVersionCode = prefs.appVersionCode,
                engineHeartbeatAtMs = prefs.serviceHeartbeatAtMs,
                keepAliveTickAtMs = prefs.keepAliveTickAtMs,
                serviceRestartCount = prefs.serviceRestartCount,
                liveModeOn = prefs.liveMode,
            )
            val result = client.publishTelemetry(
                roomCode = roomCode,
                password = password,
                uid = uid,
                memberUids = members,
                livePayload = payload,
                recentUsage = emptyList(),
                apps24h = emptyList(),
                includeLive = true,
                includeUsage = false,
            )
            if (result.isSuccess) {
                prefs.lastPresenceAtMs = now
                true
            } else {
                Log.w(TAG, "Presence write failed: ${result.exceptionOrNull()?.javaClass?.simpleName}")
                false
            }
        } ?: false.also { Log.w(TAG, "Presence ping timed out") }
    }
}
