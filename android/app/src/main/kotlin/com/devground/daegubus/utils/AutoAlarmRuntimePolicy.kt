package com.devground.daegubus.utils

object AutoAlarmRuntimePolicy {
    private val stopCount = Regex("""^(\d+)\s*(?:(?:개소|정류장|정거장)(?:\s*전)?)?$""")
    private val etaMinutes = Regex("""^(?:약\s*)?(\d+)\s*분(?:\s*후)?$""")

    /** Missing stop counts arrive as "0"; only real short distances qualify. */
    fun isArrivalImminent(remainingStops: String, estimatedTime: String): Boolean {
        val stops = stopCount.matchEntire(remainingStops.trim())?.groupValues?.get(1)?.toIntOrNull()
        if (stops != null && stops in 1..2) return true
        val eta = estimatedTime.trim()
        if (eta == "곧 도착") return true
        val minutes = etaMinutes.matchEntire(eta)?.groupValues?.get(1)?.toIntOrNull()
        return minutes != null && minutes in 0..3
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
