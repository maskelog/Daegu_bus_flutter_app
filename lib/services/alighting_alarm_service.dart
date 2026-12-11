import 'dart:io';

import 'package:daegu_bus_app/main.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/route_station.dart';
import '../utils/alighting_alarm_plan.dart';

enum AlightingAlarmStartResult {
  started,

  /// 알림 권한 없이 시작됨 (진동·음성만 동작)
  startedWithoutNotification,
  locationDenied,
  locationPermanentlyDenied,
  locationServiceOff,
  noCoordinates,
  unsupported,
  failed,
}

class AlightingAlarmStatus {
  final bool active;
  final String? targetStationId;
  final String? targetName;
  final String? routeNo;

  const AlightingAlarmStatus({
    required this.active,
    this.targetStationId,
    this.targetName,
    this.routeNo,
  });

  static const inactive = AlightingAlarmStatus(active: false);
}

/// 하차 알람 (버스 탑승 중 내릴 정류장 접근 시 진동·알림·TTS).
///
/// 실제 위치 추적은 네이티브 `AlightingAlarmService`(위치 타입 포그라운드 서비스)가 한다.
/// 사용자가 화면에서 직접 시작하므로 "앱 사용 중" 위치 권한만 요청한다.
class AlightingAlarmService {
  AlightingAlarmService._();

  static const MethodChannel _channel =
      MethodChannel('com.devground.daegubus/alighting_alarm');

  /// 하차 알람은 Android 네이티브 서비스로만 동작한다.
  static bool get isSupported => Platform.isAndroid;

  static Future<AlightingAlarmStartResult> start({
    required RouteStation target,
    String? effectiveStationId,
    required List<RouteStation> routeStations,
    String? routeNo,
    int radiusMeters = AlightingAlarmPlan.defaultRadiusMeters,
    bool alarmSound = false,
  }) async {
    if (!Platform.isAndroid) return AlightingAlarmStartResult.unsupported;

    var location = await Permission.locationWhenInUse.status;
    if (!location.isGranted) {
      location = await Permission.locationWhenInUse.request();
    }
    if (location.isPermanentlyDenied) {
      return AlightingAlarmStartResult.locationPermanentlyDenied;
    }
    if (!location.isGranted && !location.isLimited) {
      return AlightingAlarmStartResult.locationDenied;
    }

    if (!await Permission.location.serviceStatus.isEnabled) {
      return AlightingAlarmStartResult.locationServiceOff;
    }

    // Android 13+ 알림 권한. 거부돼도 진동·음성은 동작하므로 시작은 한다.
    var notification = await Permission.notification.status;
    if (!notification.isGranted) {
      notification = await Permission.notification.request();
    }

    try {
      await _channel.invokeMethod<dynamic>(
        'startAlightingAlarm',
        AlightingAlarmPlan.buildStartArguments(
          target: target,
          effectiveStationId: effectiveStationId,
          routeStations: routeStations,
          routeNo: routeNo,
          radiusMeters: radiusMeters,
          alarmSound: alarmSound,
        ),
      );
      logMessage('🔔 하차 알람 시작: ${target.stationName} (${radiusMeters}m)',
          level: LogLevel.info);
      return notification.isGranted
          ? AlightingAlarmStartResult.started
          : AlightingAlarmStartResult.startedWithoutNotification;
    } on PlatformException catch (e) {
      logMessage('❌ 하차 알람 시작 실패: ${e.code} ${e.message}',
          level: LogLevel.error);
      if (e.code == 'NO_COORDINATES') {
        return AlightingAlarmStartResult.noCoordinates;
      }
      return AlightingAlarmStartResult.failed;
    } catch (e) {
      logMessage('❌ 하차 알람 시작 오류: $e', level: LogLevel.error);
      return AlightingAlarmStartResult.failed;
    }
  }

  static Future<void> stop() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('stopAlightingAlarm');
    } catch (e) {
      logMessage('❌ 하차 알람 중지 오류: $e', level: LogLevel.error);
    }
  }

  static Future<AlightingAlarmStatus> status() async {
    if (!Platform.isAndroid) return AlightingAlarmStatus.inactive;
    try {
      final raw = await _channel
          .invokeMapMethod<String, dynamic>('getAlightingAlarmStatus');
      if (raw == null) return AlightingAlarmStatus.inactive;
      return AlightingAlarmStatus(
        active: raw['active'] == true,
        targetStationId: raw['targetStationId'] as String?,
        targetName: raw['targetName'] as String?,
        routeNo: raw['routeNo'] as String?,
      );
    } catch (e) {
      logMessage('❌ 하차 알람 상태 조회 오류: $e', level: LogLevel.error);
      return AlightingAlarmStatus.inactive;
    }
  }
}
