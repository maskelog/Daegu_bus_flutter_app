package com.devground.daegubus.utils

/**
 * 추적 알림(Live Update)의 제목·본문·상태칩 문구.
 *
 * 남은 시간이 음수면 "모름"이다. 0분("곧 도착")과 섞으면 운행 정보가 없는 버스가
 * 곧 도착하는 것처럼 보인다.
 */
object LiveUpdateText {
    const val UNKNOWN_MINUTES = -1

    /** 급행·직행은 한 정류장 전이어도 10분 넘게 남을 수 있어, 이 시간부터는 "곧 도착"이라 하지 않는다. */
    private const val FAR_MINUTES = 5
    private const val MAX_STOPS = 30
    private const val MAX_MINUTES = 30

    /** 상태칩 (최대 7자) */
    fun chip(stops: Int, minutes: Int, estimatedTime: String?, arrivalChecked: Boolean): String = when {
        isPassed(estimatedTime) -> "지나감"
        AutoAlarmRuntimePolicy.isDepartureScheduled(estimatedTime) -> "출발예정"
        stops == 1 && minutes < FAR_MINUTES -> "곧도착"
        stops > 1 -> "${stops}개소전"
        minutes > 0 -> "${minutes}분후"
        minutes == 0 -> "곧도착"
        arrivalChecked -> "정보없음"
        else -> "확인 중"
    }.take(7)

    fun title(busNo: String, stops: Int, minutes: Int, estimatedTime: String?, arrivalChecked: Boolean): String = when {
        isPassed(estimatedTime) -> "${busNo}번 버스 지나감"
        AutoAlarmRuntimePolicy.isDepartureScheduled(estimatedTime) -> "${busNo}번 버스 · 출발 예정"
        stops == 1 && minutes < FAR_MINUTES -> "${busNo}번 버스 · 곧 도착"
        stops > 1 -> "${busNo}번 버스 · ${stops}개소 전"
        minutes > 0 -> "${busNo}번 버스 · ${minutes}분 후 도착"
        minutes == 0 -> "${busNo}번 버스 · 곧 도착"
        arrivalChecked -> "${busNo}번 버스 · 도착 정보 없음"
        else -> "${busNo}번 버스 · 도착 정보 확인 중"
    }

    /** "현재: 명덕역 → 대구역 방향 · 3정거장 남음" 형식 */
    fun body(stationName: String, currentStation: String?, stops: Int, minutes: Int, extraCount: Int): String {
        val dest = if (stationName.length > 10) "${stationName.take(10)}.." else stationName
        val stopsPart = when {
            stops > 0 -> "$dest 방향 · ${stops}정거장 남음"
            minutes > 0 -> "$dest 방향 · ${minutes}분"
            else -> dest
        }
        val extraLabel = if (extraCount > 0) " (+$extraCount)" else ""
        return if (!currentStation.isNullOrBlank() && currentStation != "정보 없음") {
            "현재: $currentStation → $stopsPart$extraLabel"
        } else {
            "$stopsPart$extraLabel"
        }
    }

    /** 정거장 수 기반 진행률 (없으면 분 기반, 모르면 0) */
    fun progress(stops: Int, minutes: Int): Int = when {
        stops > 0 -> (MAX_STOPS - stops.coerceAtMost(MAX_STOPS)) * 100 / MAX_STOPS
        minutes >= 0 -> (MAX_MINUTES - minutes.coerceAtMost(MAX_MINUTES)) * 100 / MAX_MINUTES
        else -> 0
    }

    private fun isPassed(estimatedTime: String?): Boolean =
        estimatedTime != null && (estimatedTime.contains("지나") || estimatedTime.contains("종료"))
}
