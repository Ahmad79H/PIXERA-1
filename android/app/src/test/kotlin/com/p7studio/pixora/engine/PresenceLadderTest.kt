package com.p7studio.pixora.engine

import org.junit.Assert.assertEquals
import org.junit.Test

class PresenceLadderTest {

    @Test
    fun `first locked ping lands inside five minutes`() {
        // Owner acceptance: a phone locked 30+ minutes must never look stale.
        // The old first rung was 30 minutes; the new one is 5.
        assertEquals(5 * 60_000L, PresencePinger.nextDelayMs(0, isCharging = false))
        assertEquals(10 * 60_000L, PresencePinger.nextDelayMs(1, isCharging = false))
        assertEquals(15 * 60_000L, PresencePinger.nextDelayMs(2, isCharging = false))
        assertEquals(15 * 60_000L, PresencePinger.nextDelayMs(3, isCharging = false))
        assertEquals(15 * 60_000L, PresencePinger.nextDelayMs(4, isCharging = false))
        assertEquals(30 * 60_000L, PresencePinger.nextDelayMs(5, isCharging = false))
        assertEquals(60 * 60_000L, PresencePinger.nextDelayMs(99, isCharging = false))
    }

    @Test
    fun `charging keeps a dense fixed interval`() {
        assertEquals(5 * 60_000L, PresencePinger.nextDelayMs(0, isCharging = true))
        assertEquals(5 * 60_000L, PresencePinger.nextDelayMs(7, isCharging = true))
    }

    @Test
    fun `negative attempts are treated as the first rung`() {
        assertEquals(5 * 60_000L, PresencePinger.nextDelayMs(-3, isCharging = false))
    }

    @Test
    fun `cumulative unplugged pings cover the first half hour densely`() {
        // Rung delays 5+10+15 = 30 min => at least 3 pings inside 30 minutes.
        var elapsed = 0L
        var pings = 0
        var attempt = 0
        while (elapsed <= 30 * 60_000L) {
            elapsed += PresencePinger.nextDelayMs(attempt, isCharging = false)
            if (elapsed <= 30 * 60_000L) pings++
            attempt++
        }
        assertEquals(3, pings)
    }
}