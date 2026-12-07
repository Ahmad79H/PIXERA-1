package com.p7studio.pixora.engine

import com.p7studio.pixora.engine.UsageTelemetryTracker.Companion.isExcludedSystemJunkPackage

/**
 * Pure publish planner: decides which slots to write on each tick.
 *
 * Guarantees (matching the product spec):
 *  - first tick writes both live + usage
 *  - an unchanged tick writes nothing
 *  - the live slot is refreshed by its heartbeat even when nothing changed
 *  - an app switch forces a usage write immediately
 *  - a partner joining forces both writes
 *  - a battery/flag change writes the live slot
 *  - retry backoff grows 6s → 12s → 24s and is capped
 */
class SyncCadenceStateMachine(initialHistory: List<RecentAppUsage> = emptyList()) {

    var isRoomActive: Boolean = true
        private set
    var isScreenLocked: Boolean = false
        private set
    var isInCall: Boolean = false
        private set
    var callStartedAtMs: Long = 0L
        private set
    var isSyncEnabled: Boolean = true
        private set

    var currentPackage: String = ""
        private set
    var currentAppLabel: String = ""
        private set
    var appOpenedAtMs: Long = 0L
        private set

    var batteryPercent: Int = -1
        private set
    var isCharging: Boolean = false
        private set
    var screenTime24hMs: Long = 0L
        private set

    private var lastSampledAtMs: Long = 0L
    private var hasAuthoritative24hSnapshot: Boolean = false
    private val usageByPackage = LinkedHashMap<String, RecentAppUsage>()
    private var apps24hList: List<RecentAppUsage> = emptyList()

    private var lastLiveFingerprint: String? = null
    private var lastUsageFingerprint: String? = null
    private var lastLivePushAtMs: Long = 0L
    private var lastUsagePushAtMs: Long = 0L
    private var lastMemberCount: Int = 0

    init {
        initialHistory
            .filterNot { isExcludedSystemJunkPackage(it.packageName) }
            .sortedByDescending { it.lastUsedAtMs }
            .take(MAX_TRACKED_PACKAGES)
            .forEach { entry ->
                if (entry.packageName.isNotBlank()) {
                    usageByPackage[entry.packageName] = entry.copy(
                        totalDurationMs = entry.totalDurationMs.coerceAtLeast(0L),
                        lastUsedAtMs = entry.lastUsedAtMs.coerceAtLeast(0L),
                        sessionCount = entry.sessionCount.coerceAtLeast(1),
                    )
                }
            }
        screenTime24hMs = usageByPackage.values.sumOf { it.totalDurationMs.coerceAtLeast(0L) }
    }

    fun shouldRunPeriodicLoop(): Boolean = isRoomActive && !isScreenLocked && isSyncEnabled

    fun updateCallState(inCall: Boolean, nowMs: Long = System.currentTimeMillis()): Boolean {
        val changed = this.isInCall != inCall
        if (inCall) {
            if (!this.isInCall) callStartedAtMs = nowMs
        } else {
            callStartedAtMs = 0L
        }
        this.isInCall = inCall
        return changed
    }

    fun updateDeviceStats(
        batteryPercent: Int,
        isCharging: Boolean,
        snapshot24h: ScreenTime24hSnapshot? = null,
        isInCall: Boolean = this.isInCall,
        nowMs: Long = System.currentTimeMillis(),
    ) {
        this.batteryPercent = batteryPercent
        this.isCharging = isCharging
        updateCallState(isInCall, nowMs)
        if (snapshot24h != null) {
            hasAuthoritative24hSnapshot = true
            screenTime24hMs = snapshot24h.totalScreenTimeMs
            apps24hList = snapshot24h.recentApps
                .filter { it.totalDurationMs > 0L || it.packageName.isNotBlank() }
                .sortedByDescending { it.totalDurationMs }
        }
    }

