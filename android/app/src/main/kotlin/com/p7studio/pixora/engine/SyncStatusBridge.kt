package com.p7studio.pixora.engine

/**
 * Shared in-process status holder that the MethodChannel/EventChannel read.
 * Kept as a plain object so the service can update it without holding any
 * Flutter references.
 */
object SyncStatusBridge {
    @Volatile
    private var snapshot: Map<String, Any?> = defaultSnapshot()

    private fun defaultSnapshot(): Map<String, Any?> = linkedMapOf(
        "roomCode" to "",
        "isServiceRunning" to false,
        "isScreenLocked" to false,
        "isInCall" to false,
        "isSyncEnabled" to true,
        "currentAppLabel" to "",
        "currentPackage" to "",
        "appOpenedAtMs" to 0L,
        "batteryPercent" to (-1).toLong(),
        "isCharging" to false,
        "screenTime24hMs" to 0L,
        "lastSyncedAtMs" to 0L,
        "lastLocalUpdateAtMs" to 0L,
        "isOnline" to true,
        "hasUsagePermission" to true,
        "liveMode" to true,
        "serviceHeartbeatAtMs" to 0L,
        "keepAliveTickAtMs" to 0L,
        "serviceRestartCount" to 0,
        "lastStopReason" to "",
    )

    private val listeners = mutableSetOf<(Map<String, Any?>) -> Unit>()
    private val snapshotLock = Any()

    fun snapshot(): Map<String, Any?> = LinkedHashMap(snapshot)

    fun addListener(listener: (Map<String, Any?>) -> Unit) {
        synchronized(listeners) { listeners.add(listener) }
    }

    fun removeListener(listener: (Map<String, Any?>) -> Unit) {
        synchronized(listeners) { listeners.remove(listener) }
    }

    fun update(
        running: Boolean? = null,
        roomCode: String? = null,
        isScreenLocked: Boolean? = null,
        isInCall: Boolean? = null,
        isSyncEnabled: Boolean? = null,
        currentAppLabel: String? = null,
        currentPackage: String? = null,
        appOpenedAtMs: Long? = null,
        batteryPercent: Int? = null,
        isCharging: Boolean? = null,
        screenTime24hMs: Long? = null,
        lastSyncedAtMs: Long? = null,
        lastLocalUpdateAtMs: Long? = null,
        isOnline: Boolean? = null,
        hasUsagePermission: Boolean? = null,
        liveMode: Boolean? = null,
        serviceHeartbeatAtMs: Long? = null,
        keepAliveTickAtMs: Long? = null,
        serviceRestartCount: Int? = null,
        lastStopReason: String? = null,
    ) {
        val next = synchronized(snapshotLock) {
            val mutable = LinkedHashMap(snapshot)
            running?.let { mutable["isServiceRunning"] = it }
            roomCode?.let { mutable["roomCode"] = it }
            isScreenLocked?.let { mutable["isScreenLocked"] = it }
            isInCall?.let { mutable["isInCall"] = it }
            isSyncEnabled?.let { mutable["isSyncEnabled"] = it }
            currentAppLabel?.let { mutable["currentAppLabel"] = it }
            currentPackage?.let { mutable["currentPackage"] = it }
            appOpenedAtMs?.let { mutable["appOpenedAtMs"] = it }
            batteryPercent?.let { mutable["batteryPercent"] = it.toLong() }
            isCharging?.let { mutable["isCharging"] = it }
            screenTime24hMs?.let { mutable["screenTime24hMs"] = it }
            lastSyncedAtMs?.let { mutable["lastSyncedAtMs"] = it }
            lastLocalUpdateAtMs?.let { mutable["lastLocalUpdateAtMs"] = it }
            isOnline?.let { mutable["isOnline"] = it }
            hasUsagePermission?.let { mutable["hasUsagePermission"] = it }
            liveMode?.let { mutable["liveMode"] = it }
            serviceHeartbeatAtMs?.let { mutable["serviceHeartbeatAtMs"] = it }
            keepAliveTickAtMs?.let { mutable["keepAliveTickAtMs"] = it }
            serviceRestartCount?.let { mutable["serviceRestartCount"] = it }
            lastStopReason?.let { mutable["lastStopReason"] = it }
            if (mutable == snapshot) return
            snapshot = mutable
            mutable
        }
        val copy = synchronized(listeners) { listeners.toList() }
        copy.forEach { listener -> runCatching { listener(LinkedHashMap(next)) } }
    }
}
