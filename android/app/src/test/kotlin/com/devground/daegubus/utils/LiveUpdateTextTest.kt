package com.devground.daegubus.utils

import org.junit.Assert.assertEquals
import org.junit.Test

class LiveUpdateTextTest {
    private fun title(stops: Int, minutes: Int, eta: String?, checked: Boolean = true) =
        LiveUpdateText.title("651", stops, minutes, eta, checked)

    private fun chip(stops: Int, minutes: Int, eta: String?, checked: Boolean = true) =
        LiveUpdateText.chip(stops, minutes, eta, checked)

    @Test
    fun unknownArrivalIsNotShownAsArriving() {
        for (eta in listOf(null, "", "정보 없음")) {
            assertEquals("651번 버스 · 도착 정보 없음", title(0, -1, eta))
            assertEquals("정보없음", chip(0, -1, eta))
        }
        assertEquals(0, LiveUpdateText.progress(0, -1))
        assertEquals("대구역", LiveUpdateText.body("대구역", null, 0, -1, 0))
    }

    @Test
    fun beforeFirstLookupShowsChecking() {
        assertEquals("651번 버스 · 도착 정보 확인 중", title(0, -1, null, checked = false))
        assertEquals("확인 중", chip(0, -1, "정보 없음", checked = false))
    }

    @Test
    fun departureScheduledIsNotShownAsArriving() {
        assertEquals("651번 버스 · 출발 예정", title(0, -1, "기점 출발예정"))
        assertEquals("출발예정", chip(0, -1, "출발예정"))
        assertEquals("651번 버스 · 출발 예정", title(2, -1, "기점출발예정"))
        assertEquals("출발예정", chip(1, -1, "기점출발예정"))
    }

    @Test
    fun oneStopAwayButFarShowsMinutes() {
        assertEquals("651번 버스 · 13분 후 도착", title(1, 13, "13분"))
        assertEquals("13분후", chip(1, 13, "13분"))
        assertEquals("651번 버스 · 곧 도착", title(1, 4, "4분"))
    }

    @Test
    fun knownArrivalKeepsExistingText() {
        assertEquals("651번 버스 · 곧 도착", title(0, 0, "곧 도착"))
        assertEquals("곧도착", chip(0, 0, "전"))
        assertEquals("651번 버스 · 곧 도착", title(1, 2, "2분"))
        assertEquals("651번 버스 · 7개소 전", title(7, 12, "12분"))
        assertEquals("12분후", chip(0, 12, "12분"))
        assertEquals("651번 버스 지나감", title(0, -1, "운행종료"))
        assertEquals(100, LiveUpdateText.progress(0, 0))
        assertEquals(60, LiveUpdateText.progress(0, 12))
        assertEquals("현재: 명덕역 → 대구역 방향 · 3정거장 남음 (+1)", LiveUpdateText.body("대구역", "명덕역", 3, 5, 1))
    }
}
