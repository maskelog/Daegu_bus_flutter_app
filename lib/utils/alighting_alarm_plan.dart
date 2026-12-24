import '../models/route_station.dart';

/// 하차 알람 시작 요청을 만드는 순수 함수 모음 (플랫폼 채널 없이 테스트 가능).
class AlightingAlarmPlan {
  AlightingAlarmPlan._();

  /// 도착 반경 선택지 (미터)
  static const List<int> radiusOptions = [200, 300, 500];
  static const int defaultRadiusMeters = 300;

  /// 하차 정류장과 같은 방향에서, 그보다 앞선 노선 정류장 목록 (노선 순서).
  ///
  /// 순환 노선처럼 같은 정류장이 두 번 나오는 경우를 위해 정류장 ID가 아니라
  /// `sequenceNo`로 자른다. 승차 위치를 모르므로 기점부터 모두 넘기고,
  /// 네이티브 쪽이 GPS로 현재 정류장을 찾는다.
  static List<RouteStation> stationsBefore(
    List<RouteStation> routeStations,
    RouteStation target,
  ) {
    final sorted = [...routeStations]
      ..sort(RouteStation.compareInRoute);
    return sorted
        .where((s) => s.direction == target.direction)
        .where((s) => s.sequenceNo < target.sequenceNo)
        .where((s) => s.stationId.isNotEmpty)
        .toList();
  }

  /// `com.devground.daegubus/alighting_alarm` 채널의 `startAlightingAlarm` 인자.
  static Map<String, dynamic> buildStartArguments({
    required RouteStation target,
    String? effectiveStationId,
    required List<RouteStation> routeStations,
    String? routeNo,
    int radiusMeters = defaultRadiusMeters,
    bool alarmSound = false,
  }) {
    final targetIds = <String>{
      if (target.stationId.isNotEmpty) target.stationId,
      if (effectiveStationId != null && effectiveStationId.isNotEmpty)
        effectiveStationId,
    }.toList();

    return {
      'targetIds': targetIds,
      'targetName': target.stationName,
      'routeNo': routeNo ?? '',
      'radiusMeters': radiusMeters,
      'alarmSound': alarmSound,
      'previousStops': stationsBefore(routeStations, target)
          .map((s) => {
                'ids': [s.stationId],
                'name': s.stationName,
              })
          .toList(),
    };
  }
}
