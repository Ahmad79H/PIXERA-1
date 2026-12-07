package com.p7studio.pixora.engine

import android.content.Context
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import com.google.firebase.auth.FirebaseAuth
import java.util.concurrent.TimeUnit

/**
 * WorkManager recovery path.
 *
 * Hard rule (spec 9.1): the periodic worker must NOT start the foreground
 * service while the device is locked — it returns success and does nothing. An
 * expedited one-shot recovery runs only when unlocked.
 */
class SyncKeepAliveWorker(context: Context, params: WorkerParameters) : Worker(context, params) {

    override fun doWork(): Result {
        val prefs = SyncPrefs(applicationContext)
        if (!prefs.hasActiveSession) return Result.success()
        if (FirebaseAuth.getInstance().currentUser == null) return Result.success()

        val tracker = UsageTelemetryTracker(applicationContext)
        if (tracker.isDeviceLockedOrScreenOff()) {
            // Never spin up an FGS while the screen is off.
            if (inputData.getBoolean(KEY_LEAVE_JOB, false)) return runLeaveJob(prefs)
            return Result.success()
        }
        if (inputData.getBoolean(KEY_LEAVE_JOB, false)) return runLeaveJob(prefs)

        return if (FocusSyncService.recover(applicationContext)) {
            Result.success()
        } else {
            Result.retry()
        }
    }

    private fun runLeaveJob(prefs: SyncPrefs): Result {
        val roomCode = prefs.pendingLeaveRoomCode ?: return Result.success()
        val uid = prefs.uid ?: return Result.success()
        val client = FirestoreRoomClient()
        val result = kotlinx.coroutines.runBlocking { client.leaveRoom(roomCode, uid) }
        return if (result.isSuccess) {
            prefs.pendingLeaveRoomCode = null
            Result.success()
        } else {
            Result.retry()
        }
    }

    companion object {
        private const val PERIODIC_WORK = "pixora_sync_keepalive"
        private const val RECOVERY_WORK = "pixora_sync_recovery"
        private const val LEAVE_WORK = "pixora_room_leave"
        private const val KEY_LEAVE_JOB = "leave_job"

        fun schedulePeriodic(context: Context) {
            val request = PeriodicWorkRequestBuilder<SyncKeepAliveWorker>(15, TimeUnit.MINUTES)
                .setConstraints(
                    Constraints.Builder()
                        .setRequiredNetworkType(NetworkType.CONNECTED)
                        .build(),
                )
                .build()
            runCatching {
                WorkManager.getInstance(context)
                    .enqueueUniquePeriodicWork(PERIODIC_WORK, ExistingPeriodicWorkPolicy.KEEP, request)
            }
        }

        fun scheduleImmediateRecovery(context: Context) {
            val request = OneTimeWorkRequestBuilder<SyncKeepAliveWorker>()
                .setConstraints(
                    Constraints.Builder()
                        .setRequiredNetworkType(NetworkType.CONNECTED)
                        .build(),
                )
                .build()
            runCatching {
                WorkManager.getInstance(context)
                    .enqueueUniqueWork(RECOVERY_WORK, ExistingWorkPolicy.REPLACE, request)
            }
        }

        /** Durable leave job: deletes slots/control/room until it succeeds. */
        fun scheduleLeaveRetry(context: Context) {
            val data = androidx.work.Data.Builder().putBoolean(KEY_LEAVE_JOB, true).build()
            val request = OneTimeWorkRequestBuilder<SyncKeepAliveWorker>()
                .setInputData(data)
                .setConstraints(
                    Constraints.Builder()
                        .setRequiredNetworkType(NetworkType.CONNECTED)
                        .build(),
                )
                .build()
            runCatching {
                WorkManager.getInstance(context)
                    .enqueueUniqueWork(LEAVE_WORK, ExistingWorkPolicy.REPLACE, request)
            }
        }

        fun cancelAll(context: Context) {
            runCatching {
                val wm = WorkManager.getInstance(context)
                wm.cancelUniqueWork(PERIODIC_WORK)
                wm.cancelUniqueWork(RECOVERY_WORK)
            }
        }
    }
}
