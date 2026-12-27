package com.devground.daegubus.utils

object AutoAlarmRuntimePolicy {
    private val stopCount = Regex("""^(\d+)\s*(?:(?:개소|정류장|정거장)(?:\s*전)?)?$""")
    private val etaMinutes = Regex("""^(?:약\s*)?(\d+)\s*분(?:\s*후)?$""")

    /** 기점에서 아직 출발하지 않은 버스. 정류장이 기점과 가까우면 남은 정류장이 1~2개로 온다. */
    fun isDepartureScheduled(estimatedTime: String?): Boolean =
        estimatedTime?.replace(" ", "")?.contains("출발예정") == true

    /** Missing stop counts arrive as "0"; only real short distances qualify. */
    fun isArrivalImminent(remainingStops: String, estimatedTime: String): Boolean {
        if (isDepartureScheduled(estimatedTime)) return false
        val stops = stopCount.matchEntire(remainingStops.trim())?.groupValues?.get(1)?.toIntOrNull()
        if (stops != null && stops in 1..2) return true
        val eta = estimatedTime.trim()
        if (eta == "곧 도착") return true
        val minutes = etaMinutes.matchEntire(eta)?.groupValues?.get(1)?.toIntOrNull()
        return minutes != null && minutes in 0..3
    }

    /**
     * 이번 버스의 도착 임박 진동을 마친 상태인지 계산한다. false에서 true로 바뀔 때만 진동한다.
     * 3분과 4분 사이를 오가는 값에 반복 진동하지 않도록, 5분 이상이어야 다음 버스로 본다.
     * 급행·직행은 1~2정류장 전에도 5분 넘게 남을 수 있어 그때는 아직 진동하지 않는다.
     */
    fun arrivalVibrated(already: Boolean, remainingStops: String, estimatedTime: String): Boolean {
        val minutes = etaMinutes.matchEntire(estimatedTime.trim())?.groupValues?.get(1)?.toIntOrNull()
        if (minutes != null && minutes >= 5) return false
        return already || isArrivalImminent(remainingStops, estimatedTime)
    }

    /** 음성을 끈 알람만 시작 알람음을 낸다. 퇴근 알람은 이어폰이 있을 때만, 무음은 절대 내지 않는다. */
    fun shouldPlayStartSound(
        useTTS: Boolean,
        silent: Boolean,
        isCommuteAlarm: Boolean,
        isHeadsetConnected: Boolean,
    ): Boolean = !silent && !useTTS && (isCommuteAlarm || isHeadsetConnected)

    fun isPendingOrActive(
        routeId: String,
        pendingRouteIds: Set<String>,
        activeRouteIds: Set<String>,
    ): Boolean =
        routeId.isNotBlank() &&
            (routeId in pendingRouteIds || routeId in activeRouteIds)

    fun isDuplicateStart(
        isAutoAlarmMode: Boolean,
        activeRouteId: String,
        requestedRouteId: String,
    ): Boolean =
        isAutoAlarmMode &&
            requestedRouteId.isNotBlank() &&
            activeRouteId == requestedRouteId

    fun hasTimedOut(
        isAutoAlarmMode: Boolean,
        startTimeMillis: Long,
        nowMillis: Long,
        timeoutMillis: Long,
    ): Boolean =
        isAutoAlarmMode &&
            startTimeMillis > 0L &&
            nowMillis - startTimeMillis >= timeoutMillis
}
