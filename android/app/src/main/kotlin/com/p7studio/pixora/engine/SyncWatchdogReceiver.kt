package com.p7studio.pixora.engine

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.util.Log
import com.google.firebase.auth.FirebaseAuth

/**
 * Boot / package-replace / watchdog receiver.
 *
 * Boot recovery happens only when ALL of these hold: an active session exists,
 * consent was accepted, permissions are granted, the publisher/update/block
 * gates pass, and the device is unlocked. Otherwise alarms are cancelled.
 *
 * USER_PRESENT is deliberately NOT a manifest action (it is not an implicit
 * broadcast exemption); the service registers it dynamically while running.
 */
class SyncWatchdogReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        Log.d(TAG, "onReceive $action")

        when (action) {
            ACTION_WATCHDOG -> {
                if (!qualifiesForRecovery(context)) {
                    cancel(context)
                    return
                }
                SyncPrefs(context).let { prefs ->
                    if (prefs.hasActiveSession) FocusSyncService.recover(context)
                }
            }
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                if (!qualifiesForRecovery(context)) {
                    cancel(context)
                    return
                }
                val prefs = SyncPrefs(context)
                if (prefs.hasActiveSession) {
                    FocusSyncService.start(context)
                    SyncKeepAliveWorker.schedulePeriodic(context)
                    scheduleNext(context, 15_000L)
                }
            }
        }
    }

    private fun qualifiesForRecovery(context: Context): Boolean {
        val prefs = SyncPrefs(context)
        if (!prefs.hasActiveSession) return false
        if (FirebaseAuth.getInstance().currentUser == null) return false
        if (!PermissionHelper.hasUsageAccess(context)) return false
        val tracker = UsageTelemetryTracker(context)
        if (tracker.isDeviceLockedOrScreenOff()) return false
        if (prefs.blockedUid != null && prefs.blockedUid == prefs.uid) return false
        val release = ReleaseInfo(
            latestVersionCode = prefs.releaseLatestVersionCode,
            minSupportedVersionCode = prefs.releaseMinSupportedVersionCode,
            forceUpdate = prefs.releaseForceUpdate,
            databaseStopped = prefs.releaseDatabaseStopped,
            downloadUrl = prefs.releaseDownloadUrl,
        )
        if (!UpdateCheckerNative.isPublisher(prefs.uid) &&
            UpdateCheckerNative.isMandatory(com.p7studio.pixora.BuildConfig.VERSION_CODE, release)
        ) {
            return false
        }
        return true
    }

    companion object {
        private const val TAG = "SyncWatchdog"
        const val ACTION_WATCHDOG = "com.p7studio.pixora.ACTION_SYNC_WATCHDOG"
        private const val REQUEST_CODE = 4711
        private const val MIN_DELAY_MS = 30_000L

        fun scheduleNext(context: Context, delayMs: Long = MIN_DELAY_MS) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val intent = Intent(context, SyncWatchdogReceiver::class.java).apply { action = ACTION_WATCHDOG }
            val pending = PendingIntent.getBroadcast(
                context,
                REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val triggerAt = SystemClock.elapsedRealtime() + delayMs.coerceAtLeast(10_000L)
            runCatching {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    // Non-waking: this watchdog must never light up a sleeping device.
                    alarmManager.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME, triggerAt, pending)
                } else {
                    alarmManager.set(AlarmManager.ELAPSED_REALTIME, triggerAt, pending)
                }
            }
        }

        fun cancel(context: Context) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val intent = Intent(context, SyncWatchdogReceiver::class.java).apply { action = ACTION_WATCHDOG }
            val pending = PendingIntent.getBroadcast(
                context,
                REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            runCatching { alarmManager.cancel(pending) }
        }
    }
}
