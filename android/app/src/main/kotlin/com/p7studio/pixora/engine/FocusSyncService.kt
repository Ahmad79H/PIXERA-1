package com.p7studio.pixora.engine

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.google.firebase.auth.FirebaseAuth
import com.p7studio.pixora.BuildConfig
import com.p7studio.pixora.MainActivity
import com.p7studio.pixora.R
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Foreground service that samples usage telemetry and publishes the encrypted
 * live/usage slots of the Focus Room.
 *
 * Mandatory behaviours implemented here:
 *  1. startForeground() immediately on every start/recover intent
 *  2. 6s sampling while unlocked, 6s live heartbeat, 30s usage heartbeat
 *  3. screen off → cancel cadence/watchdog/alarm, one final flush, no writes
 *     (call polling every 5s only while a call is active)
 *  4. unlock → immediate resume, 24h snapshot regenerated, push then cadence
 *  5. syncEnabled is never forced to true on unlock
 *  6. connectivity gate before every write (latest-state-wins, one flush on
 *     reconnect — never a queue of stale ticks)
 *  7. single-flight publisher mutex
 *  8. auth gate: signing out stops the service
 *  9. stop via stopService(), never ACTION_STOP
 * 10. WorkManager/boot recovery never starts the FGS while locked
 */
class FocusSyncService : Service() {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val stateMutex = Mutex()
    private val publishMutex = Mutex()

    private lateinit var prefs: SyncPrefs
    private lateinit var client: FirestoreRoomClient
    private lateinit var tracker: UsageTelemetryTracker

    private var machine = SyncCadenceStateMachine()
    private var activeRoomCode: String? = null
    private var activePassword: String? = null
    private var memberUids: List<String> = emptyList()

    private var cadenceJob: Job? = null
    private var unlockRecheckJob: Job? = null
    private var callMonitorJob: Job? = null
    private var roomObserverJob: Job? = null
    private var controlObserverJob: Job? = null
    private var releaseObserverJob: Job? = null
    private var blockObserverJob: Job? = null
    private var wakeObserverJob: Job? = null
    private var watchdogJob: Job? = null
    private var connectivityJob: Job? = null
    private var authObserverJob: Job? = null
    private var selfTickJob: Job? = null
    @Volatile private var lastLockReconcileAtMs: Long = 0L

    private var screenReceiverRegistered = false
    private var audioManager: AudioManager? = null
    private var audioModeListener: AudioManager.OnModeChangedListener? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var holdWakeLock: PowerManager.WakeLock? = null
    private var holdWakeLockAcquiredAtMs: Long = 0L
    private var connectivityManager: ConnectivityManager? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var authGraceJob: Job? = null

    @Volatile private var lockEpoch: Long = 0L
    @Volatile private var consecutiveFailures: Int = 0
    @Volatile private var pendingUnlockFlush: Boolean = false
    @Volatile private var lastPushCompletedAtMs: Long = 0L
    @Volatile private var explicitlyStopped: Boolean = false
    @Volatile private var initialized: Boolean = false
    @Volatile private var pendingPush: PreparedPush? = null
    @Volatile private var pendingControlWrite: Boolean = false

    private val screenStateReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val action = intent?.action ?: return
            val now = System.currentTimeMillis()
            when (action) {
                Intent.ACTION_SCREEN_OFF -> handleScreenOff(now)
                Intent.ACTION_USER_PRESENT, Intent.ACTION_USER_UNLOCKED -> handleUnlock(now)
                Intent.ACTION_SCREEN_ON -> {
                    if (!tracker.isDeviceLockedOrScreenOff()) {
                        handleUnlock(now)
                    } else {
                        scheduleUnlockRecheck()
                    }
                }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        prefs = SyncPrefs(applicationContext)
        // The keep-alive alarm compares this pid with /proc to tell a dead
        // process apart from a process that is merely asleep in Doze.
        prefs.servicePid = android.os.Process.myPid()
        client = FirestoreRoomClient()
        tracker = UsageTelemetryTracker(applicationContext)
        audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        connectivityManager = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        wakeLock = runCatching {
            (getSystemService(Context.POWER_SERVICE) as? PowerManager)
                ?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Pixora:FocusSyncTick")
                ?.apply { setReferenceCounted(false) }
        }.getOrNull()
        // Continuous-mode hold: while a room session is live this wake lock
        // keeps the CPU out of Doze so the cadence survives a locked screen for
        // days instead of being frozen by the kernel.
        holdWakeLock = runCatching {
            (getSystemService(Context.POWER_SERVICE) as? PowerManager)
                ?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Pixora:FocusSyncHold")
                ?.apply { setReferenceCounted(false) }
        }.getOrNull()
        // Arm the four daily wake-ups (00:00 / 06:00 / 12:00 / 18:00): an OEM
        // battery manager can freeze the engine for hours, and these alarms
        // give it a guaranteed moment to come back to life.
        DailyWakeupReceiver.scheduleAll(applicationContext)
        ensureChannel()
        registerScreenReceiver()
        registerAudioModeListener()
        registerConnectivityCallback()
        observeAuthState()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Fix #1: foreground promotion happens before anything else.
        startDiscreetForeground()
        // Mirror the authoritative persistent room binding into the status
        // snapshot: after a process kill the bridge is fresh, but the session
        // survives in prefs. Dart compares this with its own session to decide
        // recover vs rebind (swipe-kill stale-room fix).
        SyncStatusBridge.update(roomCode = prefs.roomCode.orEmpty())

        when (intent?.action) {
            ACTION_RECOVER_SYNC -> {
                explicitlyStopped = false
                if (initialized) {
                    scope.launch { recoverIfStale() }
                    return START_STICKY
                }
            }
            ACTION_CHECK_UNLOCK -> {
                if (initialized) {
                    handleUnlock(System.currentTimeMillis())
                    return START_STICKY
                }
            }
            ACTION_PUBLISH_NOW -> {
                if (initialized) {
                    scope.launch { publishNow() }
                    return START_STICKY
                }
            }
            ACTION_SYNC_TOGGLE -> {
                val enabled = intent.getBooleanExtra(EXTRA_SYNC_ENABLED, true)
                if (initialized) {
                    scope.launch { applySyncToggle(enabled, fromControl = false) }
                    return START_STICKY
                }
            }
        }

        // Fix #18: idempotent start. Repeated starts only refresh configuration.
        if (initialized) {
            scope.launch { refreshConfiguration() }
            return START_STICKY
        }

        scope.launch { initialize() }
        return START_STICKY
    }

    // ------------------------------------------------------------- lifecycle

