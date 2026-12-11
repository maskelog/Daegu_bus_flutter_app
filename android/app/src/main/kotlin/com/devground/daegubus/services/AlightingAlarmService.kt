package com.devground.daegubus.services

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.speech.tts.TextToSpeech
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.devground.daegubus.BusOutputMode
import com.devground.daegubus.MainActivity
import com.devground.daegubus.R
import com.devground.daegubus.utils.AlightingAlarmTracker
import org.json.JSONArray
import java.util.Locale

/**
 * 하차 알람 포그라운드 서비스 (foregroundServiceType=location).
 *
 * 사용자가 앱 화면에서 직접 시작하므로 "앱 사용 중" 위치 권한만으로 동작한다
 * (ACCESS_BACKGROUND_LOCATION 불필요). GPS 위치가 하차 정류장 반경 안에 들어오면
 * 진동·알림·TTS(설정의 출력 방식 준수)·선택적 알람음으로 알리고 스스로 종료한다.
 * 판정 로직은 [AlightingAlarmTracker]에 있다.
 */
class AlightingAlarmService : Service(), TextToSpeech.OnInitListener {

    companion object {
        private const val TAG = "AlightingAlarmService"

        const val ACTION_START = "com.devground.daegubus.action.START_ALIGHTING_ALARM"
        const val ACTION_STOP = "com.devground.daegubus.action.STOP_ALIGHTING_ALARM"

        const val EXTRA_TARGET_ID = "com.devground.daegubus.extra.ALIGHTING_TARGET_ID"
        const val EXTRA_TARGET_NAME = "com.devground.daegubus.extra.ALIGHTING_TARGET_NAME"
        const val EXTRA_ROUTE_NO = "com.devground.daegubus.extra.ALIGHTING_ROUTE_NO"
        /** [{"id","name","lat","lng"}, ...] 노선 순서, 마지막이 하차 정류장 */
        const val EXTRA_STOPS_JSON = "com.devground.daegubus.extra.ALIGHTING_STOPS_JSON"
        const val EXTRA_RADIUS_METERS = "com.devground.daegubus.extra.ALIGHTING_RADIUS_METERS"
        const val EXTRA_ALARM_SOUND = "com.devground.daegubus.extra.ALIGHTING_ALARM_SOUND"

        const val TRACKING_NOTIFICATION_ID = 20001
        const val ALERT_NOTIFICATION_ID = 20002
        private const val CHANNEL_TRACKING = "alighting_tracking"
        /**
         * 도착 알림 채널. 진동은 서비스가 직접 긴 패턴으로 울리므로 채널 진동은 끈다.
         * (채널 진동이 켜져 있으면 알림 진동이 서비스 진동을 0.7초 만에 덮어써 끊는다.)
         * 채널 설정은 만든 뒤 바꿀 수 없어 ID를 새로 쓰고 이전 채널은 지운다.
         */
        private const val CHANNEL_ALERT = "alighting_alert_v2"
        private const val LEGACY_CHANNEL_ALERT = "alighting_alert"

        private const val LOCATION_INTERVAL_MS = 3_000L
        /** 도착 알림 후 알람음·진동을 유지하는 최대 시간. 이후 서비스 종료 */
        private const val ALERT_HOLD_MS = 60_000L
        private const val ARRIVAL_TTS_REPEAT_DELAY_MS = 12_000L

        /** Flutter의 getStatus 조회용 (프로세스가 죽으면 함께 초기화됨) */
        @Volatile var activeTargetId: String? = null
            private set
        @Volatile var activeTargetName: String? = null
            private set
        @Volatile var activeRouteNo: String? = null
            private set
        /** 노선 순서의 정류장 이름 (마지막이 하차 정류장). 노선도 진행 표시용 */
        @Volatile var activeStopNames: List<String> = emptyList()
            private set
        @Volatile var lastDistanceMeters: Double? = null
            private set
        @Volatile var lastRemainingStops: Int? = null
            private set
        @Volatile var arrived: Boolean = false
            private set

        fun isActive(): Boolean = activeTargetId != null

        private fun clearProgress() {
            activeTargetId = null
            activeTargetName = null
            activeRouteNo = null
            activeStopNames = emptyList()
            lastDistanceMeters = null
            lastRemainingStops = null
            arrived = false
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private var locationManager: LocationManager? = null
    private var tracker: AlightingAlarmTracker? = null
    private var startedAtElapsed = 0L
    private var targetName: String = ""
    private var routeNo: String = ""
    private var useAlarmSound = false
    private var lastNotificationText: String? = null
    private var isListening = false

    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private val pendingUtterances = mutableListOf<String>()
    private var alarmSoundPlayer: BusAlertAlarmSoundPlayer? = null

    private val timeoutRunnable = Runnable { finishWithTimeout() }
    private var arrivalMessage: String = ""
    private val finishAfterAlertRunnable = Runnable {
        // 서비스가 끝난 뒤 남는 알림에는 동작 버튼을 두지 않는다 (서비스를 다시 깨우지 않도록).
        showAlertNotification("곧 하차해주세요", arrivalMessage, withStopActions = false)
        stopAlarmAndService(keepAlertNotification = true)
    }

    private val locationListener = object : LocationListener {
        override fun onLocationChanged(location: Location) = handleLocation(location)

        // API 29 이하 기기에서 AbstractMethodError를 피하려고 기본 메서드도 명시적으로 구현한다.
        @Deprecated("Deprecated in Java")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        override fun onProviderEnabled(provider: String) {}
        override fun onProviderDisabled(provider: String) {
            if (provider == LocationManager.GPS_PROVIDER) {
                updateTrackingNotification("위치(GPS)가 꺼져 있어요. 켜야 하차 알람이 울립니다.", force = true)
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannels()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                Log.i(TAG, "하차 알람 중지 요청")
                stopAlarmAndService(keepAlertNotification = false)
                return START_NOT_STICKY
            }
            ACTION_START -> startAlarm(intent)
            else -> {
                Log.w(TAG, "알 수 없는 action: ${intent?.action}")
                if (!isActive()) stopSelf()
            }
        }
        return START_NOT_STICKY
    }

    private fun startAlarm(intent: Intent) {
        // startForegroundService() 호출 후 5초 안에 startForeground()가 필요하므로 검증보다 먼저 올린다.
        if (!startForegroundCompat(buildTrackingNotification("하차 알람을 준비하고 있어요"))) {
            stopSelf()
            return
        }

        val stops = parseStops(intent.getStringExtra(EXTRA_STOPS_JSON))
        val targetId = intent.getStringExtra(EXTRA_TARGET_ID)
        if (stops.isEmpty() || targetId.isNullOrEmpty()) {
            Log.e(TAG, "하차 정류장 정보 없음 → 종료")
            stopAlarmAndService(keepAlertNotification = false)
            return
        }
        if (!hasLocationPermission()) {
            Log.e(TAG, "위치 권한 없음 → 종료")
            stopAlarmAndService(keepAlertNotification = false)
            return
        }

        // 다른 하차 알람이 돌고 있었다면 새 정류장으로 교체한다.
        removeLocationUpdates()
        handler.removeCallbacks(timeoutRunnable)
        handler.removeCallbacks(finishAfterAlertRunnable)
        stopAlertOutputs()
        NotificationManagerCompat.from(this).cancel(ALERT_NOTIFICATION_ID)

        val radius = intent.getDoubleExtra(
            EXTRA_RADIUS_METERS,
            AlightingAlarmTracker.DEFAULT_ARRIVAL_RADIUS_METERS
        ).coerceIn(100.0, 1_000.0)
        tracker = AlightingAlarmTracker(stops, arrivalRadiusMeters = radius)
        targetName = intent.getStringExtra(EXTRA_TARGET_NAME) ?: stops.last().name
        routeNo = intent.getStringExtra(EXTRA_ROUTE_NO) ?: ""
        useAlarmSound = intent.getBooleanExtra(EXTRA_ALARM_SOUND, false)
        startedAtElapsed = SystemClock.elapsedRealtime()
        lastNotificationText = null

        activeTargetId = targetId
        activeTargetName = targetName
        activeRouteNo = routeNo
        activeStopNames = stops.map { it.name }
        lastDistanceMeters = null
        lastRemainingStops = null
        arrived = false

        ensureTts()
        requestLocationUpdates()
        handler.postDelayed(timeoutRunnable, AlightingAlarmTracker.MAX_DURATION_MS)
        updateTrackingNotification("내 위치를 찾고 있어요", force = true)
        Log.i(TAG, "하차 알람 시작: target=$targetName($targetId), route=$routeNo, stops=${stops.size}, radius=${radius}m, sound=$useAlarmSound")
    }

    private fun parseStops(json: String?): List<AlightingAlarmTracker.Stop> {
        if (json.isNullOrEmpty()) return emptyList()
        return try {
            val array = JSONArray(json)
            (0 until array.length()).mapNotNull { i ->
                val o = array.getJSONObject(i)
                val lat = o.optDouble("lat", 0.0)
                val lng = o.optDouble("lng", 0.0)
                if (lat == 0.0 || lng == 0.0 || lat.isNaN() || lng.isNaN()) {
                    null
                } else {
                    AlightingAlarmTracker.Stop(
                        id = o.optString("id"),
                        name = o.optString("name"),
                        latitude = lat,
                        longitude = lng,
                    )
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "정류장 JSON 파싱 오류: ${e.message}")
            emptyList()
        }
    }

    // region 위치

    private fun hasLocationPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    @SuppressLint("MissingPermission") // hasLocationPermission()으로 확인 후 호출
    private fun requestLocationUpdates() {
        val manager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return
        locationManager = manager
        val providers = manager.allProviders
        var requested = false
        for (provider in listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)) {
            if (!providers.contains(provider)) continue
            try {
                manager.requestLocationUpdates(provider, LOCATION_INTERVAL_MS, 0f, locationListener, Looper.getMainLooper())
                requested = true
            } catch (e: SecurityException) {
                Log.e(TAG, "위치 업데이트 요청 권한 오류($provider): ${e.message}")
            } catch (e: IllegalArgumentException) {
                Log.w(TAG, "위치 제공자 사용 불가($provider): ${e.message}")
            }
        }
        isListening = requested
        if (!requested) {
            updateTrackingNotification("위치를 사용할 수 없어 하차 알람을 시작하지 못했어요", force = true)
        } else if (!manager.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
            updateTrackingNotification("위치(GPS)가 꺼져 있어요. 켜야 하차 알람이 울립니다.", force = true)
        }
    }

    private fun removeLocationUpdates() {
        if (!isListening) return
        try {
            locationManager?.removeUpdates(locationListener)
        } catch (e: Exception) {
            Log.w(TAG, "위치 업데이트 해제 오류: ${e.message}")
        }
        isListening = false
    }

    private fun handleLocation(location: Location) {
        val currentTracker = tracker ?: return
        if (AlightingAlarmTracker.hasTimedOut(startedAtElapsed, SystemClock.elapsedRealtime())) {
            finishWithTimeout()
            return
        }
        val accuracy = if (location.hasAccuracy()) location.accuracy else null
        val update = currentTracker.onLocation(location.latitude, location.longitude, accuracy) ?: return
        lastDistanceMeters = update.distanceMeters
        lastRemainingStops = update.remainingStops

        when (update.event) {
            AlightingAlarmTracker.Event.ARRIVED -> onArrived()
            AlightingAlarmTracker.Event.NEXT_STOP_IS_TARGET -> {
                vibrate(longArrayOf(0, 300, 200, 300))
                speak("다음 정류장은 ${targetName}입니다. 내릴 준비를 하세요.")
                updateTrackingNotification(trackingText(update))
            }
            AlightingAlarmTracker.Event.NONE -> updateTrackingNotification(trackingText(update))
        }
    }

    private fun trackingText(update: AlightingAlarmTracker.Update): String {
        val distance = AlightingAlarmTracker.formatDistance(update.distanceMeters)
        val stops = update.remainingStops
        return when {
            stops == null || stops < 1 -> "${targetName}까지 $distance"
            stops == 1 -> "다음 정류장이 $targetName · $distance"
            else -> "${targetName}까지 $distance · ${stops}정거장 전"
        }
    }

    // endregion

    // region 도착·종료

    private fun onArrived() {
        Log.i(TAG, "하차 정류장 도착: $targetName")
        removeLocationUpdates()
        handler.removeCallbacks(timeoutRunnable)
        arrived = true
        lastRemainingStops = 0

        arrivalMessage = "${targetName} 정류장에 거의 다 왔어요. 내리실 준비를 하세요."
        showAlertNotification("곧 하차해주세요", arrivalMessage, withStopActions = true)
        updateTrackingNotification("$targetName 도착 알림을 울렸어요", force = true)

        vibrate(longArrayOf(0, 900, 400, 900, 400, 900, 400, 900, 400, 900))
        if (useAlarmSound) {
            alarmSoundPlayer = BusAlertAlarmSoundPlayer(this).also { it.play() }
        }
        val spoken = "잠시 후 $targetName 정류장에 도착합니다. 내리실 준비를 하세요."
        speak(spoken)
        handler.postDelayed({ speak(spoken) }, ARRIVAL_TTS_REPEAT_DELAY_MS)

        handler.postDelayed(finishAfterAlertRunnable, ALERT_HOLD_MS)
    }

    private fun finishWithTimeout() {
        Log.i(TAG, "하차 알람 2시간 상한 도달 → 자동 종료")
        showAlertNotification(
            "하차 알람을 끝냈어요",
            "2시간이 지나 $targetName 하차 알람을 자동으로 껐어요.",
            withStopActions = false
        )
        stopAlarmAndService(keepAlertNotification = true)
    }

    private fun stopAlarmAndService(keepAlertNotification: Boolean) {
        removeLocationUpdates()
        handler.removeCallbacksAndMessages(null)
        stopAlertOutputs()
        tracker = null
        clearProgress()
        if (!keepAlertNotification) {
            NotificationManagerCompat.from(this).cancel(ALERT_NOTIFICATION_ID)
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (e: Exception) {
            Log.w(TAG, "stopForeground 오류: ${e.message}")
        }
        NotificationManagerCompat.from(this).cancel(TRACKING_NOTIFICATION_ID)
        stopSelf()
    }

    private fun stopAlertOutputs() {
        alarmSoundPlayer?.stop()
        alarmSoundPlayer = null
        pendingUtterances.clear()
        try {
            tts?.stop()
        } catch (_: Exception) {
        }
        vibrator()?.cancel()
    }

    override fun onDestroy() {
        removeLocationUpdates()
        handler.removeCallbacksAndMessages(null)
        stopAlertOutputs()
        try {
            tts?.shutdown()
        } catch (_: Exception) {
        }
        tts = null
        ttsReady = false
        clearProgress()
        super.onDestroy()
    }

    // endregion

    // region TTS·진동

    private fun ensureTts() {
        if (tts != null) return
        tts = TextToSpeech(this, this)
    }

    override fun onInit(status: Int) {
        val engine = tts ?: return
        if (status != TextToSpeech.SUCCESS) {
            Log.w(TAG, "TTS 초기화 실패: $status")
            return
        }
        engine.setLanguage(Locale.KOREAN)
        engine.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
        )
        ttsReady = true
        val queued = pendingUtterances.toList()
        pendingUtterances.clear()
        queued.forEach { speak(it) }
    }

    /**
     * 기존 TTS 출력 정책을 따른다: 설정의 "음성 안내 사용"이 꺼져 있거나,
     * 이어폰 전용 모드에서 이어폰이 없으면 말하지 않고 진동·알림만 한다.
     */
    private fun speak(text: String) {
        val flutterPrefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (!flutterPrefs.getBoolean("flutter.use_tts", true)) {
            Log.i(TAG, "음성 안내 꺼짐 → TTS 생략: $text")
            return
        }
        val outputMode = readOutputMode(flutterPrefs)
        if (outputMode == BusOutputMode.HEADSET && !isHeadsetConnected()) {
            Log.i(TAG, "이어폰 전용 모드 + 이어폰 없음 → TTS 생략: $text")
            return
        }
        val engine = tts
        if (engine == null || !ttsReady) {
            pendingUtterances.add(text)
            return
        }
        engine.speak(text, TextToSpeech.QUEUE_ADD, null, "alighting_${SystemClock.elapsedRealtime()}")
    }

    /**
     * 출력 모드는 Flutter 설정(flutter.speaker_mode, Long)이 원본이다. AppSettings 사본은
     * BusAlertService가 떠 있을 때만 갱신되므로 Flutter 값이 없을 때만 쓴다.
     */
    private fun readOutputMode(flutterPrefs: android.content.SharedPreferences): Int {
        val flutterMode = when (val raw = flutterPrefs.all["flutter.speaker_mode"]) {
            is Long -> raw.toInt()
            is Int -> raw
            is String -> raw.toIntOrNull()
            else -> null
        }
        return flutterMode ?: getSharedPreferences("AppSettings", Context.MODE_PRIVATE)
            .getInt("speaker_mode", BusOutputMode.HEADSET)
    }

    private fun isHeadsetConnected(): Boolean {
        val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return false
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS).any { device ->
                    device.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                        device.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                        device.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                        device.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                        device.type == AudioDeviceInfo.TYPE_USB_HEADSET ||
                        (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && device.type == AudioDeviceInfo.TYPE_BLE_HEADSET)
                }
            } else {
                @Suppress("DEPRECATION")
                audioManager.isWiredHeadsetOn || audioManager.isBluetoothA2dpOn
            }
        } catch (e: Exception) {
            false
        }
    }

    private fun vibrator(): Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }

    private fun vibrate(pattern: LongArray) {
        val v = vibrator() ?: return
        if (!v.hasVibrator()) return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                v.vibrate(VibrationEffect.createWaveform(pattern, -1))
            } else {
                @Suppress("DEPRECATION")
                v.vibrate(pattern, -1)
            }
        } catch (e: Exception) {
            Log.w(TAG, "진동 오류: ${e.message}")
        }
    }

    // endregion

    // region 알림

    private fun startForegroundCompat(notification: android.app.Notification): Boolean =
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(TRACKING_NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            } else {
                startForeground(TRACKING_NOTIFICATION_ID, notification)
            }
            true
        } catch (e: Exception) {
            // Android 14+: 위치 권한 없이 location 타입 → SecurityException
            // Android 12+: 백그라운드에서 시작 → ForegroundServiceStartNotAllowedException
            Log.e(TAG, "포그라운드 서비스 시작 실패: ${e.message}", e)
            false
        }

    private fun createNotificationChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_TRACKING, "하차 알람 진행", NotificationManager.IMPORTANCE_LOW).apply {
                description = "하차 정류장까지 남은 거리를 표시합니다"
                setShowBadge(false)
            }
        )
        manager.deleteNotificationChannel(LEGACY_CHANNEL_ALERT)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ALERT, "하차 알람", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "내릴 정류장에 가까워지면 알려줍니다"
                enableVibration(false)
                lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
            }
        )
    }

    private fun openAppIntent(requestCode: Int): PendingIntent {
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            this, requestCode, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun stopIntent(requestCode: Int): PendingIntent {
        val intent = Intent(this, AlightingAlarmService::class.java).apply { action = ACTION_STOP }
        return PendingIntent.getService(
            this, requestCode, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun buildTrackingNotification(text: String): android.app.Notification {
        val title = if (routeNo.isNotEmpty()) "하차 알람 · ${routeNo}번" else "하차 알람"
        return NotificationCompat.Builder(this, CHANNEL_TRACKING)
            .setSmallIcon(R.drawable.notification_icon)
            .setContentTitle(title)
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_NAVIGATION)
            .setContentIntent(openAppIntent(TRACKING_NOTIFICATION_ID))
            .addAction(R.drawable.ic_stop_tracking, "알람 끄기", stopIntent(TRACKING_NOTIFICATION_ID))
            .build()
    }

    private fun updateTrackingNotification(text: String, force: Boolean = false) {
        if (!force && text == lastNotificationText) return
        lastNotificationText = text
        notifySafely(TRACKING_NOTIFICATION_ID, buildTrackingNotification(text))
    }

    private fun showAlertNotification(title: String, text: String, withStopActions: Boolean) {
        val builder = NotificationCompat.Builder(this, CHANNEL_ALERT)
            .setSmallIcon(R.drawable.notification_icon)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(if (withStopActions) NotificationCompat.CATEGORY_ALARM else NotificationCompat.CATEGORY_STATUS)
            .setOnlyAlertOnce(!withStopActions)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setContentIntent(openAppIntent(ALERT_NOTIFICATION_ID))
        if (withStopActions) {
            // 알림을 밀어 없애거나 '확인'을 누르면 알람음·진동을 멈추고 서비스를 끝낸다.
            builder.setDeleteIntent(stopIntent(ALERT_NOTIFICATION_ID + 1))
            builder.addAction(R.drawable.ic_dismiss, "확인", stopIntent(ALERT_NOTIFICATION_ID))
        }
        notifySafely(ALERT_NOTIFICATION_ID, builder.build())
    }

    @SuppressLint("MissingPermission") // POST_NOTIFICATIONS 미허용 시 SecurityException 대신 무시
    private fun notifySafely(id: Int, notification: android.app.Notification) {
        try {
            val manager = NotificationManagerCompat.from(this)
            if (manager.areNotificationsEnabled()) {
                manager.notify(id, notification)
            }
        } catch (e: SecurityException) {
            Log.w(TAG, "알림 권한 없음: ${e.message}")
        }
    }

    // endregion
}
