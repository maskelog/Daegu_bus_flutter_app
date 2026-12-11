package com.devground.daegubus.channels

import android.content.Intent
import android.util.Log
import androidx.core.content.ContextCompat
import com.devground.daegubus.MainActivity
import com.devground.daegubus.services.AlightingAlarmService
import com.devground.daegubus.utils.DatabaseHelper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject

/**
 * com.devground.daegubus/alighting_alarm 채널 핸들러.
 *
 * - `startAlightingAlarm`: 노선 정류장 ID를 로컬 DB 좌표로 바꾼 뒤 [AlightingAlarmService]를 시작한다.
 *   (노선도 API는 정류장 좌표를 주지 않으므로 bus_stops.db의 위경도를 사용)
 * - `stopAlightingAlarm`: 하차 알람 중지
 * - `getAlightingAlarmStatus`: 현재 하차 알람 상태와 진행(정류장 이름, 남은 거리·정거장, 도착 여부)
 */
class AlightingAlarmChannelHandler(private val activity: MainActivity) : MethodChannel.MethodCallHandler {

    companion object {
        private const val TAG = "AlightingAlarmChannel"
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startAlightingAlarm" -> start(call, result)
            "stopAlightingAlarm" -> stop(result)
            "getAlightingAlarmStatus" -> result.success(status())
            else -> result.notImplemented()
        }
    }

    private fun start(call: MethodCall, result: MethodChannel.Result) {
        val targetIds = call.argument<List<String>>("targetIds").orEmpty().filter { it.isNotBlank() }
        val targetName = call.argument<String>("targetName").orEmpty()
        val routeNo = call.argument<String>("routeNo").orEmpty()
        val radius = call.argument<Number>("radiusMeters")?.toDouble() ?: 300.0
        val alarmSound = call.argument<Boolean>("alarmSound") ?: false
        // 탑승 가능 구간(하차 정류장 이전 정류장들), 노선 순서. 각 원소: {ids: [...], name: "..."}
        val previousStops = call.argument<List<Map<String, Any?>>>("previousStops").orEmpty()

        if (targetIds.isEmpty() || targetName.isEmpty()) {
            result.error("INVALID_ARGUMENT", "하차 정류장 정보가 없습니다", null)
            return
        }

        CoroutineScope(Dispatchers.Main).launch {
            try {
                val db = DatabaseHelper.getInstance(activity)
                val targetCoordinates = db.getStationCoordinates(targetIds)
                if (targetCoordinates == null) {
                    result.error("NO_COORDINATES", "하차 정류장 위치를 찾을 수 없습니다", null)
                    return@launch
                }

                val stops = JSONArray()
                for (stop in previousStops) {
                    val ids = (stop["ids"] as? List<*>)?.mapNotNull { it?.toString() }.orEmpty()
                    val coordinates = db.getStationCoordinates(ids) ?: continue
                    stops.put(stopJson(ids.first(), stop["name"]?.toString().orEmpty(), coordinates))
                }
                stops.put(stopJson(targetIds.first(), targetName, targetCoordinates))

                val intent = Intent(activity, AlightingAlarmService::class.java).apply {
                    action = AlightingAlarmService.ACTION_START
                    putExtra(AlightingAlarmService.EXTRA_TARGET_ID, targetIds.first())
                    putExtra(AlightingAlarmService.EXTRA_TARGET_NAME, targetName)
                    putExtra(AlightingAlarmService.EXTRA_ROUTE_NO, routeNo)
                    putExtra(AlightingAlarmService.EXTRA_STOPS_JSON, stops.toString())
                    putExtra(AlightingAlarmService.EXTRA_RADIUS_METERS, radius)
                    putExtra(AlightingAlarmService.EXTRA_ALARM_SOUND, alarmSound)
                }
                ContextCompat.startForegroundService(activity, intent)
                Log.i(TAG, "하차 알람 시작 요청: $targetName, 좌표 정류장 ${stops.length()}개")
                result.success(
                    mapOf(
                        "started" to true,
                        "resolvedStops" to stops.length(),
                    )
                )
            } catch (e: Exception) {
                Log.e(TAG, "하차 알람 시작 오류: ${e.message}", e)
                result.error("START_FAILED", "하차 알람을 시작하지 못했습니다: ${e.message}", null)
            }
        }
    }

    private fun stopJson(id: String, name: String, coordinates: Pair<Double, Double>) =
        JSONObject().apply {
            put("id", id)
            put("name", name)
            put("lat", coordinates.first)
            put("lng", coordinates.second)
        }

    private fun stop(result: MethodChannel.Result) {
        try {
            if (AlightingAlarmService.isActive()) {
                val intent = Intent(activity, AlightingAlarmService::class.java).apply {
                    action = AlightingAlarmService.ACTION_STOP
                }
                activity.startService(intent)
            }
            result.success(true)
        } catch (e: Exception) {
            Log.e(TAG, "하차 알람 중지 오류: ${e.message}", e)
            result.error("STOP_FAILED", e.message, null)
        }
    }

    private fun status(): Map<String, Any?> = mapOf(
        "active" to AlightingAlarmService.isActive(),
        "targetStationId" to AlightingAlarmService.activeTargetId,
        "targetName" to AlightingAlarmService.activeTargetName,
        "routeNo" to AlightingAlarmService.activeRouteNo,
        "stopNames" to AlightingAlarmService.activeStopNames,
        "distanceMeters" to AlightingAlarmService.lastDistanceMeters,
        "remainingStops" to AlightingAlarmService.lastRemainingStops,
        "arrived" to AlightingAlarmService.arrived,
    )
}