    private suspend fun initialize() {
        if (explicitlyStopped) return
        if (!PermissionHelper.hasUsageAccess(applicationContext) && !prefs.hasActiveSession) {
            stopAndTeardown()
            return
        }
        if (!gatesPass()) {
            stopAndTeardown()
            return
        }

        val session = readSession() ?: run {
            stopAndTeardown()
            return
        }

        val initialPush = stateMutex.withLock {
            if (initialized) return@withLock null
            val roomCode = session.first
            val password = session.second
            val uid = prefs.uid ?: FirebaseAuth.getInstance().currentUser?.uid

            activeRoomCode = roomCode
            activePassword = password
            memberUids = listOfNotNull(uid)
            machine = SyncCadenceStateMachine(loadCachedHistory())
            initialized = true
            explicitlyStopped = false

            val now = System.currentTimeMillis()
            refreshDeviceStats(now)
            val inCall = tracker.isDeviceInCall()
            machine.setSyncEnabled(prefs.syncEnabled, now)

            if (tracker.isDeviceLockedOrScreenOff()) {
                machine.onScreenOff(now, isInCall = inCall)
                prefs.lastScreenTime24hMs = machine.screenTime24hMs
                SyncWatchdogReceiver.cancel(applicationContext)
                PresenceAlarmReceiver.scheduleForLock(applicationContext)
                if (inCall || Build.VERSION.SDK_INT < Build.VERSION_CODES.S) startCallMonitor(burstCheck = !inCall)
                if (tracker.isScreenInteractive()) scheduleUnlockRecheck()
                publishStatus(now)
                if (prefs.liveMode) {
                    // Continuous mode keeps the cadence alive even though the
                    // screen is off: the partner still sees a live heartbeat.
                    startCadenceLoop()
                    startWatchdogLoop()
                }
                preparePush(machine.buildLivePayload(now, PermissionHelper.hasUsageAccess(applicationContext)), PublishPlan(true, true))
            } else {
                pendingUnlockFlush = true
                machine.onDeviceUnlocked(now, inCall)
                startWatchdogLoop()
                SyncWatchdogReceiver.scheduleNext(applicationContext)
                val prepared = sampleAndPrepare(forcePush = true, trustUnlocked = true)
                startCadenceLoop()
                prepared
            }
        }

        if (initialized) startSelfTickLoop()
        ensureHoldWakeLock()
        publishHeartbeat(System.currentTimeMillis())
        // The out-of-process alarm is armed for the whole session: it is the
        // only thing that can bring the engine back after an OEM process kill.
        KeepAliveReceiver.schedule(applicationContext)

        // Observers must be started regardless of lock state.
        prefs.uid?.let { uid ->
            observeRoom(activeRoomCode ?: return@let, uid)
            observeSelfControl(activeRoomCode ?: return@let, uid)
            observeWakeGate(activeRoomCode ?: return@let, uid)
            observeReleaseGate()
            observeBlockGate(uid)
        }
        SyncKeepAliveWorker.schedulePeriodic(applicationContext)

        if (initialPush != null) executePreparedPush(initialPush)
        flushPendingLeaveIfNeeded()
    }

    /** Fix #18: only configuration is refreshed, no re-initialization. */
    private suspend fun refreshConfiguration() {
        val session = readSession() ?: return
        activeRoomCode = session.first
        activePassword = session.second
        prefs.uid?.let { uid ->
            if (uid !in memberUids) memberUids = memberUids + uid
        }
    }

    private fun readSession(): Pair<String, String>? {
        val code = prefs.roomCode
        val password = prefs.password
        if (code.isNullOrBlank() || password.isNullOrBlank()) return null
        if (!prefs.consentAccepted) return null
        return code to password
    }

    private fun loadCachedHistory(): List<RecentAppUsage> {
        val cached = prefs.cachedUsageJson ?: return emptyList()
        return runCatching {
            // Reuse the native decoder surface: only packages/labels are needed.
            CachedUsageCodec.decode(cached)
        }.getOrDefault(emptyList())
    }

    private fun saveCachedHistory(entries: List<RecentAppUsage>, updatedAtMs: Long, screenTime: Long, apps24h: List<RecentAppUsage>) {
        runCatching {
            prefs.cachedUsageJson = FolioCrypto.encodeUsageHistory(entries, updatedAtMs, screenTime, apps24h)
        }
    }

    private suspend fun gatesPass(): Boolean {
        val uid = prefs.uid
        if (!UpdateCheckerNative.isPublisher(uid)) {
            val cachedBlocked = prefs.blockedUid
            if (uid != null && cachedBlocked == uid) return false
            if (UpdateCheckerNative.isMandatory(BuildConfig.VERSION_CODE, cachedRelease())) return false
        }
        return true
    }

    private fun cachedRelease(): ReleaseInfo = ReleaseInfo(
        latestVersionCode = prefs.releaseLatestVersionCode,
        minSupportedVersionCode = prefs.releaseMinSupportedVersionCode,
        forceUpdate = prefs.releaseForceUpdate,
        databaseStopped = prefs.releaseDatabaseStopped,
        downloadUrl = prefs.releaseDownloadUrl,
    )

    // ----------------------------------------------------------- screen state

    private fun handleScreenOff(now: Long) {
        val epoch = ++lockEpoch
        pendingUnlockFlush = false
        unlockRecheckJob?.cancel(); unlockRecheckJob = null
        val liveMode = prefs.liveMode
        if (!liveMode) {
            // Battery friendly mode: the cadence sleeps until the unlock.
            cadenceJob?.cancel(); cadenceJob = null
            watchdogJob?.cancel(); watchdogJob = null
            SyncWatchdogReceiver.cancel(applicationContext)
            PresenceAlarmReceiver.scheduleForLock(applicationContext)
        }

        scope.launch {
            withContext(NonCancellable) {
                val prepared = stateMutex.withLock {
                    if (lockEpoch != epoch) return@withLock null
                    refreshDeviceStats(now)
                    if (lockEpoch != epoch) return@withLock null
                    val inCall = tracker.isDeviceInCall()
                    val payload = machine.onScreenOff(now, inCall)
                    prefs.lastScreenTime24hMs = machine.screenTime24hMs
                    publishStatus(now)
                    if (!liveMode && (inCall || Build.VERSION.SDK_INT < Build.VERSION_CODES.S)) {
                        startCallMonitor(burstCheck = !inCall)
                    }
                    preparePush(payload, PublishPlan(writeLive = true, writeUsage = true))
                }
                if (prepared != null) executePreparedPush(prepared)
            }
        }
    }

    /** Fix #4/#5/#6: resume immediately, never force-enable sync. */
    private fun handleUnlock(now: Long) {
        if (!initialized) return
        val epoch = ++lockEpoch
        unlockRecheckJob?.cancel(); unlockRecheckJob = null
        callMonitorJob?.cancel(); callMonitorJob = null
        consecutiveFailures = 0
        pendingUnlockFlush = true
        PresenceAlarmReceiver.cancel(applicationContext)

        scope.launch {
            val first = stateMutex.withLock {
                if (lockEpoch != epoch) return@withLock null
                // A screen-off can land right after unlock; never sample an
                // unlocked foreground for a device that is already locked again.
                if (tracker.isDeviceLockedOrScreenOff()) return@withLock null
                val at = System.currentTimeMillis()
                refreshDeviceStats(at)
                machine.onDeviceUnlocked(at, tracker.isDeviceInCall())
                publishStatus(at)
                val prepared = sampleAndPrepare(forcePush = true, trustUnlocked = true)
                if (machine.shouldRunPeriodicLoop()) {
                    startCadenceLoop()
                    startWatchdogLoop()
                    SyncWatchdogReceiver.scheduleNext(applicationContext)
                    SyncKeepAliveWorker.schedulePeriodic(applicationContext)
                }
                prepared
            }
            if (first != null) executePreparedPush(first)

            // A short follow-up catches the app that becomes foreground right
            // after the keyguard is dismissed.
            delay(900L)
            if (lockEpoch != epoch || tracker.isDeviceLockedOrScreenOff()) return@launch
            val followUp = stateMutex.withLock {
                if (lockEpoch == epoch && machine.shouldRunPeriodicLoop()) {
                    sampleAndPrepare(forcePush = pendingUnlockFlush, trustUnlocked = false)
                } else {
                    null
                }
            }
            if (followUp != null) executePreparedPush(followUp)
        }
    }

