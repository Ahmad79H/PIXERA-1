package com.p7studio.pixora.engine

import android.app.KeyguardManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.media.AudioManager
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import java.util.Calendar
import java.util.Collections
import java.util.Locale

data class ForegroundSample(
    val packageName: String,
    val appLabel: String,
    val appOpenedAtMs: Long,
    val isScreenLocked: Boolean,
    val isInCall: Boolean = false,
    val hasUsagePermission: Boolean,
)

data class BatteryStatus(val percent: Int = -1, val isCharging: Boolean = false)

data class ScreenTime24hSnapshot(
    val totalScreenTimeMs: Long = 0L,
    val recentApps: List<RecentAppUsage> = emptyList(),
)

data class RawUsageEvent(
    val packageName: String,
    val timestampMs: Long,
    val type: RawEventType,
    val className: String = "",
)

enum class RawEventType { FOREGROUND, BACKGROUND, SCREEN_OFF }

class UsageTelemetryTracker(private val context: Context) {
    private val usageStatsManager = context.getSystemService(Context.USAGE_STATS_SERVICE) as? UsageStatsManager
    private val powerManager = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
    private val keyguardManager = context.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
    private val batteryManager = context.getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
    private val packageManager = context.packageManager

    private val appLabelCache: MutableMap<String, String> = Collections.synchronizedMap(
        object : LinkedHashMap<String, String>(257, 0.75f, true) {
            override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, String>?): Boolean = size > 256
        }
    )

    @Volatile private var cachedDefaultLauncherPkg: String? = null
    @Volatile private var cachedDefaultLauncherAtMs: Long = 0L
    @Volatile private var cached24hTimeMs: Long = 0L
    @Volatile private var cachedDayStartMs: Long = 0L
    @Volatile private var cached24hSnapshot: ScreenTime24hSnapshot? = null
    @Volatile private var cachedForegroundPkg: String = ""
    @Volatile private var cachedForegroundLabel: String = ""
    @Volatile private var cachedForegroundOpenedAtMs: Long = 0L
    @Volatile private var cachedForegroundQueryEndMs: Long = 0L

    fun resolveDefaultLauncherPackage(nowMs: Long = System.currentTimeMillis()): String {
        val cached = cachedDefaultLauncherPkg
        if (!cached.isNullOrBlank() && (nowMs - cachedDefaultLauncherAtMs) in 0L until 60_000L) return cached
        val resolved = try {
            val homeIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.resolveActivity(homeIntent, PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong()))
            } else {
                @Suppress("DEPRECATION")
                packageManager.resolveActivity(homeIntent, PackageManager.MATCH_DEFAULT_ONLY)
            }
            info?.activityInfo?.packageName.orEmpty()
        } catch (_: Exception) {
            ""
        }
        if (resolved.isNotBlank() && !isExcludedSystemJunkPackage(resolved, defaultLauncherPkg = "")) {
            cachedDefaultLauncherPkg = resolved
            cachedDefaultLauncherAtMs = nowMs
            return resolved
        }
        return ""
    }

    private fun isRealTrackablePackage(packageName: String, nowMs: Long = System.currentTimeMillis()): Boolean {
        if (packageName.isBlank()) return false
        val defaultLauncher = resolveDefaultLauncherPackage(nowMs)
        if (isLauncherPackage(packageName, defaultLauncher)) return true
        return !isExcludedSystemJunkPackage(packageName, defaultLauncher)
    }

    fun isScreenInteractive(): Boolean = powerManager?.isInteractive ?: true

    fun isDeviceLockedOrScreenOff(): Boolean {
        val interactive = powerManager?.isInteractive ?: true
        val locked = keyguardManager?.isKeyguardLocked ?: false
        return !interactive || locked
    }

    fun isDeviceInCall(): Boolean {
        val mode = audioManager?.mode ?: AudioManager.MODE_NORMAL
        return mode == AudioManager.MODE_IN_CALL || mode == AudioManager.MODE_IN_COMMUNICATION
    }

    fun readBatteryStatus(): BatteryStatus {
        val batteryIntent = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = batteryIntent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = batteryIntent?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
        val intentPercent = if (level >= 0 && scale > 0) {
            ((level * 100f) / scale.toFloat()).toInt().coerceIn(0, 100)
        } else {
            -1
        }
        val propPercent = batteryManager?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
            ?.takeIf { it in 0..100 } ?: -1
        val finalPercent = if (intentPercent >= 0) intentPercent else propPercent
        val status = batteryIntent?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val isCharging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
            status == BatteryManager.BATTERY_STATUS_FULL ||
            (batteryManager?.isCharging == true)
        return BatteryStatus(percent = finalPercent, isCharging = isCharging)
    }

    fun sampleCurrentForeground(
        nowMs: Long = System.currentTimeMillis(),
        assumeUnlocked: Boolean = false,
    ): ForegroundSample {
        val hasPerm = PermissionHelper.hasUsageAccess(context)
        val screenLocked = if (assumeUnlocked) false else isDeviceLockedOrScreenOff()
        val inCall = isDeviceInCall()

        if (screenLocked) {
            return ForegroundSample("", if (inCall) "On Call" else "Screen Locked", nowMs, true, inCall, hasPerm)
        }
        if (!hasPerm || usageStatsManager == null) {
            cachedForegroundPkg = ""
            cachedForegroundLabel = ""
            cachedForegroundOpenedAtMs = 0L
            cachedForegroundQueryEndMs = 0L
            return ForegroundSample("", "Usage Access Needed", nowMs, false, inCall, false)
        }

        val dayStart = startOfLocalDayMs(nowMs)
        val fullQueryStart = dayStart - SESSION_LOOKBACK_PAD_MS
        val canUseIncremental = cachedForegroundPkg.isNotBlank() &&
            cachedForegroundQueryEndMs in fullQueryStart until nowMs &&
            (nowMs - cachedForegroundQueryEndMs) <= 15 * 60_000L
        val queryStart = if (canUseIncremental) maxOf(fullQueryStart, cachedForegroundQueryEndMs - 10_000L) else fullQueryStart

        val events = usageStatsManager.queryEvents(queryStart, nowMs)
        val event = UsageEvents.Event()
        var activePackage = ""
        var activeTimestamp = 0L
        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            val isForeground = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                event.eventType == UsageEvents.Event.ACTIVITY_RESUMED || event.eventType == UsageEvents.Event.MOVE_TO_FOREGROUND
            } else {
                @Suppress("DEPRECATION")
                event.eventType == UsageEvents.Event.MOVE_TO_FOREGROUND
            }
            if (isForeground && !event.packageName.isNullOrBlank()) {
                val pkg = event.packageName
                if (isRealTrackablePackage(pkg, nowMs) && event.timeStamp >= activeTimestamp) {
                    activePackage = pkg
                    activeTimestamp = event.timeStamp
                }
            }
        }
        if (activePackage.isBlank() && canUseIncremental) {
            activePackage = cachedForegroundPkg
            activeTimestamp = cachedForegroundOpenedAtMs
        }
        if (activePackage.isBlank()) {
            return ForegroundSample("", "Standby", nowMs, false, inCall, true)
        }

        val label = if (activePackage == cachedForegroundPkg && cachedForegroundLabel.isNotBlank()) {
            cachedForegroundLabel
        } else {
            resolveFriendlyAppName(activePackage)
        }
        val openedAt = if (activePackage == cachedForegroundPkg && cachedForegroundOpenedAtMs in 1L..activeTimestamp) {
            if (activeTimestamp - cachedForegroundOpenedAtMs < 2_000L) cachedForegroundOpenedAtMs else activeTimestamp
        } else {
            activeTimestamp
        }
        cachedForegroundPkg = activePackage
        cachedForegroundLabel = label
        cachedForegroundOpenedAtMs = openedAt
        cachedForegroundQueryEndMs = nowMs
        return ForegroundSample(activePackage, label, openedAt, false, inCall, true)
    }

    fun compute24hScreenTimeAndRecents(
        nowMs: Long = System.currentTimeMillis(),
        forceRefresh: Boolean = false,
    ): ScreenTime24hSnapshot {
        if (!PermissionHelper.hasUsageAccess(context) || usageStatsManager == null) {
            return ScreenTime24hSnapshot()
        }
        val dayStart = startOfLocalDayMs(nowMs)
        cached24hSnapshot?.let { existing ->
            if (!forceRefresh && cachedDayStartMs == dayStart && (nowMs - cached24hTimeMs) in 0L until SNAPSHOT_CACHE_TTL_MS) {
                return existing
            }
        }

        val queryStart = dayStart - SESSION_LOOKBACK_PAD_MS
        val events = usageStatsManager.queryEvents(queryStart, nowMs)
        val event = UsageEvents.Event()
        val rawEvents = ArrayList<RawUsageEvent>()
        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            val pkg = event.packageName.orEmpty()
            val cls = event.className.orEmpty()
            when (event.eventType) {
                UsageEvents.Event.SCREEN_NON_INTERACTIVE, UsageEvents.Event.KEYGUARD_SHOWN ->
                    rawEvents.add(RawUsageEvent("", event.timeStamp, RawEventType.SCREEN_OFF))

                else -> {
                    val isShutdown = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && (
                        event.eventType == UsageEvents.Event.DEVICE_SHUTDOWN ||
                            event.eventType == UsageEvents.Event.DEVICE_STARTUP
                        )
                    if (isShutdown) {
                        rawEvents.add(RawUsageEvent("", event.timeStamp, RawEventType.SCREEN_OFF))
                        continue
                    }
                    val isFg = (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                        event.eventType == UsageEvents.Event.ACTIVITY_RESUMED) ||
                        @Suppress("DEPRECATION") (event.eventType == UsageEvents.Event.MOVE_TO_FOREGROUND)
                    val isBg = (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && (
                        event.eventType == UsageEvents.Event.ACTIVITY_PAUSED ||
                            event.eventType == UsageEvents.Event.ACTIVITY_STOPPED
                        )) ||
                        @Suppress("DEPRECATION") (event.eventType == UsageEvents.Event.MOVE_TO_BACKGROUND)

                    if (isFg && isRealTrackablePackage(pkg, nowMs)) {
                        rawEvents.add(RawUsageEvent(pkg, event.timeStamp, RawEventType.FOREGROUND, cls))
                    } else if (isBg && isRealTrackablePackage(pkg, nowMs)) {
                        rawEvents.add(RawUsageEvent(pkg, event.timeStamp, RawEventType.BACKGROUND, cls))
                    }
                }
            }
        }

        return aggregate24hUsageEvents(
            events = rawEvents,
            windowStartMs = dayStart,
            nowMs = nowMs,
            isScreenCurrentlyLocked = isDeviceLockedOrScreenOff(),
            labelResolver = ::resolveFriendlyAppName,
        ).also { result ->
            cached24hSnapshot = result
            cachedDayStartMs = dayStart
            cached24hTimeMs = nowMs
        }
    }

    fun resolveFriendlyAppName(packageName: String): String {
        if (packageName.isBlank()) return ""
        appLabelCache[packageName]?.let { return it }
        val resolved = try {
            val appInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getApplicationInfo(packageName, PackageManager.ApplicationInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                packageManager.getApplicationInfo(packageName, 0)
            }
            packageManager.getApplicationLabel(appInfo).toString()
        } catch (_: Exception) {
            // No QUERY_ALL_PACKAGES: fall back to the package name tail.
            packageName.substringAfterLast('.').replaceFirstChar { it.uppercase() }
        }
        appLabelCache[packageName] = resolved
        return resolved
    }

    private data class ActiveComponentSession(val packageName: String, val componentKey: String, val startMs: Long)

    companion object {
        const val TWENTY_FOUR_HOURS_MS = 24L * 60L * 60L * 1000L
        const val SESSION_LOOKBACK_PAD_MS = 8L * 60L * 60L * 1000L
        const val SNAPSHOT_CACHE_TTL_MS = 30_000L

        private val KNOWN_LAUNCHER_PACKAGES = setOf(
            "com.miui.home", "com.mi.android.globallauncher", "com.google.android.apps.nexuslauncher",
            "com.sec.android.app.launcher", "com.oppo.launcher", "com.oneplus.launcher", "com.vivo.launcher",
            "com.android.launcher3", "com.android.launcher", "com.nothing.launcher", "com.realme.launcher",
            "com.hihonor.android.launcher", "com.huawei.android.launcher", "com.motorola.launcher3",
            "com.teslacoilsw.launcher", "ch.deletescape.lawnchair.plah", "app.lawnchair",
            "com.microsoft.launcher", "bitpit.launcher",
        )

        private val EXCLUDED_SYSTEM_JUNK_PACKAGES = setOf(
            "android", "com.android.systemui", "com.android.keyguard", "com.android.intentresolver",
            "com.miui.resolver", "com.android.dreams.basic", "com.android.dreams.phototable",
            "com.android.wallpaper", "com.android.wallpaper.livepicker", "com.android.wallpaperbackup",
            "com.google.android.apps.wallpaper", "com.miui.android.fashiongallery", "com.mfashiongallery.emag",
            "com.miui.miwallpaper", "com.miui.aod", "com.samsung.android.app.aodservice",
            "com.samsung.android.app.dressroom", "com.oplus.aod", "com.oneplus.aod", "com.vivo.aod",
            "com.android.deskclock", "com.google.android.deskclock", "com.sec.android.app.clockpackage",
            "com.oneplus.deskclock", "com.coloros.alarmclock", "com.oplus.alarmclock", "com.vivo.alarmclock",
            "com.miui.securitycenter", "com.lbe.security.miui", "com.miui.powerkeeper", "com.miui.notification",
            "com.miui.freeform", "com.miui.screenshot", "com.google.android.permissioncontroller",
            "com.android.permissioncontroller", "com.android.packageinstaller", "com.google.android.packageinstaller",
            "com.google.android.gms", "com.android.captiveportallogin", "com.android.inputmethod.latin",
            "com.google.android.inputmethod.latin", "com.swiftkey.swiftkeyconfigurator", "com.touchtype.swiftkey",
            "com.samsung.android.honeyboard",
        )

        private val EXCLUDED_PACKAGE_TOKENS = listOf(
            "fashiongallery", "glance", "wallpaper", "keyguard", "systemui", "aodservice", ".aod",
            "deskclock", "clockpackage", "alarmclock", "screensaver", "dreams.", "permissioncontroller",
            "packageinstaller", "inputmethod", "screenshot", "captiveportal", "powerkeeper", "securitycenter",
        )

        fun startOfLocalDayMs(nowMs: Long): Long {
            val cal = Calendar.getInstance()
            cal.timeInMillis = nowMs
            cal.set(Calendar.HOUR_OF_DAY, 0)
            cal.set(Calendar.MINUTE, 0)
            cal.set(Calendar.SECOND, 0)
            cal.set(Calendar.MILLISECOND, 0)
            return cal.timeInMillis
        }

        fun isLauncherPackage(packageName: String, defaultLauncherPkg: String = ""): Boolean {
            val normalized = packageName.trim().lowercase(Locale.ROOT)
            if (normalized.isEmpty()) return false
            val normDefault = defaultLauncherPkg.trim().lowercase(Locale.ROOT)
            if (normDefault.isNotEmpty() && normalized == normDefault) return true
            if (normalized in KNOWN_LAUNCHER_PACKAGES) return true
            if ((normalized.endsWith(".launcher") || normalized.endsWith(".home")) &&
                !normalized.contains("wallpaper") && !normalized.contains("lockscreen")
            ) {
                return true
            }
            return false
        }

        fun isExcludedSystemJunkPackage(packageName: String, defaultLauncherPkg: String = ""): Boolean {
            val normalized = packageName.trim().lowercase(Locale.ROOT)
            if (normalized.isEmpty()) return true
            if (isLauncherPackage(normalized, defaultLauncherPkg)) return false
            if (normalized in EXCLUDED_SYSTEM_JUNK_PACKAGES) return true
            return EXCLUDED_PACKAGE_TOKENS.any { normalized.contains(it) }
        }

        fun mergeIntervalsDurationMs(intervals: List<Pair<Long, Long>>): Long {
            if (intervals.isEmpty()) return 0L
            val sorted = intervals.sortedWith(compareBy({ it.first }, { it.second }))
            var total = 0L
            var curStart = sorted[0].first
            var curEnd = sorted[0].second
            for (i in 1 until sorted.size) {
                val (s, e) = sorted[i]
                if (s <= curEnd) {
                    if (e > curEnd) curEnd = e
                } else {
                    total += (curEnd - curStart)
                    curStart = s
                    curEnd = e
                }
            }
            total += (curEnd - curStart)
            return total.coerceAtLeast(0L)
        }

        private fun sortOrder(type: RawEventType): Int = when (type) {
            RawEventType.BACKGROUND -> 0
            RawEventType.FOREGROUND -> 1
            RawEventType.SCREEN_OFF -> 2
        }

        fun aggregate24hUsageEvents(
            events: List<RawUsageEvent>,
            windowStartMs: Long,
            nowMs: Long,
            isScreenCurrentlyLocked: Boolean,
            labelResolver: (String) -> String,
        ): ScreenTime24hSnapshot {
            if (events.isEmpty() || nowMs <= windowStartMs) return ScreenTime24hSnapshot()
            val sorted = events.sortedWith(compareBy({ it.timestampMs }, { sortOrder(it.type) }))
            val activeComponents = LinkedHashMap<String, ActiveComponentSession>()
            val intervalsByPkg = LinkedHashMap<String, MutableList<Pair<Long, Long>>>()
            val allIntervals = ArrayList<Pair<Long, Long>>()
            val lastUsed = HashMap<String, Long>()
            val sessions = HashMap<String, Int>()

            fun recordClosedInterval(pkg: String, rawStartMs: Long, rawEndMs: Long) {
                val clampedStart = rawStartMs.coerceAtLeast(windowStartMs)
                val clampedEnd = rawEndMs.coerceAtMost(nowMs)
                if (clampedEnd > clampedStart) {
                    val pair = clampedStart to clampedEnd
                    intervalsByPkg.getOrPut(pkg) { ArrayList() }.add(pair)
                    allIntervals.add(pair)
                    lastUsed[pkg] = maxOf(lastUsed[pkg] ?: 0L, clampedEnd)
                }
            }

            fun closeAllActive(endMs: Long) {
                if (activeComponents.isEmpty()) return
                activeComponents.values.forEach { recordClosedInterval(it.packageName, it.startMs, endMs) }
                activeComponents.clear()
            }

            for (ev in sorted) {
                if (ev.timestampMs > nowMs) continue
                when (ev.type) {
                    RawEventType.FOREGROUND -> {
                        val pkg = ev.packageName
                        if (pkg.isBlank()) continue
                        val componentKey = "$pkg/${ev.className}"
                        if (!activeComponents.containsKey(componentKey)) {
                            val pkgAlreadyOpen = activeComponents.values.any { it.packageName == pkg }
                            if (!pkgAlreadyOpen) sessions[pkg] = (sessions[pkg] ?: 0) + 1
                            activeComponents[componentKey] = ActiveComponentSession(pkg, componentKey, ev.timestampMs)
                        }
                        lastUsed[pkg] = maxOf(lastUsed[pkg] ?: 0L, ev.timestampMs.coerceIn(windowStartMs, nowMs))
                    }
                    RawEventType.BACKGROUND -> {
                        val pkg = ev.packageName
                        if (pkg.isBlank()) continue
                        val cls = ev.className
                        if (cls.isNotBlank()) {
                            val removed = activeComponents.remove("$pkg/$cls") ?: activeComponents.remove("$pkg/")
                            if (removed != null) recordClosedInterval(removed.packageName, removed.startMs, ev.timestampMs)
                        } else {
                            val keys = activeComponents.entries.filter { it.value.packageName == pkg }.map { it.key }
                            keys.forEach { key ->
                                activeComponents.remove(key)?.let { recordClosedInterval(it.packageName, it.startMs, ev.timestampMs) }
                            }
                        }
                    }
                    RawEventType.SCREEN_OFF -> closeAllActive(ev.timestampMs)
                }
            }

            // An open session only counts while the device stays unlocked.
            if (activeComponents.isNotEmpty() && !isScreenCurrentlyLocked) closeAllActive(nowMs)

            val recentApps = intervalsByPkg.keys.union(sessions.keys).mapNotNull { pkg ->
                val dur = mergeIntervalsDurationMs(intervalsByPkg[pkg].orEmpty())
                val last = lastUsed[pkg] ?: 0L
                if (dur <= 0L && last < windowStartMs) return@mapNotNull null
                RecentAppUsage(pkg, labelResolver(pkg), dur, last, sessions[pkg] ?: 1)
            }.sortedByDescending { it.lastUsedAtMs }

            val windowSpan = (nowMs - windowStartMs).coerceAtLeast(0L)
            val totalMs = mergeIntervalsDurationMs(allIntervals).coerceAtMost(windowSpan)
            return ScreenTime24hSnapshot(totalScreenTimeMs = totalMs, recentApps = recentApps)
        }
    }
}
