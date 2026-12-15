package com.caffeinateddev.holybeans

import java.time.LocalDateTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class FreezeScheduleTest {
    private val first = LocalDateTime.of(2026, 3, 28, 10, 0)

    @Test fun firstAndOneOff() {
        for (hours in FreezeSchedule.intervals) {
            assertEquals(first, FreezeSchedule.next(first, hours, first.minusMinutes(1)))
        }
        assertNull(FreezeSchedule.next(first, 0, first))
        assertNull(FreezeSchedule.next(first, 0, first.plusDays(2)))
    }

    @Test fun dailyAndAlternateDaysSkipMissedSlots() {
        assertEquals(first.plusDays(1), FreezeSchedule.next(first, 24, first))
        assertEquals(first.plusDays(2), FreezeSchedule.next(first, 48, first.plusDays(1)))
        assertEquals(first.plusDays(30), FreezeSchedule.next(first, 48, first.plusDays(29)))
        assertEquals(first.plusDays(31), FreezeSchedule.next(first, 24, first.plusDays(31).minusMinutes(1)))
    }

    @Test fun shortIntervalsAndDelayedDeliveriesRespectQuietHours() {
        val morning = first.plusDays(1).withHour(8)
        assertEquals(first.withHour(14), FreezeSchedule.next(first, 4, first))
        assertEquals(first.withHour(18), FreezeSchedule.next(first, 8, first))
        for (hours in listOf(4, 8, 12)) {
            assertEquals(morning, FreezeSchedule.next(first, hours, first.withHour(18)))
            assertEquals(morning.plusHours(hours.toLong()), FreezeSchedule.next(first, hours, morning))
        }
        assertEquals(morning, FreezeSchedule.daytime(first.withHour(21)))
        assertEquals(morning, FreezeSchedule.daytime(morning.minusHours(1)))
        assertEquals(morning, FreezeSchedule.daytime(morning))
    }
}