    private fun scheduleUnlockRecheck() {
        unlockRecheckJob?.cancel()
        unlockRecheckJob = scope.launch {
            // Bounded poll: the keyguard can be dismissed late (swipe-only lock)
            // without any broadcast reaching the service. Keep checking for a
            // minute while the screen is interactive. The 5s self-tick loop is
            // the second safety net after that.
            repeat(40) {
                delay(1_500L)
                if (!isActive || !machine.isScreenLocked) return@launch
                if (!tracker.isScreenInteractive()) return@launch
                if (!tracker.isDeviceLockedOrScreenOff()) {
                    handleUnlock(System.currentTimeMillis())
                    return@launch
                }
            }
        }
    }

    private fun startCallMonitor(burstCheck: Boolean) {
        callMonitorJob?.cancel()
        callMonitorJob = scope.launch {
            var checks = 0
            while (isActive && machine.isScreenLocked && activeRoomCode != null) {
                val keepPolling = machine.isInCall ||
                    (burstCheck && Build.VERSION.SDK_INT < Build.VERSION_CODES.S && checks < 3)
                if (!keepPolling) break
                // Fix #3: 5s polling only during an active call.
                delay(if (machine.isInCall) 5_000L else 2_000L)
                checks++
                if (!isActive || !machine.isScreenLocked) break
                if (tracker.isDeviceInCall() != machine.isInCall) handleCallChange()
            }
        }
    }

    private fun handleCallChange() {
        if (activeRoomCode == null) return
        scope.launch {
            val prepared = stateMutex.withLock {
                val now = System.currentTimeMillis()
                val inCallNow = tracker.isDeviceInCall()
                if (!machine.updateCallState(inCallNow, now)) return@withLock null
                refreshDeviceStats(now)
                publishStatus(now)
                val payload = machine.buildLivePayload(now, PermissionHelper.hasUsageAccess(applicationContext))
                val prep = preparePush(payload, PublishPlan(writeLive = true, writeUsage = false))
                if (machine.isScreenLocked && machine.isInCall) startCallMonitor(burstCheck = false)
                prep
            }
            if (prepared != null) executePreparedPush(prepared)
        }
    }

    private suspend fun applySyncToggle(enabled: Boolean, fromControl: Boolean) {
        val prepared = stateMutex.withLock {
            val now = System.currentTimeMillis()
            refreshDeviceStats(now)
            prefs.syncEnabled = enabled
            val payload = machine.setSyncEnabled(enabled, now)
            publishStatus(now)
            val prep = preparePush(payload, PublishPlan(writeLive = true, writeUsage = true))
            if (machine.shouldRunPeriodicLoop()) {
                startCadenceLoop()
                startWatchdogLoop()
                SyncWatchdogReceiver.scheduleNext(applicationContext)
            } else {
                cadenceJob?.cancel(); cadenceJob = null
                watchdogJob?.cancel(); watchdogJob = null
                SyncWatchdogReceiver.cancel(applicationContext)
            }
            if (!fromControl) pendingControlWrite = true
            prep
        }
        if (prepared != null) executePreparedPush(prepared)
        if (pendingControlWrite) {
            val room = activeRoomCode
            val uid = prefs.uid
            if (room != null && uid != null) {
                withTimeoutOrNull(8_000L) {
                    client.setMemberSyncControl(room, uid, memberUids, uid, enabled)
                }
                pendingControlWrite = false
            }
        }
    }

    // --------------------------------------------------------------- cadence

    private fun startCadenceLoop() {
        if (cadenceJob?.isActive == true) return
        cadenceJob = scope.launch {
            var lastTickAt = System.currentTimeMillis()
            while (isActive && !explicitlyStopped) {
                val locked = tracker.isDeviceLockedOrScreenOff()
                val liveMode = prefs.liveMode

                if (!machine.isSyncEnabled) {
                    // Paused by the user or by the partner: stay alive, write
                    // nothing, and keep the heartbeat fresh for the keep-alive
                    // alarm so the engine can be judged alive.
                    publishHeartbeat(System.currentTimeMillis())
                    delay(PAUSED_TICK_MS)
                    continue
                }

                if (!liveMode && locked) {
                    // Legacy zero-wakeup behaviour: a locked screen ends the
                    // cadence and only the slow presence beacon remains.
                    val prepared = stateMutex.withLock {
                        val now = System.currentTimeMillis()
                        refreshDeviceStats(now)
                        val payload = machine.onScreenOff(now, tracker.isDeviceInCall())
                        prefs.lastScreenTime24hMs = machine.screenTime24hMs
                        publishStatus(now)
                        startCallMonitor(burstCheck = true)
                        SyncWatchdogReceiver.cancel(applicationContext)
                        PresenceAlarmReceiver.scheduleForLock(applicationContext)
                        preparePush(payload, PublishPlan(true, true))
                    }
                    if (prepared != null) executePreparedPush(prepared)
                    break
                }

                val jitter = (kotlin.random.Random.nextDouble() * 2.0) - 1.0
                val base = SyncCadenceStateMachine.computeRetryDelayMs(consecutiveFailures, jitter)
                val target = when {
                    locked -> LOCKED_CADENCE_MS
                    pendingUnlockFlush && consecutiveFailures <= 4 -> minOf(base, 1_500L)
                    else -> base
                }
                val elapsed = (System.currentTimeMillis() - lastTickAt).coerceAtLeast(0L)
                val wait = if (consecutiveFailures == 0) (target - elapsed).coerceIn(1_000L, target) else target
                delay(wait)
                if (!isActive) break
                lastTickAt = System.currentTimeMillis()

                try {
                    val prepared = stateMutex.withLock {
                        val now = System.currentTimeMillis()
                        val lockedNow = tracker.isDeviceLockedOrScreenOff()
                        if (lockedNow) {
                            // Continuous mode keeps publishing while locked:
                            // the partner still sees "Locked · just now" and
                            // the 24h snapshot keeps advancing.
                            refreshDeviceStats(now)
                            machine.onScreenOff(now, tracker.isDeviceInCall())
                            prefs.lastScreenTime24hMs = machine.screenTime24hMs
                            publishStatus(now)
                            preparePush(
                                machine.buildLivePayload(now, PermissionHelper.hasUsageAccess(applicationContext)),
                                PublishPlan(writeLive = true, writeUsage = false),
                            )
                        } else {
                            if (!machine.shouldRunPeriodicLoop()) {
                                machine.onDeviceUnlocked(now, tracker.isDeviceInCall())
                            }
                            sampleAndPrepare(forcePush = pendingUnlockFlush, trustUnlocked = false)
                        }
                    }
                    if (prepared != null) executePreparedPush(prepared)
                } catch (e: CancellationException) {
                    throw e
                } catch (t: Throwable) {
                    Log.w(TAG, "Cadence tick error; continuing", t)
                }
            }
        }
    }

