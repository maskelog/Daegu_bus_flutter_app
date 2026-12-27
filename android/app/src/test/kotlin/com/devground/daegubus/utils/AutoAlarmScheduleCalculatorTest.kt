package com.devground.daegubus.utils

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar

class AutoAlarmScheduleCalculatorTest {
    @Test
    fun skipsBoth2027SubstituteMondaysEvenWithNoCachedDates() {
        fun time(month: Int, day: Int, hour: Int) = Calendar.getInstance().apply {
            clear()
            set(2027, month, day, hour, 0, 0)
        }.timeInMillis

        val weekdays = intArrayOf(1, 2, 3, 4, 5)
        for ((month, monday) in listOf(Calendar.MAY to 3, Calendar.JULY to 19)) {
            val now = time(month, monday, 6)
            fun next(exclude: Boolean, dates: Set<String> = emptySet()) =
                AutoAlarmScheduleCalculator.findNextTargetTime(
                    now, 7, 0, weekdays, dates, exclude,
                )

            assertEquals(time(month, monday + 1, 7), next(true))
            assertEquals(time(month, monday, 7), next(false))

            val tuesday = HolidayGate.scheduledDateKey(time(month, monday + 1, 7))
            // May 5 is already Children's Day in normal data. Verify the
            // scheduler respects a user exception independently of its cache.
            assertEquals(time(month, monday + 2, 7), next(true, setOf(tuesday)))
            assertEquals(time(month, monday, 7), next(false, setOf(tuesday)))
            assertFalse(HolidayGate.shouldSkipDate(tuesday, true, emptySet()))
            assertTrue(HolidayGate.shouldSkipDate(tuesday, true, setOf(tuesday)))
        }
    }

    @Test
    fun formerHolidayNameFilterDoesNotHideRestoredHolidays() {
        for (name in listOf("대체공휴일(노동절)", "대체공휴일(제헌절)", "근로자의 날")) {
            assertFalse(HolidayGate.isPublicHolidayName(name, 2025))
            assertTrue(HolidayGate.isPublicHolidayName(name, 2027))
        }
        assertFalse(HolidayGate.isConfirmedHoliday("2025-05-01"))
        assertFalse(HolidayGate.isConfirmedHoliday("2025-07-17"))
        assertTrue(HolidayGate.isConfirmedHoliday("2026-05-01"))
        assertTrue(HolidayGate.isConfirmedHoliday("2026-07-17"))
    }

    @Test
    fun schedulesNextMorningFromPreviousEvening() {
        val now = Calendar.getInstance().apply {
            set(2026, Calendar.JANUARY, 14, 20, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val target = AutoAlarmScheduleCalculator.findNextTargetTime(
            nowMillis = now.timeInMillis,
            hour = 7,
            minute = 0,
            repeatDays = intArrayOf(4),
        )

        val expected = Calendar.getInstance().apply {
            set(2026, Calendar.JANUARY, 15, 7, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }
        assertEquals(expected.timeInMillis, target)
    }

    @Test
    fun tracksFiveMinutesBeforeTargetAlarm() {
        val target = Calendar.getInstance().apply {
            set(2026, Calendar.JANUARY, 15, 7, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val now = Calendar.getInstance().apply {
            set(2026, Calendar.JANUARY, 14, 20, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }

        val trackingStart = AutoAlarmScheduleCalculator.trackingStartTime(
            targetTimeMillis = target.timeInMillis,
            nowMillis = now.timeInMillis,
        )

        val expected = Calendar.getInstance().apply {
            set(2026, Calendar.JANUARY, 15, 6, 55, 0)
            set(Calendar.MILLISECOND, 0)
        }
        assertEquals(expected.timeInMillis, trackingStart)
    }

    @Test
    fun lateDeliveryUsesTargetAlarmTimeNotEarlyTrackingTime() {
        val target = Calendar.getInstance().apply {
            set(2026, Calendar.JANUARY, 15, 7, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val trackingStart = Calendar.getInstance().apply {
            set(2026, Calendar.JANUARY, 15, 6, 55, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val deliveredAt = Calendar.getInstance().apply {
            set(2026, Calendar.JANUARY, 15, 7, 11, 0)
            set(Calendar.MILLISECOND, 0)
        }

        assertTrue(
            AutoAlarmScheduleCalculator.shouldStartDeliveredAlarm(
                nowMillis = deliveredAt.timeInMillis,
                scheduledTrackingTimeMillis = trackingStart.timeInMillis,
                targetAlarmTimeMillis = target.timeInMillis,
            )
        )
    }

    @Test
    fun skipsVeryOldAlarmDelivery() {
        val target = Calendar.getInstance().apply {
            set(2026, Calendar.JANUARY, 15, 7, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val deliveredAt = Calendar.getInstance().apply {
            set(2026, Calendar.JANUARY, 15, 10, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }

        assertFalse(
            AutoAlarmScheduleCalculator.shouldStartDeliveredAlarm(
                nowMillis = deliveredAt.timeInMillis,
                scheduledTrackingTimeMillis = target.timeInMillis,
                targetAlarmTimeMillis = target.timeInMillis,
            )
        )
    }

    @Test
    fun chainingAfterEarlyTrackingSkipsTheOccurrenceThatJustFired() {
        val deliveredTarget = Calendar.getInstance().apply {
            set(2026, Calendar.JULY, 28, 17, 35, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val deliveredAt = Calendar.getInstance().apply {
            set(2026, Calendar.JULY, 28, 17, 30, 0)
            set(Calendar.MILLISECOND, 0)
        }

        val nextTarget = AutoAlarmScheduleCalculator.findNextTargetTimeAfterOccurrence(
            nowMillis = deliveredAt.timeInMillis,
            deliveredTargetTimeMillis = deliveredTarget.timeInMillis,
            hour = 17,
            minute = 35,
            repeatDays = intArrayOf(2, 3),
        )

        val expected = Calendar.getInstance().apply {
            set(2026, Calendar.JULY, 29, 17, 35, 0)
            set(Calendar.MILLISECOND, 0)
        }
        assertEquals(expected.timeInMillis, nextTarget)
    }

    @Test
    fun startedOccurrenceMovesToTheNextDayInsteadOfRestarting() {
        fun time(day: Int, hour: Int, minute: Int) = Calendar.getInstance().apply {
            clear()
            set(2026, Calendar.JANUARY, day, hour, minute, 0)
        }.timeInMillis
        val everyDay = intArrayOf(1, 2, 3, 4, 5, 6, 7)
        val started = time(14, 11, 0)

        assertTrue(AutoAlarmScheduleCalculator.isSameOccurrence(started, started))
        assertFalse(AutoAlarmScheduleCalculator.isSameOccurrence(started, 0L))
        assertFalse(AutoAlarmScheduleCalculator.isSameOccurrence(time(14, 11, 10), started))
        assertFalse(AutoAlarmScheduleCalculator.isSameOccurrence(time(15, 11, 0), started))
        assertEquals(
            time(15, 11, 0),
            AutoAlarmScheduleCalculator.findNextTargetTimeAfterOccurrence(
                time(14, 10, 59), started, 11, 0, everyDay,
            ),
        )
    }
}
