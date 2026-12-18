package com.p7studio.pixora.engine

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WakePolicyTest {

    @Test
    fun `a fresh request for me is answered`() {
        val decision = WakePolicy.decide(
            fromUid = "partner",
            targetUid = "me",
            requestAtMs = 1_000L,
            myUid = "me",
            lastHandledAtMs = 0L,
        )
        assertTrue(decision.shouldWake)
        assertEquals("wake-request", decision.reason)
    }

    @Test
    fun `a request without a target is answered`() {
        val decision = WakePolicy.decide(
            fromUid = "partner",
            targetUid = "",
            requestAtMs = 1_000L,
            myUid = "me",
            lastHandledAtMs = 0L,
        )
        assertTrue(decision.shouldWake)
    }

    @Test
    fun `my own request is not a call for me`() {
        val decision = WakePolicy.decide(
            fromUid = "me",
            targetUid = "partner",
            requestAtMs = 1_000L,
            myUid = "me",
            lastHandledAtMs = 0L,
        )
        assertFalse(decision.shouldWake)
        assertEquals("own-request", decision.reason)
    }

    @Test
    fun `a request addressed to the other member is ignored`() {
        val decision = WakePolicy.decide(
            fromUid = "partner",
            targetUid = "somebody-else",
            requestAtMs = 1_000L,
            myUid = "me",
            lastHandledAtMs = 0L,
        )
        assertFalse(decision.shouldWake)
    }

    @Test
    fun `an already handled request is not answered twice`() {
        val decision = WakePolicy.decide(
            fromUid = "partner",
            targetUid = "me",
            requestAtMs = 1_000L,
            myUid = "me",
            lastHandledAtMs = 1_000L,
        )
        assertFalse(decision.shouldWake)
        assertEquals("already-handled", decision.reason)
    }

    @Test
    fun `an acknowledged request is a confirmation and not a call`() {
        val decision = WakePolicy.decide(
            fromUid = "partner",
            targetUid = "me",
            requestAtMs = 5_000L,
            myUid = "me",
            lastHandledAtMs = 0L,
            acknowledged = true,
        )
        assertFalse(decision.shouldWake)
        assertEquals("already-acknowledged", decision.reason)
    }
}
