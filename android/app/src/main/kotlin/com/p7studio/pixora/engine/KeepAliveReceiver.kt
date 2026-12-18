package com.p7studio.pixora.engine

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.util.Log
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/**
 * The alarm that outlives the app.
 *
 * Android can kill a foreground service process at any time (OEM battery
 * managers, low memory, "clear app" from the launcher, a crash). When that
 * happens every in-process recovery path dies with it: the coroutines, the
 * connectivity callback, the Firestore listeners — all of them live in the
 * killed process.
 *
 * The AlarmManager does not. This receiver therefore runs from the system and
 * is the only component guaranteed to still exist after the process died.
 * Every minute it asks [KeepAlivePolicy] whether the engine is still alive
 * and, if not, starts the foreground service again.
 *
 * The alarm is scheduled with `setExactAndAllowWhileIdle` when the user
 * granted the exact-alarm permission and falls back to a Doze-allowed
 * `setAndAllowWhileIdle` alarm otherwise, so it keeps working on every ROM.
 */
class KeepAliveReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context?, intent: Intent?) {
        val appContext = context?.applicationContext ?: return
        val action = intent?.action ?: return
        val pendingResult = goAsync()
        scope.launch {
            try {
                when (action) {
                    ACTION_KEEP_ALIVE -> tick(appContext)
                    Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                        // A reboot wipes every alarm and every process: rebuild the
                        // ladder so an active room survives the night.
                        val prefs = SyncPrefs(appContext)
                        // The daily windows are alarms too, and a reboot wipes
                        // them: rebuild them together with the keep-alive ladder.
                        DailyWakeupReceiver.scheduleAll(appContext)
                        if (prefs.hasActiveSession && prefs.signedOutAtMs == 0L) {
                            KeepAliveReceiver.schedule(appContext, 30_000L)
                            FocusSyncService.recover(appContext)
                        }
                    }
                    else -> return@launch
                }
            } catch (t: Throwable) {
                Log.w(TAG, "Keep-alive tick failed", t)
            } finally {
                runCatching { pendingResult.finish() }
            }
        }
    }

    private suspend fun tick(context: Context) {
        val prefs = SyncPrefs(context)
        val now = System.currentTimeMillis()
        prefs.keepAliveTickAtMs = now

        val decision = KeepAlivePolicy.decide(
            hasActiveSession = prefs.hasActiveSession && prefs.signedOutAtMs == 0L,
            liveMode = prefs.liveMode,
            heartbeatAtMs = prefs.serviceHeartbeatAtMs,
            nowMs = now,
            processAlive = isProcessAlive(prefs.servicePid),
        )

        // A wake-up request may be waiting in Firestore: the partner pressed
        // "wake up" while this phone was asleep. The alarm is the only thing
        // that still runs after the process was killed, so it answers the call.
        answerWakeRequest(context)

        when (decision.action) {
            KeepAlivePolicy.Action.IDLE -> {
                if (prefs.hasActiveSession) {
                    // Still in a room: keep the ladder alive.
                    schedule(context, KeepAlivePolicy.nextDelayMs(KeepAlivePolicy.Action.IDLE))
                } else {
                    cancel(context)
                }
            }

            KeepAlivePolicy.Action.NUDGE -> {
                // The engine is alive but quiet: ask it to publish a state.
                FocusSyncService.recover(context)
                schedule(context, KeepAlivePolicy.nextDelayMs(decision.action))
            }

            KeepAlivePolicy.Action.RESTART -> {
                val started = FocusSyncService.start(context)
                if (!started) {
                    // Background start restrictions (Android 12+): fall back to
                    // an expedited worker, which owns a short FGS-start
                    // allowance, and retry on the next tick.
                    SyncKeepAliveWorker.scheduleExpeditedRecovery(context)
                    Log.w(TAG, "Keep-alive restart blocked; queued expedited recovery")
                    schedule(context, KeepAlivePolicy.TICK_INTERVAL_MS)
                } else {
                    prefs.serviceRestartCount = prefs.serviceRestartCount + 1
                    prefs.lastStopReason = "resurrected:${decision.reason}"
                    schedule(context, KeepAlivePolicy.nextDelayMs(decision.action))
                }
            }
        }
    }

    /**
     * Answers a pending wake-up request.
     *
     * The request lives in Firestore, so it survives the death of this app.
     * The alarm picks it up within a minute, starts the engine again and buzzes
     * the phone, which is exactly what the partner asked for.
     */
    private suspend fun answerWakeRequest(context: Context) {
        val prefs = SyncPrefs(context)
        val roomCode = prefs.roomCode
        val uid = prefs.uid
        if (roomCode.isNullOrBlank() || uid.isNullOrBlank()) return
        if (prefs.signedOutAtMs > 0L) return
        val request = runCatching {
            FirestoreRoomClient().fetchWakeRequests(roomCode)
        }.getOrNull()?.firstOrNull { candidate ->
            WakePolicy.decide(
                fromUid = candidate.fromUid,
                targetUid = candidate.targetUid,
                requestAtMs = candidate.atMs,
                myUid = uid,
                lastHandledAtMs = prefs.lastWakeHandledAtMs,
                acknowledged = candidate.acknowledged,
            ).shouldWake
        } ?: return
        prefs.lastWakeHandledAtMs = request.atMs
        prefs.lastWakeFromUid = request.fromUid
        WakeNotifier.post(context, request.message)
        if (!FocusSyncService.start(context)) {
            // Android refused the background foreground-service start: the
            // expedited worker owns a short allowance, so queue it there.
            SyncKeepAliveWorker.scheduleExpeditedRecovery(context)
        }
        Log.i(TAG, "Answered a wake-up request from ${request.fromUid}")
    }

    /**
     * True when the given pid still exists. A pid that no longer exists is
     * proof that the process which owned the engine was killed.
     */
    private fun isProcessAlive(pid: Int): Boolean? {
        if (pid <= 0) return null
        return runCatching { java.io.File("/proc/$pid").exists() }.getOrNull()
    }

    companion object {
        private const val TAG = "KeepAlive"
        private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        const val ACTION_KEEP_ALIVE = "com.p7studio.pixora.ACTION_KEEP_ALIVE"
        private const val REQUEST_CODE = 8823
        private const val SHOW_REQUEST_CODE = 8824

        /**
         * Arms (or re-arms) the keep-alive ladder.
         *
         * In continuous mode the alarm is scheduled with `setAlarmClock`, the
         * strongest guarantee the platform offers:
         *
         *  - it needs **no permission** (`SCHEDULE_EXACT_ALARM` not required),
         *  - it is **not throttled by Doze** — a normal exact idle alarm is
         *    deferred to roughly one wakeup per 9 minutes in deep Doze, which
         *    would mean "the room comes back minutes late" after every OEM
         *    process kill,
         *  - it survives App Standby and battery saver.
         *
         * The price is one alarm icon in the status bar (and the next-alarm
         * slot). That is the trade the owner asked for: always-on reliability.
         */
        fun schedule(context: Context, delayMs: Long = KeepAlivePolicy.TICK_INTERVAL_MS) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val pending = pendingIntent(context)
            val triggerAt = SystemClock.elapsedRealtime() + delayMs.coerceAtLeast(10_000L)
            val liveMode = SyncPrefs(context).liveMode
            val exact = canScheduleExactAlarms(context)
            runCatching {
                when {
                    liveMode && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M ->
                        alarmManager.setAlarmClock(
                            AlarmManager.AlarmClockInfo(triggerAt, showPendingIntent(context)),
                            pending,
                        )
                    exact && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M ->
                        alarmManager.setExactAndAllowWhileIdle(
                            AlarmManager.ELAPSED_REALTIME_WAKEUP,
                            triggerAt,
                            pending,
                        )
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.M ->
                        alarmManager.setAndAllowWhileIdle(
                            AlarmManager.ELAPSED_REALTIME_WAKEUP,
                            triggerAt,
                            pending,
                        )
                    else ->
                        alarmManager.setExact(
                            AlarmManager.ELAPSED_REALTIME_WAKEUP,
                            triggerAt,
                            pending,
                        )
                }
            }.onFailure {
                Log.w(TAG, "Unable to schedule keep-alive alarm; falling back", it)
                // Last resort: a plain idle alarm. Still wakes the device.
                runCatching {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        alarmManager.setAndAllowWhileIdle(
                            AlarmManager.ELAPSED_REALTIME_WAKEUP,
                            triggerAt,
                            pending,
                        )
                    } else {
                        alarmManager.setExact(
                            AlarmManager.ELAPSED_REALTIME_WAKEUP,
                            triggerAt,
                            pending,
                        )
                    }
                }
            }
        }

        fun cancel(context: Context) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            runCatching { alarmManager.cancel(pendingIntent(context)) }
            // setAlarmClock also registers a "show" intent; cancelling the
            // broadcast is enough to release the alarm slot on every ROM.
        }

        fun canScheduleExactAlarms(context: Context): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
            return alarmManager.canScheduleExactAlarms()
        }

        private fun pendingIntent(context: Context): PendingIntent {
            val intent = Intent(context, KeepAliveReceiver::class.java).apply {
                action = ACTION_KEEP_ALIVE
            }
            return PendingIntent.getBroadcast(
                context,
                REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        /** Tapping the alarm icon opens the app (the alarm-clock "show" intent). */
        private fun showPendingIntent(context: Context): PendingIntent {
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent(context, KeepAliveReceiver::class.java)
            return PendingIntent.getActivity(
                context,
                SHOW_REQUEST_CODE,
                launch,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }
}
