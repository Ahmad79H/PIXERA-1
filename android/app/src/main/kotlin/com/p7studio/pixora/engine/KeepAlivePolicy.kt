package com.p7studio.pixora.engine

/**
 * Pure decision logic for the background keep-alive alarm.
 *
 * The alarm is the only component that survives a full process death, so it
 * is the last line of defence for "the engine died while I was asleep". All
 * decisions are pure so they can be unit tested without a device.
 */
object KeepAlivePolicy {

    /** The alarm fires about every minute while a room session is active. */
    const val TICK_INTERVAL_MS = 60_000L

    /**
     * The service writes a heartbeat on every tick. Two missed minutes means
     * the process is gone (OEM kill, low memory, crash) and the service has
     * to be started again.
     */
    const val HEARTBEAT_STALE_MS = 120_000L

    /** A heartbeat newer than this means the service is demonstrably alive. */
    const val HEARTBEAT_FRESH_MS = 30_000L

    enum class Action {
        /** Nothing to do: no session, or the service is provably alive. */
        IDLE,

        /** The service died: start it again and count the resurrection. */
        RESTART,

        /** The service is alive but silent: nudge it to publish a heartbeat. */
        NUDGE,
    }

    data class Decision(
        val action: Action,
        val heartbeatAgeMs: Long,
        val reason: String,
    )

    fun decide(
        hasActiveSession: Boolean,
        liveMode: Boolean,
        heartbeatAtMs: Long,
        nowMs: Long,
        processAlive: Boolean? = null,
    ): Decision {
        if (!hasActiveSession) {
            return Decision(Action.IDLE, 0L, "no-session")
        }
        if (processAlive == false) {
            // The process that owned the engine is gone: only a restart can
            // bring the room back. This is the OEM-kill / low-memory case.
            return Decision(Action.RESTART, 0L, "process-dead")
        }
        if (heartbeatAtMs <= 0L) {
            // The service never reported in (fresh install or a restart that
            // happened before the first tick). Give it one grace period.
            return Decision(Action.IDLE, Long.MAX_VALUE, "no-heartbeat-yet")
        }
        val age = (nowMs - heartbeatAtMs).coerceAtLeast(0L)
        if (age <= HEARTBEAT_FRESH_MS) {
            return Decision(Action.IDLE, age, "alive")
        }
        if (processAlive == true) {
            // The process is alive but quiet: it is most likely asleep in
            // Doze. Ask it to publish instead of killing it.
            return Decision(Action.NUDGE, age, "quiet")
        }
        if (age >= HEARTBEAT_STALE_MS) {
            return Decision(Action.RESTART, age, "heartbeat-stale")
        }
        return if (liveMode) {
            Decision(Action.NUDGE, age, "heartbeat-late")
        } else {
            Decision(Action.IDLE, age, "heartbeat-late")
        }
    }

    /** Delay until the next tick, tightened right after a restart. */
    fun nextDelayMs(action: Action): Long = when (action) {
        Action.RESTART -> 20_000L
        Action.NUDGE -> 30_000L
        Action.IDLE -> TICK_INTERVAL_MS
    }
}
