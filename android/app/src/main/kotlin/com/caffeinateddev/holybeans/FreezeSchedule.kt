package com.caffeinateddev.holybeans

import java.time.LocalDateTime
import java.time.temporal.ChronoUnit

/** Local wall-clock slots. Skip missed repeats and keep daily alerts at 10 across DST. */
internal object FreezeSchedule {
    val intervals = setOf(0, 4, 8, 12, 24, 48)

    fun next(first: LocalDateTime, hours: Int, now: LocalDateTime): LocalDateTime? {
        require(hours in intervals)
        if (first > now) return first
        if (hours == 0) return null
        val days = ChronoUnit.DAYS.between(first.toLocalDate(), now.toLocalDate())
        if (hours >= 24) {
            val period = hours / 24
            val slot = first.plusDays(days / period * period)
            return if (slot > now) slot else slot.plusDays(period.toLong())
        }
        // Once the first evening ends, start each new day at 08:00.
        var slot = if (days == 0L) first else now.toLocalDate().atTime(8, 0)
        while (slot <= now) {
            val candidate = slot.plusHours(hours.toLong())
            slot = if (candidate.hour >= 21 || candidate.toLocalDate() != slot.toLocalDate()) {
                slot.toLocalDate().plusDays(1).atTime(8, 0)
            } else {
                candidate
            }
        }
        return slot
    }

    fun daytime(now: LocalDateTime): LocalDateTime = when {
        now.hour < 8 -> now.toLocalDate().atTime(8, 0)
        now.hour >= 21 -> now.toLocalDate().plusDays(1).atTime(8, 0)
        else -> now
    }
}
