package com.p7studio.pixora.engine

import java.util.Calendar

/**
 * The four daily wake-up windows (00:00, 06:00, 12:00, 18:00 local time).
 *
 * Pure computation, no Android types, so it can be unit tested.
 */
object DailySchedule {

    /** The wake-up hours (local wall clock). */
    val HOURS: IntArray = intArrayOf(0, 6, 12, 18)

    /**
     * The next occurrence of [hour] at or after [now].
     *
     * When the current time is exactly on the hour, the next day is used: the
     * alarm for that moment has just fired (or is about to), so the schedule
     * rolls forward instead of firing twice in a row.
     */
    fun nextTriggerAt(hour: Int, now: Long): Long {
        val calendar = Calendar.getInstance()
        calendar.timeInMillis = now
        calendar.set(Calendar.HOUR_OF_DAY, hour)
        calendar.set(Calendar.MINUTE, 0)
        calendar.set(Calendar.SECOND, 0)
        calendar.set(Calendar.MILLISECOND, 0)
        if (calendar.timeInMillis <= now) {
            calendar.add(Calendar.DAY_OF_YEAR, 1)
        }
        return calendar.timeInMillis
    }

    /** The earliest of the four windows — the next wake-up. */
    fun nextWakeupAt(now: Long): Long = HOURS.minOf { nextTriggerAt(it, now) }

}