    /**
     * Records a foreground observation. Returns true when the foreground app
     * switched (which forces an immediate usage write, off-cadence).
     */
    fun onForegroundAppSample(
        packageName: String,
        appLabel: String,
        eventOpenedAtMs: Long,
        nowMs: Long,
        hasUsagePermission: Boolean,
    ): Boolean {
        if (!hasUsagePermission || isScreenLocked || !isSyncEnabled) return false
        if (packageName.isBlank() || isExcludedSystemJunkPackage(packageName)) return false

        val elapsed = if (lastSampledAtMs in 1 until nowMs) (nowMs - lastSampledAtMs).coerceAtMost(60_000L) else 0L
        if (currentPackage.isNotBlank() && elapsed > 0L) {
            val prev = usageByPackage[currentPackage]
            if (prev != null) {
                usageByPackage[currentPackage] = prev.copy(
                    totalDurationMs = prev.totalDurationMs + elapsed,
                    lastUsedAtMs = nowMs,
                )
            }
            if (!hasAuthoritative24hSnapshot) screenTime24hMs += elapsed
        }

        val switched = currentPackage != packageName
        if (switched) {
            currentPackage = packageName
            currentAppLabel = appLabel.ifBlank { packageName }
            appOpenedAtMs = if (eventOpenedAtMs > 0L) minOf(eventOpenedAtMs, nowMs) else nowMs
            val existing = usageByPackage[packageName]
            usageByPackage[packageName] = if (existing == null) {
                RecentAppUsage(packageName, currentAppLabel, 0L, nowMs, 1)
            } else {
                existing.copy(
                    appLabel = currentAppLabel,
                    lastUsedAtMs = nowMs,
                    sessionCount = existing.sessionCount + 1,
                )
            }
            pruneIfNeeded()
        } else {
            if (appOpenedAtMs > nowMs) appOpenedAtMs = nowMs
            usageByPackage[packageName]?.let { existing ->
                usageByPackage[packageName] = existing.copy(
                    appLabel = appLabel.ifBlank { existing.appLabel },
                    lastUsedAtMs = nowMs,
                )
            }
        }
        lastSampledAtMs = nowMs
        return switched
    }

    private fun pruneIfNeeded() {
        if (usageByPackage.size <= MAX_TRACKED_PACKAGES) return
        val keep = usageByPackage.values.sortedByDescending { it.lastUsedAtMs }.take(PRUNE_TARGET_PACKAGES)
        usageByPackage.clear()
        keep.forEach { usageByPackage[it.packageName] = it }
    }

    /** Screen off: final flush, then no more writes until unlock. Service stays alive. */
    fun onScreenOff(nowMs: Long, isInCall: Boolean = this.isInCall): LiveTelemetryPayload {
        if (!isScreenLocked && currentPackage.isNotBlank() && lastSampledAtMs in 1 until nowMs) {
            val elapsed = (nowMs - lastSampledAtMs).coerceAtMost(60_000L)
            usageByPackage[currentPackage]?.let { prev ->
                if (elapsed > 0L) {
                    usageByPackage[currentPackage] = prev.copy(
                        totalDurationMs = prev.totalDurationMs + elapsed,
                        lastUsedAtMs = nowMs,
                    )
                    if (!hasAuthoritative24hSnapshot) screenTime24hMs += elapsed
                }
            }
        }
        updateCallState(isInCall, nowMs)
        isScreenLocked = true
        lastSampledAtMs = 0L
        return buildLivePayload(nowMs, hasUsagePermission = true)
    }

    /**
     * Unlock resumes the cadence. It never force-enables sync: the persisted
     * value and the partner's control always win (fix #6).
     */
    fun onDeviceUnlocked(nowMs: Long, isInCall: Boolean = this.isInCall): LiveTelemetryPayload {
        updateCallState(isInCall, nowMs)
        isScreenLocked = false
        lastSampledAtMs = if (isSyncEnabled) nowMs else 0L
        return buildLivePayload(nowMs, hasUsagePermission = true)
    }

