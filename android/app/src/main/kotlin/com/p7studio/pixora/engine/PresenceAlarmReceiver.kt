package com.p7studio.pixora.engine

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import com.google.firebase.auth.FirebaseAuth
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/**
 * Wakes the device on a Doze-allowed alarm (`setAndAllowWhileIdle`) to write a
 * tiny presence ping while the phone is locked, then re-arms the ladder.
 *
 * This uses Doze-compatible inexact alarms; it is not an exact timing promise.
 * Normal alarms or WorkManager jobs may be deferred while the device sleeps.
 * Cancelled on unlock.
 */
class PresenceAlarmReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context?, intent: Intent?) {
        val appContext = context?.applicationContext ?: return
        if (intent?.action != ACTION_PRESENCE) return
        val pendingResult = goAsync()
        val wakeLock = runCatching {
            (appContext.getSystemService(Context.POWER_SERVICE) as? PowerManager)
                ?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Pixora:PresencePing")
                ?.apply {
                    setReferenceCounted(false)
                    acquire(WAKE_LOCK_MS)
                }
        }.getOrNull()

        CoroutineScope(Dispatchers.IO).launch {
            try {
                val prefs = SyncPrefs(appContext)
                val canPing = prefs.presencePingEnabled &&
                    prefs.hasActiveSession &&
                    prefs.syncEnabled &&
                    FirebaseAuth.getInstance().currentUser != null
                if (!canPing) {
                    cancel(appContext)
                    return@launch
                }
                val tracker = UsageTelemetryTracker(appContext)
                if (!tracker.isDeviceLockedOrScreenOff()) {
                    // Unlocked: the 6s engine owns the session again.
                    cancel(appContext)
                    return@launch
                }
                PresencePinger.ping(appContext)
                prefs.presenceAttempt = prefs.presenceAttempt + 1
                scheduleNext(appContext)
            } catch (t: Throwable) {
                Log.w(TAG, "Presence alarm error", t)
                runCatching { scheduleNext(appContext) }
            } finally {
                runCatching { wakeLock?.let { if (it.isHeld) it.release() } }
                pendingResult.finish()
            }
        }
    }

    companion object {
        private const val TAG = "PresencePing"
        const val ACTION_PRESENCE = "com.p7studio.pixora.ACTION_PRESENCE_PING"
        private const val REQUEST_CODE = 5521
        private const val WAKE_LOCK_MS = 10_000L
        private const val MIN_DELAY_MS = 60_000L

        /** Called on screen-off: restart the ladder. */
        fun scheduleForLock(context: Context) {
            val prefs = SyncPrefs(context)
            if (!prefs.presencePingEnabled || !prefs.hasActiveSession || !prefs.syncEnabled ||
                !UsageTelemetryTracker(context).isDeviceLockedOrScreenOff()
            ) {
                cancel(context)
                return
            }
            prefs.presenceAttempt = 0
            val charging = UsageTelemetryTracker(context).readBatteryStatus().isCharging
            schedule(context, PresencePinger.nextDelayMs(0, charging))
        }

        fun scheduleNext(context: Context) {
            val prefs = SyncPrefs(context)
            if (!prefs.presencePingEnabled || !prefs.hasActiveSession || !prefs.syncEnabled) {
                cancel(context)
                return
            }
            val tracker = UsageTelemetryTracker(context)
            if (!tracker.isDeviceLockedOrScreenOff()) {
                cancel(context)
                return
            }
            schedule(
                context,
                PresencePinger.nextDelayMs(
                    prefs.presenceAttempt,
                    tracker.readBatteryStatus().isCharging,
                ),
            )
        }

        /** Re-arms the ladder after a process death (keep-alive worker). */
        fun ensureScheduled(context: Context) {
            if (!SyncPrefs(context).presencePingEnabled) return
            scheduleNext(context)
        }

        fun cancel(context: Context) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            if (alarmManager != null) {
                runCatching { alarmManager.cancel(pendingIntent(context)) }
            }
            SyncPrefs(context).presenceAttempt = 0
        }

        private fun schedule(context: Context, delayMs: Long) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val triggerAt = SystemClock.elapsedRealtime() + delayMs.coerceAtLeast(MIN_DELAY_MS)
            runCatching {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.ELAPSED_REALTIME_WAKEUP,
                    triggerAt,
                    pendingIntent(context),
                )
            }
        }

        private fun pendingIntent(context: Context): PendingIntent {
            val intent = Intent(context, PresenceAlarmReceiver::class.java).apply {
                action = ACTION_PRESENCE
            }
            return PendingIntent.getBroadcast(
                context,
                REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }
}
