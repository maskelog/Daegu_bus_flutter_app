package com.devground.daegubus.utils

import android.app.Notification
import android.app.Service
import android.content.pm.ServiceInfo
import android.os.Build

/**
 * 버스·정류장 추적 서비스를 포그라운드로 올린다.
 *
 * Android 15+는 BOOT_COMPLETED에서 이어진 dataSync 포그라운드 서비스 시작을 막는다.
 * 재부팅 뒤 다시 예약한 자동 알람이 이 경로에 걸리므로 dataSync를 쓰지 않는다.
 * API 33 이하는 specialUse 상수가 없어 유형을 넘기지 않고 매니페스트 선언을 따른다.
 */
fun Service.startTrackingForeground(id: Int, notification: Notification) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
        startForeground(id, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
    } else {
        startForeground(id, notification)
    }
}
