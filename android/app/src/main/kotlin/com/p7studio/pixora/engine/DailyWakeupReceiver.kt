package com.p7studio.pixora.engine

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log

/**
 * Four scheduled wake-ups a day: 00:00, 06:00, 12:00 and 18:00 local time.
 *
 * Why: an OEM battery manager can freeze the app for hours even with the
 * battery exemption granted, and a frozen engine publishes nothing, so the
 * partner sees a stale card. These alarms are owned by the system, so they
 * survive the process being killed, and they give the engine a guaranteed
 * "come back to life" moment four times a day.
 *
 * The receiver only wakes the engine — it never starts an activity. Android 10+
 * forbids launching UI from the background, and a silent engine restart is both
 * allowed and enough.
 *
 * Scheduling:
 *  * `setExactAndAllowWhileIdle` when the exact-alarm permission is granted,
 *  * `setAlarmClock` otherwise — the strongest guarantee the platform offers
 *    without any permission (not throttled by Doze, survives App Standby).
 */
class DailyWakeupReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context?, intent: Intent?) {
        val appContext = context?.applicationContext ?: return
        val action = intent?.action ?: return
        val pendingResult = goAsync()
        try {
            when (action) {
                ACTION_DAILY_WAKEUP -> {
                    val prefs = SyncPrefs(appContext)
                    prefs.lastDailyWakeupAtMs = System.currentTimeMillis()
                    // Only a live room is worth waking the engine for.
                    if (prefs.hasActiveSession && prefs.signedOutAtMs == 0L) {
                        val recovered = FocusSyncService.recover(appContext)
                        if (!recovered) {
                            FocusSyncService.start(appContext)
                        }
                    }
                    // Re-arm the four windows for the next day.
                    scheduleAll(appContext)
                }
                Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                    // A reboot wipes every alarm: rebuild the daily windows.
                    scheduleAll(appContext)
                }
                else -> return
            }
        } catch (t: Throwable) {
            Log.w(TAG, "Daily wake-up failed", t)
        } finally {
            runCatching { pendingResult.finish() }
        }
    }

    companion object {
        private const val TAG = "DailyWakeup"
        const val ACTION_DAILY_WAKEUP = "com.p7studio.pixora.ACTION_DAILY_WAKEUP"
        private const val REQUEST_CODE = 8831
        private const val SHOW_REQUEST_CODE = 8832

        /** The four daily windows (local wall-clock hours). */
        val HOURS: IntArray get() = DailySchedule.HOURS

        /** Arms (or re-arms) the four daily windows. */
        fun scheduleAll(context: Context) {
            val appContext = context.applicationContext
            if (!SyncPrefs(appContext).dailyWakeupEnabled) return
            for (hour in HOURS) {
                schedule(appContext, hour)
            }
        }

        /** Removes the four daily windows. */
        fun cancelAll(context: Context) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            for (hour in HOURS) {
                runCatching { alarmManager.cancel(pendingIntent(context, hour)) }
            }
        }

        /** Arms a single window. */
        fun schedule(context: Context, hour: Int) {
            val appContext = context.applicationContext
            val alarmManager = appContext.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val triggerAt = nextTriggerAt(hour)
            val pending = pendingIntent(appContext, hour)
            val exactAllowed = KeepAliveReceiver.canScheduleExactAlarms(appContext)
            runCatching {
                when {
                    exactAllowed && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M ->
                        alarmManager.setExactAndAllowWhileIdle(
                            AlarmManager.RTC_WAKEUP,
                            triggerAt,
                            pending,
                        )
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.M ->
                        // No exact-alarm permission: setAlarmClock still fires
                        // exactly on time and is not throttled by Doze.
                        alarmManager.setAlarmClock(
                            AlarmManager.AlarmClockInfo(triggerAt, showPendingIntent(appContext)),
                            pending,
                        )
                    else ->
                        alarmManager.setExact(AlarmManager.RTC_WAKEUP, triggerAt, pending)
                }
            }.onFailure {
                Log.w(TAG, "Unable to schedule daily wake-up; falling back", it)
                runCatching {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pending)
                    } else {
                        alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAt, pending)
                    }
                }
            }
        }

        /** The next wall-clock occurrence of [hour]. */
        fun nextTriggerAt(hour: Int, now: Long = System.currentTimeMillis()): Long =
            DailySchedule.nextTriggerAt(hour, now)

        /** The earliest of the four windows — the next wake-up. */
        fun nextWakeupAt(now: Long = System.currentTimeMillis()): Long =
            DailySchedule.nextWakeupAt(now)

        private fun pendingIntent(context: Context, hour: Int): PendingIntent {
            val intent = Intent(context, DailyWakeupReceiver::class.java).apply {
                action = ACTION_DAILY_WAKEUP
                putExtra(EXTRA_HOUR, hour)
            }
            return PendingIntent.getBroadcast(
                context,
                REQUEST_CODE + hour,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        /** Tapping the alarm icon opens the app. */
        private fun showPendingIntent(context: Context): PendingIntent {
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent(context, DailyWakeupReceiver::class.java)
            return PendingIntent.getActivity(
                context,
                SHOW_REQUEST_CODE,
                launch,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        const val EXTRA_HOUR = "hour"
    }
}
