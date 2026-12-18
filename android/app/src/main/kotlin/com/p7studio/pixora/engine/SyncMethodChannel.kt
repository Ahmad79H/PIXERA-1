package com.p7studio.pixora.engine

import android.app.Activity
import android.content.Context
import com.google.firebase.auth.FirebaseAuth
import com.p7studio.pixora.MainActivity
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Flutter bridge for the native sync engine.
 *
 *  MethodChannel com.pixora/sync
 *    start {roomCode, password, uid, syncEnabled, consent} -> Bool
 *    stop -> Bool
 *    setSyncEnabled {enabled} -> Bool
 *    getStatus -> Map
 *    openUsageAccessSettings / openBatteryOptimizationSettings / openNotificationSettings
 *    hasUsageAccess / isBatteryOptimizationIgnored -> Bool
 *  EventChannel com.pixora/sync/status -> Map snapshot
 */
class SyncMethodChannel(private val context: Context) :
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {

    private var eventSink: EventChannel.EventSink? = null
    private val listener: (Map<String, Any?>) -> Unit = { snapshot ->
        MainActivity.runOnUi {
            eventSink?.success(snapshot)
        }
    }

    fun attach(methodChannel: MethodChannel, eventChannel: EventChannel) {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    fun detach() {
        SyncStatusBridge.removeListener(listener)
        eventSink = null
    }

    override fun onMethodCall(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> result.success(handleStart(call))
            "recover" -> result.success(FocusSyncService.recover(context))
            "stop" -> result.success(handleStop())
            "setSyncEnabled" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                result.success(handleSetSyncEnabled(enabled))
            }
            "getStatus" -> result.success(
                SyncStatusBridge.snapshot() + mapOf(
                    // Authoritative room binding: SyncStatusBridge is in-process,
                    // so after a process kill it reports defaults while the FGS
                    // may really be alive. The persisted native room is the
                    // source of truth; the running flag is bridged from the
                    // process that owns the service, so a fresh UI process sees
                    // false until it reconciles — which is exactly the signal the
                    // Dart supervisor uses to recover/resume.
                    "roomCode" to SyncPrefs(context).roomCode.orEmpty(),
                    "presencePingEnabled" to SyncPrefs(context).presencePingEnabled,
                    "lastPresenceAtMs" to SyncPrefs(context).lastPresenceAtMs.let { at ->
                        if (at > 0) at else SyncStatusBridge.snapshot()["lastSyncedAtMs"]
                    },
                    "isBatteryOptimizationIgnored" to PermissionHelper.isBatteryOptimizationIgnored(context),
                    "areNotificationsEnabled" to PermissionHelper.areNotificationsEnabled(context),
                    "manufacturer" to android.os.Build.MANUFACTURER.orEmpty(),
                    // ---- background guarantee diagnostics ----
                    "liveMode" to SyncPrefs(context).liveMode,
                    "canScheduleExactAlarms" to PermissionHelper.canScheduleExactAlarms(context),
                    "isDeviceUnlocked" to PermissionHelper.isDeviceUnlocked(context),
                    "serviceHeartbeatAtMs" to SyncPrefs(context).serviceHeartbeatAtMs,
                    "keepAliveTickAtMs" to SyncPrefs(context).keepAliveTickAtMs,
                    "serviceRestartCount" to SyncPrefs(context).serviceRestartCount,
                    "lastStopReason" to SyncPrefs(context).lastStopReason,
                    "hasActiveSession" to SyncPrefs(context).hasActiveSession,
                    // The block decision is owned by the native engine; the UI
                    // gate needs it in the snapshot to lock the account out.
                    "blockedUid" to (SyncPrefs(context).blockedUid
                        ?: BlockedAccessBridge.blockedUid(context)),
                    // ---- daily wake-ups (00:00 / 06:00 / 12:00 / 18:00) ----
                    "dailyWakeupEnabled" to SyncPrefs(context).dailyWakeupEnabled,
                    "lastDailyWakeupAtMs" to SyncPrefs(context).lastDailyWakeupAtMs,
                    "nextDailyWakeupAtMs" to (if (SyncPrefs(context).dailyWakeupEnabled) {
                        DailyWakeupReceiver.nextWakeupAt()
                    } else {
                        0L
                    }),
                ),
            )
            "setPresencePingEnabled" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                SyncPrefs(context).presencePingEnabled = enabled
                if (enabled) PresenceAlarmReceiver.scheduleForLock(context)
                else PresenceAlarmReceiver.cancel(context)
                result.success(true)
            }
            "requestNotificationPermission" ->
                result.success(PermissionHelper.requestNotificationPermission())
            "openUsageAccessSettings" -> {
                PermissionHelper.openUsageAccessSettings(context)
                result.success(null)
            }
            "openBatteryOptimizationSettings" -> {
                PermissionHelper.openBatteryOptimizationSettings(context)
                result.success(null)
            }
            "openNotificationSettings" -> {
                PermissionHelper.openNotificationSettings(context)
                result.success(null)
            }
            "hasUsageAccess" -> result.success(PermissionHelper.hasUsageAccess(context))
            "isBatteryOptimizationIgnored" -> result.success(PermissionHelper.isBatteryOptimizationIgnored(context))

            // ---- continuous mode / deep background permissions ----
            "setLiveMode" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                val prefs = SyncPrefs(context)
                prefs.liveMode = enabled
                if (enabled) {
                    // Re-arm the out-of-process alarm and wake the engine up so
                    // the new mode takes effect immediately.
                    KeepAliveReceiver.schedule(context)
                    FocusSyncService.recover(context)
                } else {
                    KeepAliveReceiver.schedule(context)
                }
                result.success(true)
            }
            "requestBatteryOptimizationExemption" ->
                result.success(PermissionHelper.requestBatteryOptimizationExemption(context))
            "canScheduleExactAlarms" ->
                result.success(PermissionHelper.canScheduleExactAlarms(context))
            "openExactAlarmSettings" -> {
                PermissionHelper.openExactAlarmSettings(context)
                result.success(null)
            }
            "openAutoStartSettings" ->
                result.success(PermissionHelper.openAutoStartSettings(context))
            "openAppDetails" -> {
                PermissionHelper.openAppDetails(context)
                result.success(null)
            }
            "setDailyWakeups" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                val prefs = SyncPrefs(context)
                prefs.dailyWakeupEnabled = enabled
                if (enabled) {
                    DailyWakeupReceiver.scheduleAll(context)
                } else {
                    DailyWakeupReceiver.cancelAll(context)
                }
                result.success(true)
            }
            "publishNow" -> {
                val started = FocusSyncService.publishNow(context)
                if (!started) FocusSyncService.start(context)
                result.success(true)
            }
            "keepAliveNow" -> {
                KeepAliveReceiver.schedule(context, 10_000L)
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun handleStart(call: io.flutter.plugin.common.MethodCall): Boolean {
        val roomCode = call.argument<String>("roomCode")?.trim()
        val password = call.argument<String>("password")
        val uid = call.argument<String>("uid")
        val syncEnabled = call.argument<Boolean>("syncEnabled") ?: true
        val consent = call.argument<Boolean>("consent") ?: true
        if (roomCode.isNullOrBlank() || password.isNullOrBlank() || uid.isNullOrBlank()) return false
        if (!consent) return false

        val prefs = SyncPrefs(context)
        // A blocked account must not be able to sync, even if the UI gate was
        // bypassed (the native engine is the last line of defence).
        val blockedUid = prefs.blockedUid ?: BlockedAccessBridge.blockedUid(context)
        if (blockedUid != null && blockedUid == uid) {
            prefs.lastStopReason = "gate:blocked"
            return false
        }
        // Permissions are NOT a start gate. A missing usage-access grant only
        // means the engine publishes less; refusing to start turned a soft
        // problem into a dead engine and a permanently stale partner card.
        // The UI keeps telling the user what is missing.

        prefs.roomCode = roomCode
        prefs.password = password
        prefs.uid = uid
        prefs.syncEnabled = syncEnabled
        prefs.consentAccepted = true
        prefs.pendingLeaveRoomCode = null
        prefs.signedOutAtMs = 0L
        return FocusSyncService.start(context)
    }

    private fun handleStop(): Boolean {
        val prefs = SyncPrefs(context)
        val roomCode = prefs.roomCode
        val uid = prefs.uid ?: FirebaseAuth.getInstance().currentUser?.uid

        // Fix #17: an explicit disconnect queues a durable leave job; a killed app
        // never deletes the room because this path is not reached.
        //
        // The room code and uid are passed into the job explicitly: clearSession()
        // below wipes them from prefs, and the worker used to read them from
        // there, so the leave silently never happened.
        if (roomCode != null && uid != null) {
            prefs.pendingLeaveRoomCode = roomCode
            SyncKeepAliveWorker.scheduleLeaveRetry(context, roomCode = roomCode, uid = uid)
        }
        FocusSyncService.stop(context)
        prefs.clearSession()
        // An explicit disconnect is not a sign-out: the keep-alive ladder must
        // be allowed to run again as soon as a new room is joined.
        prefs.signedOutAtMs = 0L
        return true
    }

    private fun handleSetSyncEnabled(enabled: Boolean): Boolean {
        SyncPrefs(context).syncEnabled = enabled
        return FocusSyncService.toggle(context, enabled)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        SyncStatusBridge.addListener(listener)
        events?.success(SyncStatusBridge.snapshot())
    }

    override fun onCancel(arguments: Any?) {
        SyncStatusBridge.removeListener(listener)
        eventSink = null
    }
}

/** Minimal bag of Activity helpers used by the engine. */
object ActivityHelper {
    @Volatile
    var current: Activity? = null
}