    fun setSyncEnabled(enabled: Boolean, nowMs: Long): LiveTelemetryPayload {
        if (!enabled && isSyncEnabled && currentPackage.isNotBlank() && lastSampledAtMs in 1 until nowMs) {
            val elapsed = (nowMs - lastSampledAtMs).coerceAtMost(60_000L)
            usageByPackage[currentPackage]?.let { prev ->
                if (elapsed > 0L) {
                    usageByPackage[currentPackage] = prev.copy(
                        totalDurationMs = prev.totalDurationMs + elapsed,
                        lastUsedAtMs = nowMs,
                    )
                    if (!hasAuthoritative24hSnapshot) screenTime24hMs += elapsed
                }
            }
        }
        isSyncEnabled = enabled
        lastSampledAtMs = if (enabled && !isScreenLocked) nowMs else 0L
        return buildLivePayload(nowMs, hasUsagePermission = true)
    }

    fun buildLivePayload(nowMs: Long, hasUsagePermission: Boolean): LiveTelemetryPayload {
        return when {
            isScreenLocked && isInCall -> LiveTelemetryPayload(
                packageName = currentPackage,
                appLabel = currentAppLabel.ifBlank { "On Call" },
                appOpenedAtMs = if (callStartedAtMs > 0L) minOf(callStartedAtMs, nowMs) else nowMs,
                isScreenLocked = true,
                isInCall = true,
                syncPaused = !isSyncEnabled,
                hasUsagePermission = hasUsagePermission,
                batteryPercent = batteryPercent,
                isCharging = isCharging,
                screenTime24hMs = screenTime24hMs,
                updatedAtMs = nowMs,
            )
            isScreenLocked -> LiveTelemetryPayload(
                packageName = "",
                appLabel = "Screen Locked",
                appOpenedAtMs = nowMs,
                isScreenLocked = true,
                isInCall = false,
                syncPaused = !isSyncEnabled,
                hasUsagePermission = hasUsagePermission,
                batteryPercent = batteryPercent,
                isCharging = isCharging,
                screenTime24hMs = screenTime24hMs,
                updatedAtMs = nowMs,
            )
            !isSyncEnabled -> LiveTelemetryPayload(
                packageName = "",
                appLabel = "Sync Paused",
                appOpenedAtMs = nowMs,
                isScreenLocked = false,
                isInCall = isInCall,
                syncPaused = true,
                hasUsagePermission = hasUsagePermission,
                batteryPercent = batteryPercent,
                isCharging = isCharging,
                screenTime24hMs = screenTime24hMs,
                updatedAtMs = nowMs,
            )
            !hasUsagePermission -> LiveTelemetryPayload(
                packageName = "",
                appLabel = "Usage Access Needed",
                appOpenedAtMs = nowMs,
                isScreenLocked = false,
                isInCall = isInCall,
                syncPaused = false,
                hasUsagePermission = false,
                batteryPercent = batteryPercent,
                isCharging = isCharging,
                screenTime24hMs = screenTime24hMs,
                updatedAtMs = nowMs,
            )
            else -> LiveTelemetryPayload(
                packageName = currentPackage,
                appLabel = currentAppLabel.ifBlank { currentPackage },
                appOpenedAtMs = if (appOpenedAtMs > 0L) minOf(appOpenedAtMs, nowMs) else nowMs,
                isScreenLocked = false,
                isInCall = isInCall,
                syncPaused = false,
                hasUsagePermission = true,
                batteryPercent = batteryPercent,
                isCharging = isCharging,
                screenTime24hMs = screenTime24hMs,
                updatedAtMs = nowMs,
            )
        }
    }

    fun orderedRecentApps(): List<RecentAppUsage> =
        usageByPackage.values.sortedByDescending { it.lastUsedAtMs }

    fun ordered24hApps(): List<RecentAppUsage> =
        if (apps24hList.isNotEmpty()) apps24hList
        else usageByPackage.values.sortedByDescending { it.totalDurationMs }

