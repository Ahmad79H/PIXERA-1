package com.p7studio.pixora.engine

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SyncCadenceStateMachineTest {

    @Test
    fun `first tick publishes both slots`() {
        val sm = SyncCadenceStateMachine()
        sm.updateDeviceStats(batteryPercent = 80, isCharging = false, nowMs = 1_000L)
        sm.onForegroundAppSample("com.whatsapp", "WhatsApp", 1_000L, 1_000L, hasUsagePermission = true)

        val plan = sm.planNextPublish(
            nowMs = 1_000L,
            hasUsagePermission = true,
            memberCount = 1,
            forcePush = false,
            appSwitched = true,
        )

        assertTrue(plan.writeLive)
        assertTrue(plan.writeUsage)
    }

    @Test
    fun `unchanged tick writes nothing`() {
        val sm = SyncCadenceStateMachine()
        sm.updateDeviceStats(batteryPercent = 80, isCharging = false, nowMs = 1_000L)
        sm.onForegroundAppSample("com.whatsapp", "WhatsApp", 1_000L, 1_000L, hasUsagePermission = true)
        val first = sm.planNextPublish(1_000L, true, 1, false, true)
        sm.markPublished(1_000L, true, 1, first.writeLive, first.writeUsage)

        sm.onForegroundAppSample("com.whatsapp", "WhatsApp", 1_000L, 3_000L, hasUsagePermission = true)
        val idle = sm.planNextPublish(3_000L, true, 1, false, false)

        assertFalse(idle.shouldWriteAny)
    }

    @Test
    fun `live heartbeat refreshes the live slot only`() {
        val sm = SyncCadenceStateMachine()
        sm.updateDeviceStats(batteryPercent = 80, isCharging = false, nowMs = 1_000L)
        sm.onForegroundAppSample("com.whatsapp", "WhatsApp", 1_000L, 1_000L, hasUsagePermission = true)
        val first = sm.planNextPublish(1_000L, true, 1, false, true)
        sm.markPublished(1_000L, true, 1, first.writeLive, first.writeUsage)

        sm.onForegroundAppSample("com.whatsapp", "WhatsApp", 1_000L, 7_000L, hasUsagePermission = true)
        val heartbeat = sm.planNextPublish(7_000L, true, 1, false, false)

        assertTrue(heartbeat.writeLive)
        assertFalse(heartbeat.writeUsage)
    }

    @Test
    fun `app switch forces a usage write`() {
        val sm = SyncCadenceStateMachine()
        sm.updateDeviceStats(batteryPercent = 80, isCharging = false, nowMs = 1_000L)
        sm.onForegroundAppSample("com.whatsapp", "WhatsApp", 1_000L, 1_000L, hasUsagePermission = true)
        val first = sm.planNextPublish(1_000L, true, 1, false, true)
        sm.markPublished(1_000L, true, 1, first.writeLive, first.writeUsage)

        sm.onForegroundAppSample("com.instagram.android", "Instagram", 2_000L, 2_000L, hasUsagePermission = true)
        val switched = sm.planNextPublish(2_000L, true, 1, false, appSwitched = true)

        assertTrue(switched.writeUsage)
        assertTrue(switched.writeLive)
    }

    @Test
    fun `partner joining forces both writes`() {
        val sm = SyncCadenceStateMachine()
        sm.updateDeviceStats(batteryPercent = 80, isCharging = false, nowMs = 1_000L)
        sm.onForegroundAppSample("com.whatsapp", "WhatsApp", 1_000L, 1_000L, hasUsagePermission = true)
        val first = sm.planNextPublish(1_000L, true, 1, false, true)
        sm.markPublished(1_000L, true, 1, first.writeLive, first.writeUsage)

        val partnerJoined = sm.planNextPublish(2_000L, true, 2, false, false)

        assertTrue(partnerJoined.writeLive)
        assertTrue(partnerJoined.writeUsage)
    }

    @Test
    fun `battery change writes live but not usage`() {
        val sm = SyncCadenceStateMachine()
        sm.updateDeviceStats(batteryPercent = 80, isCharging = false, nowMs = 1_000L)
        sm.onForegroundAppSample("com.whatsapp", "WhatsApp", 1_000L, 1_000L, hasUsagePermission = true)
        val first = sm.planNextPublish(1_000L, true, 1, false, true)
        sm.markPublished(1_000L, true, 1, first.writeLive, first.writeUsage)

        sm.updateDeviceStats(batteryPercent = 79, isCharging = false, nowMs = 1_000L)
        val batteryTick = sm.planNextPublish(1_000L, true, 1, false, false)

        assertTrue(batteryTick.writeLive)
        assertFalse(batteryTick.writeUsage)
    }

    @Test
    fun `screen off pauses the loop and unlock does not force sync back on`() {
        val sm = SyncCadenceStateMachine()
        sm.setSyncEnabled(false, 1_000L)
        assertFalse(sm.shouldRunPeriodicLoop())

        sm.onScreenOff(2_000L)
        assertTrue(sm.isScreenLocked)
        assertFalse(sm.shouldRunPeriodicLoop())

        sm.onDeviceUnlocked(3_000L)
        assertFalse(sm.isScreenLocked)
        assertFalse("unlock must not override a pause", sm.isSyncEnabled)
        assertFalse(sm.shouldRunPeriodicLoop())
    }

    @Test
    fun `locked call keeps call state and reverts to locked after hangup`() {
        val sm = SyncCadenceStateMachine()
        sm.onForegroundAppSample("com.whatsapp", "WhatsApp", 2_000_000L, 2_000_000L, hasUsagePermission = true)

        val lockedCall = sm.onScreenOff(2_005_000L, isInCall = true)
        assertTrue(lockedCall.isScreenLocked)
        assertTrue(lockedCall.isInCall)
        assertEquals("WhatsApp", lockedCall.appLabel)

        assertTrue(sm.updateCallState(inCall = false, nowMs = 2_030_000L))
        val afterHangUp = sm.buildLivePayload(2_030_000L, hasUsagePermission = true)
        assertTrue(afterHangUp.isScreenLocked)
        assertFalse(afterHangUp.isInCall)
        assertEquals("Screen Locked", afterHangUp.appLabel)
    }

    @Test
    fun `backoff grows 6 12 24 and is capped`() {
        assertEquals(6_000L, SyncCadenceStateMachine.computeRetryDelayMs(0, 0.0))
        assertEquals(6_000L, SyncCadenceStateMachine.computeRetryDelayMs(1, 0.0))
        assertEquals(12_000L, SyncCadenceStateMachine.computeRetryDelayMs(2, 0.0))
        assertEquals(24_000L, SyncCadenceStateMachine.computeRetryDelayMs(3, 0.0))
        assertEquals(24_000L, SyncCadenceStateMachine.computeRetryDelayMs(8, 0.0))
        assertEquals(24_000L, SyncCadenceStateMachine.computeRetryDelayMs(Int.MAX_VALUE, 0.0))
        assertTrue(SyncCadenceStateMachine.computeRetryDelayMs(2, 1.0) > 12_000L)
        assertTrue(SyncCadenceStateMachine.computeRetryDelayMs(2, -1.0) < 12_000L)
        assertTrue(SyncCadenceStateMachine.computeRetryDelayMs(2, 5.0) <= SyncCadenceStateMachine.MAX_RETRY_MS)
    }
}