    private fun startWatchdogLoop() {
        if (watchdogJob?.isActive == true) return
        watchdogJob = scope.launch {
            while (isActive && !explicitlyStopped && machine.isSyncEnabled) {
                delay(WATCHDOG_INTERVAL_MS)
                if (!isActive || explicitlyStopped || activeRoomCode == null) break
                // In continuous mode the watchdog also runs while locked: it is
                // the safety net for a stalled Firestore listener.
                if (machine.isScreenLocked && !prefs.liveMode) break
                runCatching { recoverIfStale() }
            }
        }
    }

    /** Fix #14: stale threshold = 3 × live heartbeat, minimum 30s. One mechanism. */
    private suspend fun recoverIfStale() {
        if (explicitlyStopped || activeRoomCode == null) return
        if (!gatesPass()) {
            stopAndTeardown()
            return
        }
        val now = System.currentTimeMillis()
        val locked = tracker.isDeviceLockedOrScreenOff()
        val staleMs = lastPushCompletedAtMs == 0L || (now - lastPushCompletedAtMs) >= STALE_THRESHOLD_MS
        if (locked) {
            if (!prefs.liveMode) {
                SyncWatchdogReceiver.cancel(applicationContext)
            }
            if (machine.isSyncing() && staleMs) {
                val prepared = stateMutex.withLock {
                    preparePush(machine.buildLivePayload(now, PermissionHelper.hasUsageAccess(applicationContext)), PublishPlan(true, true))
                }
                if (prepared != null) executePreparedPush(prepared)
            }
            return
        }
        if (staleMs || cadenceJob?.isActive != true) {
            val prepared = stateMutex.withLock {
                if (!machine.shouldRunPeriodicLoop()) machine.onDeviceUnlocked(now, tracker.isDeviceInCall())
                val prep = sampleAndPrepare(forcePush = true, trustUnlocked = true)
                startCadenceLoop()
                prep
            }
            if (prepared != null) executePreparedPush(prepared)
        }
    }

    /** Pushes the current state to Firestore without waiting for the cadence. */
    private suspend fun publishNow() {
        val prepared = stateMutex.withLock {
            sampleAndPrepare(forcePush = true, trustUnlocked = false)
        }
        if (prepared != null) executePreparedPush(prepared)
    }

    private suspend fun sampleAndPrepare(forcePush: Boolean, trustUnlocked: Boolean = false): PreparedPush? {
        val now = System.currentTimeMillis()
        refreshDeviceStats(now)
        val sample = tracker.sampleCurrentForeground(now, assumeUnlocked = trustUnlocked)

        if (sample.isScreenLocked) {
            val payload = machine.onScreenOff(now, sample.isInCall)
            publishStatus(now)
            if (!prefs.liveMode) {
                if (sample.isInCall || Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
                    startCallMonitor(burstCheck = !sample.isInCall)
                }
                cadenceJob?.cancel(); cadenceJob = null
                watchdogJob?.cancel(); watchdogJob = null
                SyncWatchdogReceiver.cancel(applicationContext)
            }
            return preparePush(payload, PublishPlan(true, true))
        }

        machine.updateCallState(sample.isInCall, now)
        val switched = machine.onForegroundAppSample(
            packageName = sample.packageName,
            appLabel = sample.appLabel,
            eventOpenedAtMs = sample.appOpenedAtMs,
            nowMs = now,
            hasUsagePermission = sample.hasUsagePermission,
        )
        publishStatus(now)

        val plan = machine.planNextPublish(
            nowMs = now,
            hasUsagePermission = sample.hasUsagePermission,
            memberCount = memberUids.size.coerceAtLeast(1),
            forcePush = forcePush,
            appSwitched = switched,
        )
        if (!plan.shouldWriteAny) return null
        return preparePush(machine.buildLivePayload(now, sample.hasUsagePermission), plan)
    }

    private fun preparePush(payload: LiveTelemetryPayload, plan: PublishPlan): PreparedPush? {
        if (!plan.shouldWriteAny) return null
        val room = activeRoomCode ?: return null
        val password = activePassword ?: return null
        val uid = prefs.uid ?: FirebaseAuth.getInstance().currentUser?.uid ?: return null
        val members = if (uid in memberUids) memberUids else memberUids + uid
        val recent = if (plan.writeUsage) machine.orderedRecentApps() else emptyList()
        val apps24h = if (plan.writeUsage) machine.ordered24hApps() else emptyList()
        // Stamp the engine health into every live slot: the partner then knows
        // which build is running and whether the engine is alive, instead of
        // staring at a bare "Stale" label.
        val enriched = payload.copy(
            appVersionCode = prefs.appVersionCode,
            engineHeartbeatAtMs = prefs.serviceHeartbeatAtMs,
            keepAliveTickAtMs = prefs.keepAliveTickAtMs,
            serviceRestartCount = prefs.serviceRestartCount,
            liveModeOn = prefs.liveMode,
        )
        if (plan.writeUsage) saveCachedHistory(recent, enriched.updatedAtMs, enriched.screenTime24hMs, apps24h)
        return PreparedPush(room, password, uid, members, enriched, plan, recent, apps24h)
    }

    /** Fix #7 (single flight) + #6 (connectivity gate, latest state wins). */
    private suspend fun executePreparedPush(prepared: PreparedPush) {
        if (!prepared.plan.shouldWriteAny) return
        if (!isOnline()) {
            pendingPush = prepared
            return
        }
        publishMutex.withLock {
            if (explicitlyStopped || activeRoomCode != prepared.roomCode) return@withLock
            if (!isOnline()) {
                pendingPush = prepared
                return@withLock
            }
            withWakeLockIf(prepared.payload.isScreenLocked) {
                val result = withTimeoutOrNull(PUSH_TIMEOUT_MS) {
                    client.publishTelemetry(
                        roomCode = prepared.roomCode,
                        password = prepared.password,
                        uid = prepared.uid,
                        memberUids = prepared.memberUids,
                        livePayload = prepared.payload,
                        recentUsage = prepared.recent,
                        apps24h = prepared.apps24h,
                        includeLive = prepared.plan.writeLive,
                        includeUsage = prepared.plan.writeUsage,
                    )
                } ?: Result.failure(IllegalStateException("Telemetry sync timed out"))

                if (result.isSuccess) {
                    consecutiveFailures = 0
                    lastPushCompletedAtMs = maxOf(lastPushCompletedAtMs, System.currentTimeMillis())
                    if (prepared.plan.writeLive && !prepared.payload.isScreenLocked) pendingUnlockFlush = false
                    stateMutex.withLock {
                        machine.markPublished(
                            nowMs = prepared.payload.updatedAtMs,
                            hasUsagePermission = prepared.payload.hasUsagePermission,
                            memberCount = prepared.memberUids.size,
                            wroteLive = prepared.plan.writeLive,
                            wroteUsage = prepared.plan.writeUsage,
                        )
                    }
                    SyncStatusBridge.update(lastSyncedAtMs = lastPushCompletedAtMs)
                } else {
                    consecutiveFailures = (consecutiveFailures + 1).coerceAtMost(6)
                    if (BuildConfig.DEBUG) {
                        Log.w(TAG, "Telemetry write failed: ${result.exceptionOrNull()?.javaClass?.simpleName}")
                    }
                }

                if (!prepared.payload.isScreenLocked && !tracker.isDeviceLockedOrScreenOff() && machine.isSyncEnabled) {
                    SyncWatchdogReceiver.scheduleNext(applicationContext)
                } else {
                    SyncWatchdogReceiver.cancel(applicationContext)
                }
            }
        }
    }

