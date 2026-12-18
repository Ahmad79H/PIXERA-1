package com.p7studio.pixora.engine

/**
 * Pure decision logic for a wake-up request.
 *
 * The same rules are used by the foreground service (which answers while it
 * runs) and by the keep-alive alarm (which answers after the whole app
 * process was killed), so both behave identically.
 */
object WakePolicy {

    data class Decision(
        val shouldWake: Boolean,
        val reason: String,
    )

    /**
     * Decides whether [myUid] has to answer a wake-up request.
     *
     *  * a request that was already answered is a confirmation, not a call,
     *  * a request this device sent is not a call for itself,
     *  * a request addressed to the other member is not ours,
     *  * a request older than the last handled one was already answered.
     */
    fun decide(
        fromUid: String,
        targetUid: String,
        requestAtMs: Long,
        myUid: String,
        lastHandledAtMs: Long,
        acknowledged: Boolean = false,
    ): Decision {
        if (acknowledged) return Decision(false, "already-acknowledged")
        if (fromUid.isBlank() || myUid.isBlank()) return Decision(false, "incomplete")
        if (fromUid == myUid) return Decision(false, "own-request")
        if (targetUid.isNotEmpty() && targetUid != myUid) {
            return Decision(false, "addressed-to-someone-else")
        }
        if (requestAtMs <= lastHandledAtMs) return Decision(false, "already-handled")
        return Decision(true, "wake-request")
    }
}
