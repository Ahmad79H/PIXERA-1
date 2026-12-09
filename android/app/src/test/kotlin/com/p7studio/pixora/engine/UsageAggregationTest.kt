package com.p7studio.pixora.engine

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class UsageAggregationTest {

    @Test
    fun `merges intervals clamps to the window and orders most recent first`() {
        val windowStart = 10_000L
        val now = 100_000L
        val events = listOf(
            RawUsageEvent("com.whatsapp", 5_000L, RawEventType.FOREGROUND),
            RawUsageEvent("com.whatsapp", 30_000L, RawEventType.BACKGROUND),
            RawUsageEvent("com.instagram.android", 40_000L, RawEventType.FOREGROUND),
            RawUsageEvent("", 60_000L, RawEventType.SCREEN_OFF),
            RawUsageEvent("com.android.chrome", 80_000L, RawEventType.FOREGROUND),
        )

        val snapshot = UsageTelemetryTracker.aggregate24hUsageEvents(
            events = events,
            windowStartMs = windowStart,
            nowMs = now,
            isScreenCurrentlyLocked = false,
            labelResolver = { it.substringAfterLast('.') },
        )

        assertEquals(60_000L, snapshot.totalScreenTimeMs)
        assertEquals(
            listOf("com.android.chrome", "com.instagram.android", "com.whatsapp"),
            snapshot.recentApps.map { it.packageName },
        )
        assertEquals(
            20_000L,
            snapshot.recentApps.first { it.packageName == "com.whatsapp" }.totalDurationMs,
        )
    }

    @Test
    fun `an open session counts only while the screen is unlocked`() {
        val now = 1_000_000L
        val windowStart = now - 3_600_000L
        val events = listOf(RawUsageEvent("com.b", now - 30_000L, RawEventType.FOREGROUND))

        val unlocked = UsageTelemetryTracker.aggregate24hUsageEvents(events, windowStart, now, false) { it }
        val locked = UsageTelemetryTracker.aggregate24hUsageEvents(events, windowStart, now, true) { it }

        assertEquals(30_000L, unlocked.totalScreenTimeMs)
        assertEquals(0L, locked.totalScreenTimeMs)
    }

    @Test
    fun `future events are ignored and a backwards window is empty`() {
        val now = 1_000_000L
        val events = listOf(
            RawUsageEvent("com.a", now - 10_000L, RawEventType.FOREGROUND),
            RawUsageEvent("com.future", now + 999_999L, RawEventType.FOREGROUND),
        )

        val snapshot = UsageTelemetryTracker.aggregate24hUsageEvents(events, now - 3_600_000L, now, false) { it }
        assertFalse(snapshot.recentApps.any { it.packageName == "com.future" })

        val backwards = UsageTelemetryTracker.aggregate24hUsageEvents(events, now, now - 3_600_000L, false) { it }
        assertEquals(0L, backwards.totalScreenTimeMs)
        assertTrue(backwards.recentApps.isEmpty())
    }

    @Test
    fun `activity handoff inside one package does not double count`() {
        val events = listOf(
            RawUsageEvent("com.whatsapp", 100_000L, RawEventType.FOREGROUND, "HomeActivity"),
            RawUsageEvent("com.whatsapp", 400_000L, RawEventType.FOREGROUND, "ConversationActivity"),
            RawUsageEvent("com.whatsapp", 400_050L, RawEventType.BACKGROUND, "HomeActivity"),
            RawUsageEvent("com.whatsapp", 1_900_000L, RawEventType.BACKGROUND, "ConversationActivity"),
        )

        val snapshot = UsageTelemetryTracker.aggregate24hUsageEvents(events, 0L, 3_600_000L, false) { it }

        assertEquals(1_800_000L, snapshot.totalScreenTimeMs)
        assertEquals(
            1_800_000L,
            snapshot.recentApps.first { it.packageName == "com.whatsapp" }.totalDurationMs,
        )
    }

    @Test
    fun `mergeIntervalsDurationMs merges overlaps and adjacent ranges`() {
        assertEquals(0L, UsageTelemetryTracker.mergeIntervalsDurationMs(emptyList()))
        assertEquals(10L, UsageTelemetryTracker.mergeIntervalsDurationMs(listOf(0L to 10L)))
        assertEquals(20L, UsageTelemetryTracker.mergeIntervalsDurationMs(listOf(0L to 10L, 5L to 20L)))
        assertEquals(20L, UsageTelemetryTracker.mergeIntervalsDurationMs(listOf(0L to 10L, 10L to 20L)))
        // Unsorted input: (0,10) and (5,15) merge to (0,15) = 15ms, plus the
        // disjoint (20,25) = 5ms. Total is 20ms, not 25ms -- the old expectation
        // double-counted the overlapping head instead of merging it.
        assertEquals(
            20L,
            UsageTelemetryTracker.mergeIntervalsDurationMs(listOf(20L to 25L, 0L to 10L, 5L to 15L)),
        )
        // A gap of exactly 1ms must not be merged away.
        assertEquals(
            16L,
            UsageTelemetryTracker.mergeIntervalsDurationMs(listOf(0L to 10L, 11L to 17L)),
        )
    }

    @Test
    fun `system junk filter keeps launchers and drops wallpaper clock and aod`() {
        assertTrue(UsageTelemetryTracker.isExcludedSystemJunkPackage("com.android.systemui"))
        assertTrue(UsageTelemetryTracker.isExcludedSystemJunkPackage("com.android.deskclock"))
        assertTrue(UsageTelemetryTracker.isExcludedSystemJunkPackage("com.miui.aod"))
        assertTrue(UsageTelemetryTracker.isExcludedSystemJunkPackage("com.miui.android.fashiongallery"))
        assertFalse(UsageTelemetryTracker.isExcludedSystemJunkPackage("com.android.launcher3"))
        assertFalse(UsageTelemetryTracker.isExcludedSystemJunkPackage("com.whatsapp"))
    }
}