    private fun isOnline(): Boolean {
        val cm = connectivityManager ?: return true
        val network = cm.activeNetwork ?: return false
        val caps = cm.getNetworkCapabilities(network) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
    }

    /** Fix #6: exactly one flush on reconnect. */
    private fun registerConnectivityCallback() {
        if (networkCallback != null) return
        val cm = connectivityManager ?: return
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                publishConnectivity()
                flushPendingPush()
            }

            override fun onLost(network: Network) {
                publishConnectivity()
            }

            override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
                publishConnectivity()
                // onAvailable can fire before the network is validated; flush
                // again once it actually has internet.
                if (isOnline()) flushPendingPush()
            }
        }
        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .build()
        runCatching { cm.registerNetworkCallback(request, callback) }
        networkCallback = callback
    }

    /** Sends the single retained offline payload, if any. */
    private fun flushPendingPush() {
        val queued = pendingPush ?: return
        pendingPush = null
        scope.launch { executePreparedPush(queued) }
    }

    private inline fun <T> withWakeLockIf(needed: Boolean, block: () -> T): T {
        if (!needed) return block()
        val lock = wakeLock
        val acquired = runCatching {
            if (lock != null && !lock.isHeld) {
                lock.acquire(WAKE_LOCK_MS)
                true
            } else {
                false
            }
        }.getOrDefault(false)
        return try {
            block()
        } finally {
            if (acquired) runCatching { if (lock != null && lock.isHeld) lock.release() }
        }
    }

    // ------------------------------------------------------ continuous mode

    /**
     * Continuous mode ("live mode") keeps a partial wake lock for the whole
     * session. Without it Android suspends the CPU as soon as the screen goes
     * off (Doze), the coroutine timers stop firing and the "sync" silently
     * stops after a few hours — the exact symptom this app was built to kill.
     *
     * The lock is **bounded and renewed**: it carries a timeout (so a missed
     * release can never keep the CPU awake forever) and the self-tick renews
     * it long before it expires (so a healthy session never loses it).
     *
     * The lock is released the moment the session ends, so it never outlives
     * the room.
     */
    private fun ensureHoldWakeLock() {
        val lock = holdWakeLock ?: return
        val wanted = prefs.liveMode && prefs.hasActiveSession && !explicitlyStopped
        if (!wanted) {
            releaseHoldWakeLock()
            return
        }
        runCatching {
            val now = System.currentTimeMillis()
            val expired = now - holdWakeLockAcquiredAtMs > HOLD_WAKE_LOCK_RENEW_MS
            if (!lock.isHeld) {
                lock.acquire(HOLD_WAKE_LOCK_TIMEOUT_MS)
                holdWakeLockAcquiredAtMs = now
            } else if (expired) {
                // Renew: release + re-acquire extends the timeout safely.
                lock.release()
                lock.acquire(HOLD_WAKE_LOCK_TIMEOUT_MS)
                holdWakeLockAcquiredAtMs = now
            }
        }
    }

    private fun releaseHoldWakeLock() {
        val lock = holdWakeLock ?: return
        runCatching { if (lock.isHeld) lock.release() }
        holdWakeLockAcquiredAtMs = 0L
    }

    /** Liveness proof for the out-of-process keep-alive alarm. */
    private fun publishHeartbeat(nowMs: Long) {
        prefs.serviceHeartbeatAtMs = nowMs
    }

    private fun refreshDeviceStats(nowMs: Long) {
        val battery = tracker.readBatteryStatus()
        val snapshot = tracker.compute24hScreenTimeAndRecents(nowMs)
        machine.updateDeviceStats(
            batteryPercent = battery.percent,
            isCharging = battery.isCharging,
            snapshot24h = snapshot,
            isInCall = tracker.isDeviceInCall(),
            nowMs = nowMs,
        )
    }

    private fun publishStatus(now: Long) {
        SyncStatusBridge.update(
            running = true,
            isScreenLocked = machine.isScreenLocked,
            isInCall = machine.isInCall,
            isSyncEnabled = machine.isSyncEnabled,
            currentAppLabel = machine.currentAppLabel,
            currentPackage = machine.currentPackage,
            appOpenedAtMs = if (machine.isScreenLocked && machine.isInCall && machine.callStartedAtMs > 0L) {
                machine.callStartedAtMs
            } else {
                machine.appOpenedAtMs
            },
            batteryPercent = machine.batteryPercent,
            isCharging = machine.isCharging,
            screenTime24hMs = machine.screenTime24hMs,
            lastLocalUpdateAtMs = maxOf(now, System.currentTimeMillis()),
            lastSyncedAtMs = lastPushCompletedAtMs,
            isOnline = isOnline(),
            hasUsagePermission = PermissionHelper.hasUsageAccess(applicationContext),
            liveMode = prefs.liveMode,
            serviceHeartbeatAtMs = prefs.serviceHeartbeatAtMs,
            keepAliveTickAtMs = prefs.keepAliveTickAtMs,
            serviceRestartCount = prefs.serviceRestartCount,
            lastStopReason = prefs.lastStopReason,
        )
    }

    /** Mirrors ConnectivityManager state into the Flutter status stream. */
    private fun publishConnectivity() {
        SyncStatusBridge.update(isOnline = isOnline())
    }

    /**
     * Local self-tick, every 5s while the engine is alive:
     *  - keeps the UI's local heartbeat fresh so it can show "Live" instead of
     *    a frozen timestamp;
     *  - self-heals lock/unlock detection when a system broadcast is missed
     *    (the reported "screen on but shows locked" bug);
     *  - never fakes a remote sync: lastSyncedAtMs still only moves on a real
     *    successful Firestore write.
     */
    private fun startSelfTickLoop() {
        if (selfTickJob?.isActive == true) return
        selfTickJob = scope.launch {
            while (isActive && !explicitlyStopped) {
                // While locked the CPU is usually asleep anyway; a longer delay
                // avoids needless work when it happens to be awake.
                val tickMs = if (tracker.isScreenInteractive()) SELF_TICK_MS else LOCKED_SELF_TICK_MS
                delay(tickMs)
                if (!isActive || explicitlyStopped || !initialized) break
                try {
                    val now = System.currentTimeMillis()
                    publishHeartbeat(now)
                    ensureHoldWakeLock()
                    // Self-healing: if the out-of-process alarm ladder stopped
                    // ticking (an OEM ROM occasionally drops pending alarms),
                    // re-arm it from inside the engine.
                    if (now - prefs.keepAliveTickAtMs > KEEPALIVE_SELF_HEAL_MS) {
                        KeepAliveReceiver.schedule(applicationContext)
                    }
                    // Decide under the same mutex the writers use, so the lock
                    // state read is fresh; run the handler outside it.
                    val reconcileToLocked: Boolean? = stateMutex.withLock {
                        val lockedNow = tracker.isDeviceLockedOrScreenOff()
                        if (lockedNow == machine.isScreenLocked || now - lastLockReconcileAtMs < 10_000L) {
                            null
                        } else {
                            lastLockReconcileAtMs = now
                            lockedNow
                        }
                    }
                    if (reconcileToLocked == null) {
                        // Connectivity only: never bumps lastLocalUpdateAtMs, so a
                        // dead cadence still looks stale instead of "just now".
                        SyncStatusBridge.update(isOnline = isOnline())
                    } else if (reconcileToLocked) {
                        handleScreenOff(now)
                    } else {
                        handleUnlock(now)
                    }
                } catch (e: CancellationException) {
                    throw e
                } catch (t: Throwable) {
                    Log.w(TAG, "Self-tick error; continuing", t)
                }
            }
        }
    }

    // ------------------------------------------------------------- observers

    private fun observeRoom(roomCode: String, uid: String) {
        roomObserverJob?.cancel()
        roomObserverJob = scope.launch {
            var confirmed = false
            runCatching {
                client.observeRoomState(roomCode).collect { (room, fromCache) ->
                    if (room != null && uid in room.memberUids) confirmed = true
                    val closed = (!fromCache && room == null) ||
                        (confirmed && room == null) ||
                        (room != null && uid !in room.memberUids)
                    if (closed) {
                        explicitlyStopped = true
                        prefs.clearSession()
                        SyncStatusBridge.update(running = false)
                        stopAndTeardown()
                        return@collect
                    }
                    if (room == null) return@collect
                    if (memberUids != room.memberUids) {
                        memberUids = room.memberUids
                        val prepared = stateMutex.withLock {
                            sampleAndPrepare(forcePush = true, trustUnlocked = false)
                        }
                        if (prepared != null) executePreparedPush(prepared)
                    }
                }
            }.onFailure { if (it !is CancellationException) Log.w(TAG, "Room observer error", it) }
        }
    }

    private fun observeSelfControl(roomCode: String, uid: String) {
        controlObserverJob?.cancel()
        controlObserverJob = scope.launch {
            runCatching {
                client.observeSelfControl(roomCode, uid).collect { enabled ->
                    if (enabled == null) return@collect
                    if (enabled != machine.isSyncEnabled) {
                        applySyncToggle(enabled, fromControl = true)
                    }
                }
            }.onFailure { if (it !is CancellationException) Log.w(TAG, "Control observer error", it) }
        }
    }

    /**
     * Watches the wake-up requests of the room.
     *
     * When the partner asks for a wake-up the engine answers immediately:
     * it publishes the current state (so the requester's card turns green
     * again instead of staying stale) and raises a notification.
     */
    private fun observeWakeGate(roomCode: String, uid: String) {
        wakeObserverJob?.cancel()
        wakeObserverJob = scope.launch {
            runCatching {
                client.observeWakeRequests(roomCode).collect { requests ->
                    for (request in requests) {
                        val decision = WakePolicy.decide(
                            fromUid = request.fromUid,
                            targetUid = request.targetUid,
                            requestAtMs = request.atMs,
                            myUid = uid,
                            lastHandledAtMs = prefs.lastWakeHandledAtMs,
                            acknowledged = request.acknowledged,
                        )
                        if (!decision.shouldWake) continue
                        handleWakeRequest(request)
                    }
                }
            }.onFailure { if (it !is CancellationException) Log.w(TAG, "Wake observer error", it) }
        }
    }

    /** Answers one wake-up request: publish now and tell the user. */
    private suspend fun handleWakeRequest(request: WakeRequest) {
        prefs.lastWakeHandledAtMs = request.atMs
        prefs.lastWakeFromUid = request.fromUid
        postWakeNotification(request.message)
        val prepared = stateMutex.withLock {
            sampleAndPrepare(forcePush = true, trustUnlocked = false)
        }
        if (prepared != null) executePreparedPush(prepared)
    }

    /**
     * The wake-up notification. It is deliberately a separate, loud channel:
     * the whole point of the button is to get the partner's attention now.
     */
    private fun postWakeNotification(message: String) {
        WakeNotifier.post(this, message)
    }

    private fun observeReleaseGate() {
        releaseObserverJob?.cancel()
        releaseObserverJob = scope.launch {
            runCatching {
                client.observeRelease().collect { release ->
                    if (release == null) return@collect
                    prefs.releaseLatestVersionCode = release.latestVersionCode
                    prefs.releaseMinSupportedVersionCode = release.minSupportedVersionCode
                    prefs.releaseForceUpdate = release.forceUpdate
                    prefs.releaseDatabaseStopped = release.databaseStopped
                    prefs.releaseDownloadUrl = release.downloadUrl
                    val uid = prefs.uid
                    if (!UpdateCheckerNative.isPublisher(uid) &&
                        UpdateCheckerNative.isMandatory(BuildConfig.VERSION_CODE, ReleaseInfo(
                            latestVersionCode = release.latestVersionCode,
                            minSupportedVersionCode = release.minSupportedVersionCode,
                            forceUpdate = release.forceUpdate,
                            databaseStopped = release.databaseStopped,
                            downloadUrl = release.downloadUrl,
                        ))
                    ) {
                        stopAndTeardown()
                    }
                }
            }.onFailure { if (it !is CancellationException) Log.w(TAG, "Release observer error", it) }
        }
    }

    private fun observeBlockGate(uid: String) {
        blockObserverJob?.cancel()
        blockObserverJob = scope.launch {
            runCatching {
                client.observeUserBlocked(uid).collect { blocked ->
                    if (UpdateCheckerNative.isPublisher(prefs.uid)) return@collect
                    if (blocked == true) {
                        prefs.blockedUid = uid
                        // Mirror the decision into the Dart-visible store so the
                        // UI gate locks the account out even after a cold start.
                        BlockedAccessBridge.setBlocked(applicationContext, uid)
                        stopAndTeardown()
                    } else if (blocked != null) {
                        prefs.blockedUid = null
                        BlockedAccessBridge.setBlocked(applicationContext, null)
                    }
                }
            }.onFailure { if (it !is CancellationException) Log.w(TAG, "Block observer error", it) }
        }
    }

    /**
     * Fix #8 (sign-out stops the engine) WITHOUT the restart race.
     *
     * `currentUser == null` is ambiguous: it is a real sign-out, but it is
     * also what a freshly (re)started process sees for a short moment while
     * the Firebase SDK restores the persisted session from disk. The old code
     * treated that transient null as a sign-out, wiped the room session and
     * killed the engine — which is exactly how "the app stops after a few
     * hours and never comes back" happened after an OEM process kill.
     *
     * Now a null user only tears the engine down after a grace period, and a
     * restored user always clears the sign-out marker.
     */
    private fun observeAuthState() {
        authObserverJob?.cancel()
        authObserverJob = scope.launch {
            val auth = FirebaseAuth.getInstance()
            auth.addAuthStateListener { instance ->
                val user = instance.currentUser
                if (user != null) {
                    prefs.signedOutAtMs = 0L
                    return@addAuthStateListener
                }
                authGraceJob?.cancel()
                authGraceJob = scope.launch {
                    delay(AUTH_GRACE_MS)
                    if (FirebaseAuth.getInstance().currentUser != null) return@launch
                    if (!initialized) return@launch
                    prefs.clearSession()
                    prefs.signedOutAtMs = System.currentTimeMillis()
                    stopAndTeardown("auth")
                }
            }
        }
    }

    private fun flushPendingLeaveIfNeeded() {
        val code = prefs.pendingLeaveRoomCode ?: return
        scope.launch {
            val uid = prefs.uid
            if (uid == null) {
                prefs.pendingLeaveRoomCode = null
                return@launch
            }
            val result = client.leaveRoom(code, uid)
            if (result.isSuccess) {
                prefs.pendingLeaveRoomCode = null
            } else {
                SyncKeepAliveWorker.scheduleLeaveRetry(applicationContext)
            }
        }
    }

    // ------------------------------------------------------- notification/fgs

    private fun startDiscreetForeground() {
        val openIntent = Intent(this, MainActivity::class.java).apply { flags = Intent.FLAG_ACTIVITY_SINGLE_TOP }
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(getString(R.string.sync_notification_title))
            .setContentText(getString(R.string.sync_notification_text))
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentIntent(pendingIntent)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        SyncStatusBridge.update(running = true)
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                getString(R.string.sync_notification_channel_name),
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = getString(R.string.sync_notification_channel_desc)
                setShowBadge(false)
                enableLights(false)
                enableVibration(false)
                setSound(null, null)
            }
            getSystemService(NotificationManager::class.java)?.createNotificationChannel(channel)
        }
    }

    private fun registerScreenReceiver() {
        if (screenReceiverRegistered) return
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
            addAction(Intent.ACTION_USER_UNLOCKED)
        }
        ContextCompat.registerReceiver(this, screenStateReceiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED)
        screenReceiverRegistered = true
    }

    private fun registerAudioModeListener() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val am = audioManager ?: return
        if (audioModeListener != null) return
        val listener = AudioManager.OnModeChangedListener { handleCallChange() }
        runCatching {
            am.addOnModeChangedListener(ContextCompat.getMainExecutor(this), listener)
            audioModeListener = listener
        }
    }

    // -------------------------------------------------------------- teardown

    private fun stopAndTeardown(reason: String = "stopped") {
        explicitlyStopped = true
        unlockRecheckJob?.cancel(); unlockRecheckJob = null
        callMonitorJob?.cancel(); callMonitorJob = null
        cadenceJob?.cancel(); cadenceJob = null
        watchdogJob?.cancel(); watchdogJob = null
        selfTickJob?.cancel(); selfTickJob = null
        roomObserverJob?.cancel(); roomObserverJob = null
        controlObserverJob?.cancel(); controlObserverJob = null
        releaseObserverJob?.cancel(); releaseObserverJob = null
        blockObserverJob?.cancel(); blockObserverJob = null
        wakeObserverJob?.cancel(); wakeObserverJob = null
        authGraceJob?.cancel(); authGraceJob = null
        releaseHoldWakeLock()
        SyncWatchdogReceiver.cancel(applicationContext)
        PresenceAlarmReceiver.cancel(applicationContext)
        KeepAliveReceiver.cancel(applicationContext)
        SyncKeepAliveWorker.cancelAll(applicationContext)
        prefs.lastStopReason = reason
        prefs.servicePid = 0
        SyncStatusBridge.update(running = false, roomCode = "")
        runCatching { stopForeground(STOP_FOREGROUND_REMOVE) }
        stopSelf()
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        Log.w(TAG, "FGS timeout (type=$fgsType); handing off to WorkManager")
        if (!explicitlyStopped && activeRoomCode != null) {
            SyncKeepAliveWorker.scheduleImmediateRecovery(applicationContext)
        }
        SyncStatusBridge.update(running = false)
        stopSelf(startId)
    }

    /**
     * Task removal (swipe away) must NOT lose the room.
     *  * The session and presence ladder are never cancelled here.
     *  * Presence is defensively (re)scheduled: it survives even if this
     *    process dies right after (AlarmManager holds it, not the app).
     *  * Expedited recovery + periodic worker are queued so the engine
     *    restarts even when the OEM kills it after the swipe.
     */
    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        if (!explicitlyStopped && prefs.hasActiveSession) {
            PresenceAlarmReceiver.ensureScheduled(applicationContext)
            KeepAliveReceiver.schedule(applicationContext, 20_000L)
            SyncKeepAliveWorker.scheduleImmediateRecovery(applicationContext)
            SyncKeepAliveWorker.schedulePeriodic(applicationContext)
            if (!tracker.isDeviceLockedOrScreenOff()) {
                SyncWatchdogReceiver.scheduleNext(applicationContext, 10_000L)
            }
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        if (screenReceiverRegistered) {
            runCatching { unregisterReceiver(screenStateReceiver) }
            screenReceiverRegistered = false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            audioModeListener?.let { runCatching { audioManager?.removeOnModeChangedListener(it) } }
            audioModeListener = null
        }
        networkCallback?.let { runCatching { connectivityManager?.unregisterNetworkCallback(it) } }
        networkCallback = null
        runCatching { if (wakeLock?.isHeld == true) wakeLock?.release() }
        releaseHoldWakeLock()
        selfTickJob?.cancel(); selfTickJob = null
        scope.cancel()
        initialized = false
        SyncStatusBridge.update(running = false)
        if (!explicitlyStopped && prefs.hasActiveSession) {
            // Defensive presence re-arm: the alarm lives in AlarmManager, so
            // it survives even if the whole process dies right here.
            PresenceAlarmReceiver.ensureScheduled(applicationContext)
            // The keep-alive alarm is the only recovery path that survives the
            // process: re-arm it before this process disappears.
            KeepAliveReceiver.schedule(applicationContext, 20_000L)
            SyncKeepAliveWorker.scheduleImmediateRecovery(applicationContext)
            SyncKeepAliveWorker.schedulePeriodic(applicationContext)
            if (!tracker.isDeviceLockedOrScreenOff()) {
                SyncWatchdogReceiver.scheduleNext(applicationContext, 10_000L)
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private data class PreparedPush(
        val roomCode: String,
        val password: String,
        val uid: String,
        val memberUids: List<String>,
        val payload: LiveTelemetryPayload,
        val plan: PublishPlan,
        val recent: List<RecentAppUsage>,
        val apps24h: List<RecentAppUsage>,
    )

    private fun SyncCadenceStateMachine.isSyncing(): Boolean = isSyncEnabled && isRoomActive

    companion object {
        private const val TAG = "FocusSync"
        private const val CHANNEL_ID = "pixora_focus_sync"
        private const val NOTIFICATION_ID = 4041
        private const val WATCHDOG_INTERVAL_MS = 15_000L
        private const val SELF_TICK_MS = 5_000L
        private const val LOCKED_SELF_TICK_MS = 30_000L
        private const val STALE_THRESHOLD_MS = 30_000L
        private const val WAKE_LOCK_MS = 10_000L
        private const val PUSH_TIMEOUT_MS = 7_500L

        /** Continuous-mode cadence while the screen is off: cheap but alive. */
        private const val LOCKED_CADENCE_MS = 30_000L

        /** Cadence tick while the user (or the partner) paused the sync. */
        private const val PAUSED_TICK_MS = 10_000L

        /**
         * Grace period for a null Firebase user. A restarted process sees
         * null for a moment while the persisted session is restored.
         */
        private const val AUTH_GRACE_MS = 15_000L

        /** The session wake lock is bounded: it cannot outlive the room. */
        private const val HOLD_WAKE_LOCK_TIMEOUT_MS = 2 * 60 * 60 * 1000L

        /** Renew the session wake lock well before it expires. */
        private const val HOLD_WAKE_LOCK_RENEW_MS = 30 * 60 * 1000L

        /** If the keep-alive alarm has not ticked for this long, re-arm it. */
        private const val KEEPALIVE_SELF_HEAL_MS = 3 * 60 * 1000L

        const val ACTION_START_SYNC = "com.p7studio.pixora.ACTION_START_SYNC"
        const val ACTION_RECOVER_SYNC = "com.p7studio.pixora.ACTION_RECOVER_SYNC"
        const val ACTION_CHECK_UNLOCK = "com.p7studio.pixora.ACTION_CHECK_UNLOCK"
        const val ACTION_SYNC_TOGGLE = "com.p7studio.pixora.ACTION_SYNC_TOGGLE"
        const val ACTION_PUBLISH_NOW = "com.p7studio.pixora.ACTION_PUBLISH_NOW"
        const val EXTRA_SYNC_ENABLED = "extra_sync_enabled"

        /** Idempotent start; never throws into the caller. */
        fun start(context: Context): Boolean = dispatch(context, ACTION_START_SYNC)

        fun recover(context: Context): Boolean = dispatch(context, ACTION_RECOVER_SYNC)

        fun recheckUnlock(context: Context): Boolean = dispatch(context, ACTION_CHECK_UNLOCK)

        /** Publishes the current state right now (the "I'm awake" button). */
        fun publishNow(context: Context): Boolean = dispatch(context, ACTION_PUBLISH_NOW)

        fun toggle(context: Context, enabled: Boolean): Boolean {
            val intent = Intent(context, FocusSyncService::class.java).apply {
                action = ACTION_SYNC_TOGGLE
                putExtra(EXTRA_SYNC_ENABLED, enabled)
            }
            return runCatching {
                ContextCompat.startForegroundService(context, intent)
                true
            }.getOrDefault(false)
        }

        /** Fix #9: stopService, never ACTION_STOP. */
        fun stop(context: Context) {
            SyncWatchdogReceiver.cancel(context)
            PresenceAlarmReceiver.cancel(context)
            KeepAliveReceiver.cancel(context)
            SyncKeepAliveWorker.cancelAll(context)
            runCatching { context.stopService(Intent(context, FocusSyncService::class.java)) }
            SyncStatusBridge.update(running = false, roomCode = "")
        }

        private fun dispatch(context: Context, action: String): Boolean {
            val intent = Intent(context, FocusSyncService::class.java).apply { this.action = action }
            return runCatching {
                ContextCompat.startForegroundService(context, intent)
                true
            }.getOrElse {
                Log.w(TAG, "Unable to dispatch $action")
                false
            }
        }
    }
}

/** Native decoder for the cached usage JSON (packages + labels only). */
object CachedUsageCodec {
    fun decode(json: String): List<RecentAppUsage> {
        val result = ArrayList<RecentAppUsage>()
        val pkgRegex = Regex("\"packageName\"\\s*:\\s*\"((?:[^\"\\\\]|\\\\.)*)\"")
        val labelRegex = Regex("\"appLabel\"\\s*:\\s*\"((?:[^\"\\\\]|\\\\.)*)\"")
        val durRegex = Regex("\"totalDurationMs\"\\s*:\\s*(\\d+)")
        val lastRegex = Regex("\"lastUsedAtMs\"\\s*:\\s*(\\d+)")
        val sessionRegex = Regex("\"sessionCount\"\\s*:\\s*(\\d+)")
        val objects = json.split("},{")
        for (obj in objects) {
            val pkg = pkgRegex.find(obj)?.groupValues?.getOrNull(1) ?: continue
            result.add(
                RecentAppUsage(
                    packageName = pkg.replace("\\\\", "\\").replace("\\\"", "\""),
                    appLabel = (labelRegex.find(obj)?.groupValues?.getOrNull(1) ?: pkg),
                    totalDurationMs = durRegex.find(obj)?.groupValues?.getOrNull(1)?.toLongOrNull() ?: 0L,
                    lastUsedAtMs = lastRegex.find(obj)?.groupValues?.getOrNull(1)?.toLongOrNull() ?: 0L,
                    sessionCount = sessionRegex.find(obj)?.groupValues?.getOrNull(1)?.toIntOrNull() ?: 1,
                ),
            )
        }
        return result
    }
}

/** Mirror of the Dart-side update policy for native gating decisions. */
object UpdateCheckerNative {
    // Must mirror the deployed Firestore rules and the Dart-side list in
    // AppVersion.publisherEmails. `firestore.rules` in the repository carries
    // the same three accounts so the rules can be pasted into the Firebase
    // console unchanged.
    private val publisherEmails = setOf(
        "shitassguy1@gmail.com",
        "prabhatrsingh16@gmail.com",
        "ahmadhassandev1@gmail.com",
    )

    fun isPublisher(uid: String?): Boolean {
        if (uid.isNullOrBlank()) return false
        val user = runCatching { FirebaseAuth.getInstance().currentUser }.getOrNull() ?: return false
        if (user.uid != uid) return false
        val email = user.email?.trim()?.lowercase() ?: return false
        val verified = user.isEmailVerified || user.providerData.any { it.providerId == "google.com" }
        return verified && email in publisherEmails
    }

    fun isValidUrlOrEmpty(url: String): Boolean {
        val trimmed = url.trim()
        if (trimmed.isEmpty()) return true
        if (trimmed.length < 12 || trimmed.length > 500) return false
        if (!trimmed.startsWith("https://")) return false
        val authority = trimmed.removePrefix("https://").substringBefore('/').substringBefore('?').substringBefore('#')
        if (authority.contains('@')) return false
        val host = authority.substringBefore(':')
        return host.length >= 4 && host.contains('.') && !host.startsWith('.') && !host.endsWith('.')
    }

    fun isMandatory(currentVersionCode: Int, release: ReleaseInfo?): Boolean {
        if (release == null) return false
        if (!isValidUrlOrEmpty(release.downloadUrl)) return false
        if (release.minSupportedVersionCode > 0) return currentVersionCode < release.minSupportedVersionCode
        if (release.databaseStopped) return true
        return release.forceUpdate &&
            (release.latestVersionCode <= 0 || currentVersionCode < release.latestVersionCode)
    }
}
