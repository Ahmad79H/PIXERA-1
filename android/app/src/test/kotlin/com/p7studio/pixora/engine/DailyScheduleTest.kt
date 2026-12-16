package com.p7studio.pixora.engine

import java.util.Calendar
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class DailyScheduleTest {

    private fun at(year: Int, month: Int, day: Int, hour: Int, minute: Int = 0): Long {
        val calendar = Calendar.getInstance()
        calendar.clear()
        calendar.set(year, month, day, hour, minute, 0)
        return calendar.timeInMillis
    }

    @Test
    fun `the four windows are midnight, six, noon and six pm`() {
        assertEquals(listOf(0, 6, 12, 18), DailySchedule.HOURS.toList())
    }

    @Test
    fun `a later hour today is scheduled today`() {
        val now = at(2026, Calendar.DECEMBER, 16, 10)
        val next = DailySchedule.nextTriggerAt(12, now)
        val calendar = Calendar.getInstance().apply { timeInMillis = next }
        assertEquals(16, calendar.get(Calendar.DAY_OF_MONTH))
        assertEquals(12, calendar.get(Calendar.HOUR_OF_DAY))
        assertEquals(0, calendar.get(Calendar.MINUTE))
    }

    @Test
    fun `an earlier hour rolls over to tomorrow`() {
        val now = at(2026, Calendar.DECEMBER, 16, 10)
        val next = DailySchedule.nextTriggerAt(6, now)
        val calendar = Calendar.getInstance().apply { timeInMillis = next }
        assertEquals(17, calendar.get(Calendar.DAY_OF_MONTH))
        assertEquals(6, calendar.get(Calendar.HOUR_OF_DAY))
    }

    @Test
    fun `an exact hit rolls forward instead of firing twice`() {
        val now = at(2026, Calendar.DECEMBER, 16, 12)
        val next = DailySchedule.nextTriggerAt(12, now)
        val calendar = Calendar.getInstance().apply { timeInMillis = next }
        assertEquals(17, calendar.get(Calendar.DAY_OF_MONTH))
        assertEquals(12, calendar.get(Calendar.HOUR_OF_DAY))
    }

    @Test
    fun `the next wake-up is the earliest window`() {
        val now = at(2026, Calendar.DECEMBER, 16, 13)
        val next = DailySchedule.nextWakeupAt(now)
        val calendar = Calendar.getInstance().apply { timeInMillis = next }
        assertEquals(18, calendar.get(Calendar.HOUR_OF_DAY))
        assertEquals(16, calendar.get(Calendar.DAY_OF_MONTH))

        val later = at(2026, Calendar.DECEMBER, 16, 23)
        val nextMidnight = Calendar.getInstance().apply { timeInMillis = DailySchedule.nextWakeupAt(later) }
        assertEquals(0, nextMidnight.get(Calendar.HOUR_OF_DAY))
        assertEquals(17, nextMidnight.get(Calendar.DAY_OF_MONTH))
    }

    @Test
    fun `every window is in the future`() {
        val now = at(2026, Calendar.DECEMBER, 16, 10)
        for (hour in DailySchedule.HOURS) {
            assertTrue(DailySchedule.nextTriggerAt(hour, now) > now)
        }
    }
}
