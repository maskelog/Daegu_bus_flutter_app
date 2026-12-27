package com.devground.daegubus.utils

import java.util.Calendar
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AutoAlarmRuntimePolicyTest {
    @Test
    fun imminentAlertDoesNotTreatUnknownStopCountAsArrival() {
        assertFalse(AutoAlarmRuntimePolicy.isArrivalImminent("0", "12분"))
        assertFalse(AutoAlarmRuntimePolicy.isArrivalImminent("0", "정보 없음"))
        assertFalse(AutoAlarmRuntimePolicy.isArrivalImminent("0", "전"))
        assertFalse(AutoAlarmRuntimePolicy.isArrivalImminent("2", "기점출발예정"))
        assertFalse(AutoAlarmRuntimePolicy.isArrivalImminent("3", "4분"))
        assertTrue(AutoAlarmRuntimePolicy.isArrivalImminent("0", "3분"))
        assertTrue(AutoAlarmRuntimePolicy.isArrivalImminent("2", "12분"))
        assertTrue(AutoAlarmRuntimePolicy.isArrivalImminent("0", "곧 도착"))
    }

    @Test
    fun arrivalVibrationWaitsWhenFewStopsButFar() {
        assertFalse(AutoAlarmRuntimePolicy.arrivalVibrated(false, "1", "13분"))
        assertFalse(AutoAlarmRuntimePolicy.arrivalVibrated(false, "2", "기점출발예정"))
        assertTrue(AutoAlarmRuntimePolicy.arrivalVibrated(false, "1", "4분"))
    }

    @Test
    fun arrivalVibratesOncePerBus() {
        fun count(vararg etas: String): Int {
            var done = false
            var vibrations = 0
            for (eta in etas) {
                val now = AutoAlarmRuntimePolicy.arrivalVibrated(done, "0", eta)
                if (now && !done) vibrations++
                done = now
            }
            return vibrations
        }
        assertTrue(count("7분", "5분", "4분") == 0)
        assertTrue(count("5분", "3분", "4분", "3분", "곧 도착", "정보 없음", "곧 도착") == 1)
        assertTrue(count("곧 도착", "5분", "4분", "3분") == 2)
    }

    @Test
    fun startSoundPlaysOnlyForVoiceOffAndNeverWhenSilent() {
        fun plays(tts: Boolean, silent: Boolean, commute: Boolean, headset: Boolean) =
            AutoAlarmRuntimePolicy.shouldPlayStartSound(tts, silent, commute, headset)
        assertTrue(plays(tts = false, silent = false, commute = true, headset = false))
        assertTrue(plays(tts = false, silent = false, commute = false, headset = true))
        assertFalse(plays(tts = false, silent = false, commute = false, headset = false))
        assertFalse(plays(tts = true, silent = false, commute = true, headset = false))
        for (tts in listOf(true, false)) for (commute in listOf(true, false)) {
            assertFalse(plays(tts, silent = true, commute = commute, headset = true))
        }
    }

    @Test
    fun scheduledDayWinsOverFiveMinuteEarlyTriggerDay() {
        val target = Calendar.getInstance().apply {
            clear()
            set(2026, Calendar.DECEMBER, 25, 0, 3)
        }.timeInMillis
        val earlyTrigger = target - 5 * 60 * 1_000
        assertEquals("2026-12-25", HolidayGate.scheduledDateKey(target, earlyTrigger))
        assertEquals("2026-12-24", HolidayGate.scheduledDateKey(0L, earlyTrigger))
    }

    @Test
    fun activeSameRouteIsAlwaysADuplicate() {
        assertTrue(
            AutoAlarmRuntimePolicy.isDuplicateStart(
                isAutoAlarmMode = true,
                activeRouteId = "route-1",
                requestedRouteId = "route-1",
            )
        )
    }

    @Test
    fun inactiveOrDifferentRouteIsNotADuplicate() {
        assertFalse(
            AutoAlarmRuntimePolicy.isDuplicateStart(
                isAutoAlarmMode = false,
                activeRouteId = "route-1",
                requestedRouteId = "route-1",
            )
        )
        assertFalse(
            AutoAlarmRuntimePolicy.isDuplicateStart(
                isAutoAlarmMode = true,
                activeRouteId = "route-1",
                requestedRouteId = "route-2",
            )
        )
    }

    @Test
    fun pendingOrActiveRouteBlocksConcurrentStart() {
        assertTrue(
            AutoAlarmRuntimePolicy.isPendingOrActive(
                routeId = "route-1",
                pendingRouteIds = setOf("route-1"),
                activeRouteIds = emptySet(),
            )
        )
        assertTrue(
            AutoAlarmRuntimePolicy.isPendingOrActive(
                routeId = "route-1",
                pendingRouteIds = emptySet(),
                activeRouteIds = setOf("route-1"),
            )
        )
        assertFalse(
            AutoAlarmRuntimePolicy.isPendingOrActive(
                routeId = "route-1",
                pendingRouteIds = emptySet(),
                activeRouteIds = emptySet(),
            )
        )
    }

    @Test
    fun timeoutStopsAtConfiguredBoundaryOnlyWhileActive() {
        assertFalse(
            AutoAlarmRuntimePolicy.hasTimedOut(
                isAutoAlarmMode = true,
                startTimeMillis = 1_000L,
                nowMillis = 10_999L,
                timeoutMillis = 10_000L,
            )
        )
        assertTrue(
            AutoAlarmRuntimePolicy.hasTimedOut(
                isAutoAlarmMode = true,
                startTimeMillis = 1_000L,
                nowMillis = 11_000L,
                timeoutMillis = 10_000L,
            )
        )
        assertFalse(
            AutoAlarmRuntimePolicy.hasTimedOut(
                isAutoAlarmMode = false,
                startTimeMillis = 1_000L,
                nowMillis = 20_000L,
                timeoutMillis = 10_000L,
            )
        )
    }
}
