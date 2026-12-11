/// 네이티브 하차 알람 서비스의 현재 상태 (`getAlightingAlarmStatus` 결과).
class AlightingAlarmStatus {
  final bool active;
  final String? targetStationId;
  final String? targetName;
  final String? routeNo;

  /// 노선 순서의 정류장 이름. 마지막이 하차 정류장이다.
  final List<String> stopNames;

  /// 마지막 위치 기준 하차 정류장까지의 직선 거리 (위치를 아직 못 받았으면 null)
  final double? distanceMeters;

  /// 하차 정류장까지 남은 정거장 수 (1 = 다음 정류장, 추정 불가면 null)
  final int? remainingStops;

  /// 도착 알림이 울린 뒤
  final bool arrived;

  const AlightingAlarmStatus({
    required this.active,
    this.targetStationId,
    this.targetName,
    this.routeNo,
    this.stopNames = const [],
    this.distanceMeters,
    this.remainingStops,
    this.arrived = false,
  });

  static const inactive = AlightingAlarmStatus(active: false);

  factory AlightingAlarmStatus.fromMap(Map<String, dynamic> raw) {
    final names = raw['stopNames'];
    return AlightingAlarmStatus(
      active: raw['active'] == true,
      targetStationId: raw['targetStationId'] as String?,
      targetName: raw['targetName'] as String?,
      routeNo: raw['routeNo'] as String?,
      stopNames: names is List ? names.whereType<String>().toList() : const [],
      distanceMeters: (raw['distanceMeters'] as num?)?.toDouble(),
      remainingStops: (raw['remainingStops'] as num?)?.toInt(),
      arrived: raw['arrived'] == true,
    );
  }

  /// [stopNames] 안에서 현재 가장 가까운 정류장의 위치. 모르면 null.
  int? get currentStopIndex {
    final remaining = remainingStops;
    if (remaining == null || stopNames.isEmpty) return null;
    return (stopNames.length - 1 - remaining).clamp(0, stopNames.length - 1);
  }

  /// "1.2km", "350m" (10m 단위)
  static String formatDistance(double meters) {
    if (meters >= 1000) return '${(meters / 1000).toStringAsFixed(1)}km';
    return '${(meters / 10).floor() * 10}m';
  }
}
