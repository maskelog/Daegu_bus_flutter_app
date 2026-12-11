package com.devground.daegubus.utils

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AlightingAlarmTrackerTest {
    // 대구 반월당 부근에서 북쪽으로 약 400m 간격의 가상 정류장 5개 (마지막이 하차 정류장)
    private val baseLat = 35.8650
    private val baseLng = 128.5930
    private val stepLat = 0.0036 // ≈ 400m

    private fun stop(index: Int) = AlightingAlarmTracker.Stop(
        id = "S$index",
        name = "정류장$index",
        latitude = baseLat + stepLat * index,
        longitude = baseLng,
    )

    private val route = (0..4).map { stop(it) }

    @Test
    fun distanceMatchesKnownValue() {
        val d = AlightingAlarmTracker.distanceMeters(baseLat, baseLng, baseLat + stepLat, baseLng)
        assertEquals(400.0, d, 5.0)
    }

    @Test
    fun countsRemainingStopsAlongRoute() {
        val tracker = AlightingAlarmTracker(route)
        val update = tracker.onLocation(stop(1).latitude, baseLng, 10f)!!
        assertEquals(3, update.remainingStops)
        assertEquals(AlightingAlarmTracker.Event.NONE, update.event)
    }

    @Test
    fun announcesNextStopOnceAtPreviousStop() {
        val tracker = AlightingAlarmTracker(route)
        val first = tracker.onLocation(stop(3).latitude, baseLng, 10f)!!
        assertEquals(1, first.remainingStops)
        assertEquals(AlightingAlarmTracker.Event.NEXT_STOP_IS_TARGET, first.event)

        val second = tracker.onLocation(stop(3).latitude + 0.0002, baseLng, 10f)!!
        assertEquals(AlightingAlarmTracker.Event.NONE, second.event)
    }

    @Test
    fun firesArrivalOnceInsideRadius() {
        val tracker = AlightingAlarmTracker(route, arrivalRadiusMeters = 300.0)
        val outside = tracker.onLocation(stop(4).latitude - 0.0030, baseLng, 10f)!! // ≈ 333m
        assertFalse(outside.event == AlightingAlarmTracker.Event.ARRIVED)

        val inside = tracker.onLocation(stop(4).latitude - 0.0020, baseLng, 10f)!! // ≈ 222m
        assertEquals(AlightingAlarmTracker.Event.ARRIVED, inside.event)
        assertTrue(tracker.hasArrived)

        val after = tracker.onLocation(stop(4).latitude, baseLng, 10f)!!
        assertEquals(AlightingAlarmTracker.Event.NONE, after.event)
    }

    @Test
    fun ignoresInaccurateFix() {
        val tracker = AlightingAlarmTracker(route)
        assertNull(tracker.onLocation(stop(4).latitude, baseLng, 500f))
        assertFalse(tracker.hasArrived)
    }

    @Test
    fun remainingStopsNeverGoBackwards() {
        val tracker = AlightingAlarmTracker(route)
        tracker.onLocation(stop(2).latitude, baseLng, 10f)
        // GPS가 잠깐 뒤로 튀어도 이미 지난 정류장으로 되돌아가지 않는다
        val jitter = tracker.onLocation(stop(1).latitude, baseLng, 10f)!!
        assertEquals(2, jitter.remainingStops)
    }

    @Test
    fun targetOnlyRouteUsesDistanceOnly() {
        val tracker = AlightingAlarmTracker(listOf(stop(4)))
        val update = tracker.onLocation(stop(0).latitude, baseLng, 10f)!!
        assertNull(update.remainingStops)
        assertEquals(1600.0, update.distanceMeters, 20.0)
    }

    @Test
    fun stopsAtSafetyLimit() {
        assertFalse(
            AlightingAlarmTracker.hasTimedOut(1_000L, 1_000L + AlightingAlarmTracker.MAX_DURATION_MS - 1L)
        )
        assertTrue(
            AlightingAlarmTracker.hasTimedOut(1_000L, 1_000L + AlightingAlarmTracker.MAX_DURATION_MS)
        )
    }

    @Test
    fun formatsDistance() {
        assertEquals("350m", AlightingAlarmTracker.formatDistance(357.0))
        assertEquals("1.2km", AlightingAlarmTracker.formatDistance(1234.0))
    }
}