    fun planNextPublish(
        nowMs: Long,
        hasUsagePermission: Boolean,
        memberCount: Int,
        forcePush: Boolean,
        appSwitched: Boolean,
    ): PublishPlan {
        val livePayload = buildLivePayload(nowMs, hasUsagePermission)
        val liveFingerprint = liveFingerprintOf(livePayload)
        val orderedRecent = orderedRecentApps()
        val ordered24h = ordered24hApps()
        val usageFingerprint = usageFingerprintOf(orderedRecent, ordered24h)

        val memberJoined = memberCount > lastMemberCount && memberCount >= 2
        if (forcePush || memberJoined || lastLivePushAtMs == 0L) {
            return PublishPlan(writeLive = true, writeUsage = true)
        }

        // Heartbeats are constant regardless of member count (fix: single pair of
        // constants, documented cost lever).
        val liveHeartbeatMs = LIVE_HEARTBEAT_MS
        val usageHeartbeatMs = USAGE_HEARTBEAT_MS

        val liveElapsed = when {
            nowMs >= lastLivePushAtMs -> nowMs - lastLivePushAtMs
            else -> liveHeartbeatMs
        }
        val usageElapsed = when {
            lastUsagePushAtMs == 0L -> usageHeartbeatMs
            nowMs >= lastUsagePushAtMs -> nowMs - lastUsagePushAtMs
            else -> usageHeartbeatMs
        }

        val writeLive = liveFingerprint != lastLiveFingerprint || liveElapsed >= liveHeartbeatMs
        val writeUsage = appSwitched || usageFingerprint != lastUsageFingerprint || usageElapsed >= usageHeartbeatMs
        return PublishPlan(writeLive = writeLive, writeUsage = writeUsage)
    }

    fun markPublished(
        nowMs: Long,
        hasUsagePermission: Boolean,
        memberCount: Int,
        wroteLive: Boolean,
        wroteUsage: Boolean,
    ) {
        lastMemberCount = memberCount
        if (wroteLive) {
            lastLiveFingerprint = liveFingerprintOf(buildLivePayload(nowMs, hasUsagePermission))
            lastLivePushAtMs = nowMs
        }
        if (wroteUsage) {
            lastUsageFingerprint = usageFingerprintOf(orderedRecentApps(), ordered24hApps())
            lastUsagePushAtMs = nowMs
        }
    }

    private fun liveFingerprintOf(p: LiveTelemetryPayload): String = buildString {
        append(p.isScreenLocked).append('|')
        append(p.isInCall).append('|')
        append(p.syncPaused).append('|')
        append(p.hasUsagePermission).append('|')
        append(p.packageName).append('|')
        append(p.batteryPercent).append('|')
        append(p.isCharging).append('|')
        append(p.screenTime24hMs / 60_000L)
    }

    private fun usageFingerprintOf(recent: List<RecentAppUsage>, apps24h: List<RecentAppUsage>): String = buildString {
        append(recent.firstOrNull()?.packageName.orEmpty()).append('|')
        append(recent.firstOrNull()?.sessionCount ?: 0).append('|')
        append(recent.size).append('|')
        append(apps24h.firstOrNull()?.packageName.orEmpty()).append('|')
        append(apps24h.size)
    }

    companion object {
        const val MAX_TRACKED_PACKAGES = 60
        const val PRUNE_TARGET_PACKAGES = 45

        /** 6s live heartbeat — the primary cost lever. */
        const val LIVE_HEARTBEAT_MS = 6_000L

        /** 30s usage heartbeat. */
        const val USAGE_HEARTBEAT_MS = 30_000L

        const val SAMPLE_INTERVAL_MS = 6_000L
        const val BASE_RETRY_MS = 6_000L
        const val MAX_RETRY_MS = 24_000L

        fun computeRetryDelayMs(consecutiveFailures: Int, jitterUnit: Double = 0.0): Long {
            if (consecutiveFailures <= 0) return BASE_RETRY_MS
            val shift = (consecutiveFailures - 1).coerceIn(0, 4)
            val base = (BASE_RETRY_MS * (1L shl shift)).coerceAtMost(MAX_RETRY_MS)
            val clampedJitter = jitterUnit.coerceIn(-1.0, 1.0)
            return (base * (1.0 + clampedJitter * 0.2)).toLong().coerceIn(BASE_RETRY_MS, MAX_RETRY_MS)
        }
    }
}

data class PublishPlan(val writeLive: Boolean, val writeUsage: Boolean) {
    val shouldWriteAny: Boolean get() = writeLive || writeUsage
}
