package com.devground.daegubus.services

import com.devground.daegubus.models.BusInfo

data class TrackingInfo(
    val routeId: String,
    var stationName: String,
    var busNo: String,
    var lastBusInfo: BusInfo? = null,
    var consecutiveErrors: Int = 0,
    var lastUpdateTime: Long = System.currentTimeMillis(),
    var lastNotifiedMinutes: Int = Int.MAX_VALUE,
    var stationId: String = "",
    // [추가] TTS 중복 방지용
    var lastTtsAnnouncedMinutes: Int? = null,
    var lastTtsAnnouncedStation: String? = null,
    // [추가] 자동알람 플래그 - 자동알람인 경우 버스가 지나가도 계속 추적
    var isAutoAlarm: Boolean = false,
    var alarmId: Int? = null,
    var isCommuteAlarm: Boolean = false,
    // 무음 자동알람 — 음성·알람음·진동 없이 알림만 갱신
    var silent: Boolean = false,
    // 진동 자동알람 — 소리 없이 시작과 도착 임박 때만 진동
    var vibrate: Boolean = false,
    // 이번 버스의 도착 임박 진동을 이미 했는지
    var arrivalVibrated: Boolean = false,
    // 도착 정보를 한 번이라도 조회했는지 — 첫 조회 전 "확인 중"과 조회 후 "정보 없음"을 구분
    var arrivalChecked: Boolean = false,
    // [추가] 버스 타입 정보 (1: 급행, 2: 좌석, 3: 일반, 4: 지선/마을)
    var routeTCd: String? = null,
    // [추가] 자동알람 정확한 발화 시각 (ms) - 다중 알람 동시 추적 시 각각 독립된 시각 보유
    var exactAlarmTriggerTime: Long = 0L,
    // 수동 승차알람 안전 타임아웃 계산 기준(시스템 시각 변경의 영향을 받지 않는 단조 시계)
    val startedAtElapsedRealtimeMillis: Long = System.nanoTime() / 1_000_000L
)
