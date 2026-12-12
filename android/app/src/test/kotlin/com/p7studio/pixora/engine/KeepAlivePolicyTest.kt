package com.p7studio.pixora.engine

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class KeepAlivePolicyTest {

    private val now = 1_000_000L

    @Test
    fun `no session means nothing to keep alive`() {
        val decision = KeepAlivePolicy.decide(
            hasActiveSession = false,
            liveMode = true,
            heartbeatAtMs = now - 10 * 60_000L,
            nowMs = now,
        )
        assertEquals(KeepAlivePolicy.Action.IDLE, decision.action)
    }

    @Test
    fun `a fresh heartbeat means the engine is alive`() {
        val decision = KeepAlivePolicy.decide(
            hasActiveSession = true,
            liveMode = true,
            heartbeatAtMs = now - 5_000L,
            nowMs = now,
        )
        assertEquals(KeepAlivePolicy.Action.IDLE, decision.action)
        assertEquals(5_000L, decision.heartbeatAgeMs)
    }

    @Test
    fun `a silent engine is restarted after two missed minutes`() {
        val decision = KeepAlivePolicy.decide(
            hasActiveSession = true,
            liveMode = true,
            heartbeatAtMs = now - 5 * 60_000L,
            nowMs = now,
        )
        assertEquals(KeepAlivePolicy.Action.RESTART, decision.action)
    }

    @Test
    fun `a late heartbeat is only nudged in continuous mode`() {
        val live = KeepAlivePolicy.decide(
            hasActiveSession = true,
            liveMode = true,
            heartbeatAtMs = now - 60_000L,
            nowMs = now,
        )
        assertEquals(KeepAlivePolicy.Action.NUDGE, live.action)

        val eco = KeepAlivePolicy.decide(
            hasActiveSession = true,
            liveMode = false,
            heartbeatAtMs = now - 60_000L,
            nowMs = now,
        )
        assertEquals(KeepAlivePolicy.Action.IDLE, eco.action)
    }

    @Test
    fun `a dead process is always restarted`() {
        val decision = KeepAlivePolicy.decide(
            hasActiveSession = true,
            liveMode = true,
            heartbeatAtMs = now - 2_000L,
            nowMs = now,
            processAlive = false,
        )
        assertEquals(KeepAlivePolicy.Action.RESTART, decision.action)
    }

    @Test
    fun `a live but quiet process is only nudged`() {
        val decision = KeepAlivePolicy.decide(
            hasActiveSession = true,
            liveMode = true,
            heartbeatAtMs = now - 10 * 60_000L,
            nowMs = now,
            processAlive = true,
        )
        assertEquals(KeepAlivePolicy.Action.NUDGE, decision.action)
    }

    @Test
    fun `a restart is retried quickly`() {
        assertTrue(KeepAlivePolicy.nextDelayMs(KeepAlivePolicy.Action.RESTART) < KeepAlivePolicy.TICK_INTERVAL_MS)
        assertEquals(
            KeepAlivePolicy.TICK_INTERVAL_MS,
            KeepAlivePolicy.nextDelayMs(KeepAlivePolicy.Action.IDLE),
        )
    }
}
