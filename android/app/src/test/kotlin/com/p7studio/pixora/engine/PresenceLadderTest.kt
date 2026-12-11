package com.p7studio.pixora.engine

import org.junit.Assert.assertEquals
import org.junit.Test

class PresenceLadderTest {

    @Test
    fun `ladder backs off then tightens near the wake window`() {
        assertEquals(30 * 60_000L, PresencePinger.nextDelayMs(0, isCharging = false))
        assertEquals(60 * 60_000L, PresencePinger.nextDelayMs(1, isCharging = false))
        assertEquals(120 * 60_000L, PresencePinger.nextDelayMs(2, isCharging = false))
        assertEquals(120 * 60_000L, PresencePinger.nextDelayMs(3, isCharging = false))
        assertEquals(120 * 60_000L, PresencePinger.nextDelayMs(4, isCharging = false))
        assertEquals(30 * 60_000L, PresencePinger.nextDelayMs(5, isCharging = false))
        assertEquals(30 * 60_000L, PresencePinger.nextDelayMs(99, isCharging = false))
    }

    @Test
    fun `charging uses a short fixed interval`() {
        assertEquals(15 * 60_000L, PresencePinger.nextDelayMs(0, isCharging = true))
        assertEquals(15 * 60_000L, PresencePinger.nextDelayMs(7, isCharging = true))
    }

    @Test
    fun `negative attempts are treated as the first rung`() {
        assertEquals(30 * 60_000L, PresencePinger.nextDelayMs(-3, isCharging = false))
    }
}
