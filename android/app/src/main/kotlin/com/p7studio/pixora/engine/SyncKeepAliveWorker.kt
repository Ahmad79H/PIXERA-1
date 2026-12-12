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

        // The leave job must run even though handleStop() clears the session
        // right after queueing it. It therefore never consults hasActiveSession,
        // roomCode or uid -- those are gone by design. Gating it on them made the
        // worker report success while the room was never left.
        if (inputData.getBoolean(KEY_LEAVE_JOB, false)) return runLeaveJob(prefs)

        if (!prefs.hasActiveSession) return Result.success()
        if (prefs.signedOutAtMs > 0L) return Result.success()
        if (FirebaseAuth.getInstance().currentUser == null) {
            // A freshly started process can briefly have no restored session.
            // Retrying is correct; giving up here is what used to leave a room
            // permanently "syncing" with no engine behind it.
            return Result.retry()
        }
        // The alarm ladder is the durable recovery path: keep it armed.
        KeepAliveReceiver.schedule(applicationContext)

        val tracker = UsageTelemetryTracker(applicationContext)
        if (tracker.isDeviceLockedOrScreenOff() && !prefs.liveMode) {
            // Never spin up an FGS while the screen is off. Re-arm the slow
            // presence ladder instead (it may have been lost with the process).
            PresenceAlarmReceiver.ensureScheduled(applicationContext)
            return Result.success()
        }

        // Swipe-kill on OEM ROMs can put the app into the background-start
        // restricted state. A direct startForegroundService call then throws;
        // an EXPEDITED worker owns a short FGS-start allowance, so retry
        // through it once before falling back to normal backoff.
        return if (FocusSyncService.recover(applicationContext)) {
            Result.success()
        } else if (!expeditedRetryQueued) {
            runCatching { scheduleExpeditedRecovery(applicationContext) }
            Result.retry()
        } else {
            Result.retry()
        }
    }

    private val expeditedRetryQueued: Boolean
        get() = inputData.getBoolean(KEY_EXPEDITED_RETRY, false)

    private fun runLeaveJob(prefs: SyncPrefs): Result {
        // roomCode/uid come from the work input, with the prefs as a fallback,
        // so a queued leave survives the session being cleared.
        val roomCode = inputData.getString(KEY_LEAVE_ROOM)
            ?: prefs.pendingLeaveRoomCode
            ?: return Result.success()
        val authUid = FirebaseAuth.getInstance().currentUser?.uid
        val uid = inputData.getString(KEY_LEAVE_UID) ?: prefs.uid ?: authUid
            ?: return Result.success()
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
        private const val KEY_LEAVE_ROOM = "leave_room_code"
        private const val KEY_LEAVE_UID = "leave_uid"
        private const val KEY_EXPEDITED_RETRY = "expedited_retry"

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

        /**
         * Expedited recovery: WorkManager grants a short foreground-service
         * start allowance to expedited workers even when the app is in the
         * background-start restricted state (the silent swipe-kill failure).
         * The expedited flag is dropped under Doze/quota, so the normal
         * recovery ladder above still runs as the fallback.
         */
        fun scheduleExpeditedRecovery(context: Context) {
            val request = OneTimeWorkRequestBuilder<SyncKeepAliveWorker>()
                .setInputData(
                    androidx.work.Data.Builder()
                        .putBoolean(KEY_EXPEDITED_RETRY, true)
                        .build(),
                )
                .setExpedited(androidx.work.OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
                .build()
            runCatching {
                WorkManager.getInstance(context)
                    .enqueueUniqueWork(RECOVERY_WORK, ExistingWorkPolicy.REPLACE, request)
            }
        }

        /** Durable leave job: deletes slots/control/room until it succeeds. */
        fun scheduleLeaveRetry(
            context: Context,
            roomCode: String? = null,
            uid: String? = null,
        ) {
            val builder = androidx.work.Data.Builder().putBoolean(KEY_LEAVE_JOB, true)
            if (!roomCode.isNullOrBlank()) builder.putString(KEY_LEAVE_ROOM, roomCode)
            if (!uid.isNullOrBlank()) builder.putString(KEY_LEAVE_UID, uid)
            val request = OneTimeWorkRequestBuilder<SyncKeepAliveWorker>()
                .setInputData(builder.build())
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
                // LEAVE_WORK is deliberately NOT cancelled: a disconnect must
                // still delete the room from Firestore even if the service stops.
            }
        }
    }
}
