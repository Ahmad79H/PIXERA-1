package com.p7studio.pixora.engine

import android.app.AppOpsManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings

/** Permission probes + exact settings intents used by the permission gate. */
object PermissionHelper {

    fun hasUsageAccess(context: Context): Boolean {
        val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as? AppOpsManager ?: return false
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            appOps.unsafeCheckOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                android.os.Process.myUid(),
                context.packageName,
            )
        } else {
            @Suppress("DEPRECATION")
            appOps.checkOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                android.os.Process.myUid(),
                context.packageName,
            )
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    fun isBatteryOptimizationIgnored(context: Context): Boolean {
        val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return true
        return pm.isIgnoringBatteryOptimizations(context.packageName)
    }

    fun areNotificationsEnabled(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < 24) return true
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? android.app.NotificationManager
        return manager?.areNotificationsEnabled() == true
    }

    /** Called only from the visible permission UI; returns the new OS state. */
    fun requestNotificationPermission(): Boolean {
        if (Build.VERSION.SDK_INT < 33) return true
        val activity = ActivityHelper.current ?: return false
        return if (androidx.core.content.ContextCompat.checkSelfPermission(
                activity, android.Manifest.permission.POST_NOTIFICATIONS,
            ) == android.content.pm.PackageManager.PERMISSION_GRANTED
        ) {
            true
        } else {
            activity.requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 7301)
            false
        }
    }

    fun openUsageAccessSettings(context: Context) {
        val intent = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        safeStart(context, intent) {
            safeStart(context, Intent(Settings.ACTION_SETTINGS).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }) {}
        }
    }

    fun openBatteryOptimizationSettings(context: Context) {
        // Let the user review/change the app's battery restriction in system
        // settings. Do not demand the unrestricted exemption: alarms and FGS
        // must also behave correctly when the normal optimization is enabled.
        val intent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        safeStart(context, intent) {
            safeStart(context, Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:${context.packageName}")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }) {
                safeStart(context, Intent(Settings.ACTION_SETTINGS).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }) {}
            }
        }
    }

    fun openNotificationSettings(context: Context) {
        val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
            putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        safeStart(context, intent) {
            safeStart(context, Intent(Settings.ACTION_SETTINGS).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }) {}
        }
    }

    /**
     * Asks for a real battery-optimization exemption (one tap instead of
     * hunting through the system list). Without it Android puts the app into
     * Doze / App Standby and the sync silently dies after a few hours.
     *
     * Returns true when the exemption is already granted.
     */
    fun requestBatteryOptimizationExemption(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        if (isBatteryOptimizationIgnored(context)) return true
        val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return false
        val intent = Intent(
            Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
            Uri.parse("package:${context.packageName}"),
        )
        return try {
            context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            false
        } catch (_: Exception) {
            safeStart(context, Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }) {}
            false
        }
    }

    /** Exact alarms keep the keep-alive ladder punctual through Doze. */
    fun canScheduleExactAlarms(context: Context): Boolean =
        KeepAliveReceiver.canScheduleExactAlarms(context)

    fun openExactAlarmSettings(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                data = Uri.parse("package:${context.packageName}")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            safeStart(context, intent) { openAppDetails(context) }
            return
        }
        openAppDetails(context)
    }

    fun openAppDetails(context: Context) {
        safeStart(context, Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
            data = Uri.parse("package:${context.packageName}")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }) {}
    }

    /**
     * OEM auto-start screens are not part of the Android SDK and differ per
     * vendor. The best we can do is try the known component names and fall
     * back to the app details page.
     */
    fun openAutoStartSettings(context: Context): Boolean {
        val candidates = listOf(
            "com.miui.securitycenter" to "com.miui.permcenter.autostart.AutoStartManagementActivity",
            "com.huawei.systemmanager" to "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
            "com.coloros.safecenter" to "com.coloros.safecenter.permission.startup.StartupAppListActivity",
            "com.coloros.safecenter" to "com.coloros.safecenter.startupapp.StartupAppListActivity",
            "com.oppo.safe" to "com.oppo.safe.permission.startup.StartupAppListActivity",
            "com.iqoo.secure" to "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity",
            "com.vivo.permissionmanager" to "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
            "com.letv.android.letvsafe" to "com.letv.android.letvsafe.AutobootManageActivity",
            "com.asus.mobilemanager" to "com.asus.mobilemanager.autostart.AutoStartActivity",
            "com.samsung.android.lool" to "com.samsung.android.sm.ui.battery.BatteryActivity",
        )
        for ((pkg, cls) in candidates) {
            try {
                val intent = Intent().apply {
                    component = android.content.ComponentName(pkg, cls)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(intent)
                return true
            } catch (_: Exception) {
                // Try the next vendor entry.
            }
        }
        openAppDetails(context)
        return false
    }

    /** True when the device is currently unlocked (keyguard dismissed). */
    fun isDeviceUnlocked(context: Context): Boolean {
        val km = context.getSystemService(Context.KEYGUARD_SERVICE) as? android.app.KeyguardManager
        val interactive = (context.getSystemService(Context.POWER_SERVICE) as? PowerManager)?.isInteractive ?: true
        if (!interactive) return false
        return !(km?.isKeyguardLocked ?: false)
    }

    /**
     * The permissions the app cannot work without.
     *
     * The user asked for a hard rule: no permission, no app. The native engine
     * enforces the same list as the Flutter gate, so a blocked-by-permission
     * account cannot keep a room alive in the background either.
     *
     *  * `usage_access` — without it the engine cannot see the foreground app.
     *  * `battery_optimization` — without it Android freezes the process.
     *  * `live_mode` — continuous mode has to be on.
     *
     * Exact alarms are not on this list: the keep-alive ladder uses
     * `setAlarmClock`, which needs no permission.
     */
    fun missingRequiredPermissions(context: Context): List<String> {
        val missing = ArrayList<String>(3)
        if (!hasUsageAccess(context)) missing.add("usage_access")
        if (!isBatteryOptimizationIgnored(context)) missing.add("battery_optimization")
        if (!SyncPrefs(context).liveMode) missing.add("live_mode")
        return missing
    }

    private inline fun safeStart(context: Context, intent: Intent, fallback: () -> Unit) {
        try {
            context.startActivity(intent)
        } catch (_: Exception) {
            fallback()
        }
    }
}
