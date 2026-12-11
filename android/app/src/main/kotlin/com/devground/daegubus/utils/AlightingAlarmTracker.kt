package com.devground.daegubus.utils

import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * 하차 알람 판정 로직 (안드로이드 의존 없음 → JVM 단위 테스트 대상).
 *
 * - [stops]는 노선 순서대로 정렬된 정류장 목록이며 **마지막 원소가 하차 정류장**이다.
 *   좌표가 있는 정류장만 넘긴다. 하차 정류장 하나만 넘기면 거리 판정만 한다.
 * - 위치가 들어올 때마다 [onLocation]을 호출하면 남은 거리·남은 정류장 수와
 *   한 번만 발생하는 이벤트(다음 정류장 안내, 도착)를 돌려준다.
 */
class AlightingAlarmTracker(
    private val stops: List<Stop>,
    private val arrivalRadiusMeters: Double = DEFAULT_ARRIVAL_RADIUS_METERS,
    private val stopMatchRadiusMeters: Double = DEFAULT_STOP_MATCH_RADIUS_METERS,
    private val maxAccuracyMeters: Float = DEFAULT_MAX_ACCURACY_METERS,
) {
    data class Stop(
        val id: String,
        val name: String,
        val latitude: Double,
        val longitude: Double,
    )

    enum class Event {
        NONE,

        /** 직전 정류장을 지나는 중 → 다음 정류장이 하차 정류장 */
        NEXT_STOP_IS_TARGET,

        /** 하차 정류장 반경 안으로 들어옴 */
        ARRIVED,
    }

    data class Update(
        val distanceMeters: Double,
        /** 노선 정류장 좌표로 추정한 남은 정류장 수. 추정할 수 없으면 null */
        val remainingStops: Int?,
        val event: Event,
    )

    init {
        require(stops.isNotEmpty()) { "하차 정류장이 필요합니다" }
        require(arrivalRadiusMeters > 0.0) { "도착 반경은 0보다 커야 합니다" }
    }

    val target: Stop get() = stops.last()

    var hasArrived: Boolean = false
        private set

    private var announcedNextStop = false

    /** 지금 지나고 있는(가장 가까운) 정류장의 인덱스. -1이면 아직 모름 */
    private var currentStopIndex = -1

    /**
     * @return 정확도가 너무 낮아 무시한 위치면 null
     */
    fun onLocation(latitude: Double, longitude: Double, accuracyMeters: Float? = null): Update? {
        if (accuracyMeters != null && accuracyMeters > maxAccuracyMeters) return null

        val distance = distanceMeters(latitude, longitude, target.latitude, target.longitude)

        if (hasArrived) {
            return Update(distance, 0, Event.NONE)
        }

        updateCurrentStop(latitude, longitude)
        val lastIndex = stops.lastIndex
        val remaining = if (currentStopIndex >= 0) lastIndex - currentStopIndex else null

        if (distance <= arrivalRadiusMeters) {
            hasArrived = true
            return Update(distance, 0, Event.ARRIVED)
        }

        if (remaining == 1 && !announcedNextStop) {
            announcedNextStop = true
            return Update(distance, remaining, Event.NEXT_STOP_IS_TARGET)
        }

        return Update(distance, remaining, Event.NONE)
    }

    /**
     * 노선 순서를 거꾸로 가지 않도록 현재 인덱스 이후 [LOOKAHEAD_STOPS]개 안에서만
     * 가장 가까운 정류장을 찾는다. 처음 한 번은 어디서 탔는지 모르므로 전체를 본다.
     */
    private fun updateCurrentStop(latitude: Double, longitude: Double) {
        if (stops.size < 2) return

        val from = if (currentStopIndex < 0) 0 else currentStopIndex
        val to = if (currentStopIndex < 0) stops.lastIndex else min(stops.lastIndex, currentStopIndex + LOOKAHEAD_STOPS)

        var bestIndex = -1
        var bestDistance = Double.MAX_VALUE
        for (i in from..to) {
            val stop = stops[i]
            val d = distanceMeters(latitude, longitude, stop.latitude, stop.longitude)
            if (d < bestDistance) {
                bestDistance = d
                bestIndex = i
            }
        }

        if (bestIndex >= 0 && bestDistance <= stopMatchRadiusMeters && bestIndex >= currentStopIndex) {
            currentStopIndex = bestIndex
        }
    }

    companion object {
        const val DEFAULT_ARRIVAL_RADIUS_METERS = 300.0
        const val DEFAULT_STOP_MATCH_RADIUS_METERS = 120.0
        const val DEFAULT_MAX_ACCURACY_METERS = 200f
        const val LOOKAHEAD_STOPS = 5

        /** 방치 방지 최종 상한 (수동 승차알람과 같은 2시간) */
        const val MAX_DURATION_MS = 2 * 60 * 60 * 1000L

        private const val EARTH_RADIUS_METERS = 6_371_000.0

        fun hasTimedOut(startedAtElapsedRealtimeMillis: Long, nowElapsedRealtimeMillis: Long): Boolean =
            startedAtElapsedRealtimeMillis > 0L &&
                nowElapsedRealtimeMillis - startedAtElapsedRealtimeMillis >= MAX_DURATION_MS

        /** 하버사인 거리 (미터) */
        fun distanceMeters(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
            val dLat = Math.toRadians(lat2 - lat1)
            val dLon = Math.toRadians(lon2 - lon1)
            val a = sin(dLat / 2) * sin(dLat / 2) +
                cos(Math.toRadians(lat1)) * cos(Math.toRadians(lat2)) *
                sin(dLon / 2) * sin(dLon / 2)
            return 2 * EARTH_RADIUS_METERS * asin(sqrt(min(1.0, a)))
        }

        /** 알림·TTS용 거리 문구: 1km 미만은 10m 단위, 이상은 소수 첫째 자리 km */
        fun formatDistance(distanceMeters: Double): String =
            if (distanceMeters < 1000.0) {
                "${(distanceMeters / 10.0).toInt() * 10}m"
            } else {
                String.format(java.util.Locale.US, "%.1fkm", distanceMeters / 1000.0)
            }
    }
}
