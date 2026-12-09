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
    )

    private val listeners = mutableSetOf<(Map<String, Any?>) -> Unit>()

    fun snapshot(): Map<String, Any?> = LinkedHashMap(snapshot)

    fun addListener(listener: (Map<String, Any?>) -> Unit) {
        synchronized(listeners) { listeners.add(listener) }
    }

    fun removeListener(listener: (Map<String, Any?>) -> Unit) {
        synchronized(listeners) { listeners.remove(listener) }
    }

    fun update(
        running: Boolean? = null,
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
    ) {
        val next = LinkedHashMap(snapshot)
        running?.let { next["isServiceRunning"] = it }
        isScreenLocked?.let { next["isScreenLocked"] = it }
        isInCall?.let { next["isInCall"] = it }
        isSyncEnabled?.let { next["isSyncEnabled"] = it }
        currentAppLabel?.let { next["currentAppLabel"] = it }
        currentPackage?.let { next["currentPackage"] = it }
        appOpenedAtMs?.let { next["appOpenedAtMs"] = it }
        batteryPercent?.let { next["batteryPercent"] = it.toLong() }
        isCharging?.let { next["isCharging"] = it }
        screenTime24hMs?.let { next["screenTime24hMs"] = it }
        lastSyncedAtMs?.let { next["lastSyncedAtMs"] = it }
        lastLocalUpdateAtMs?.let { next["lastLocalUpdateAtMs"] = it }
        isOnline?.let { next["isOnline"] = it }
        if (next == snapshot) return
        snapshot = next
        val copy = synchronized(listeners) { listeners.toList() }
        copy.forEach { listener -> runCatching { listener(LinkedHashMap(next)) } }
    }
}
