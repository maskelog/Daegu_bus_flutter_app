import '../models/route_station.dart';
import '../services/accubus_service.dart';
import 'trip_planner.dart';

/// 노선도 목록에서 초정밀 차량이 놓일 자리: [afterIndex]번 정류장과 그다음 정류장 사이.
class PrecisionBusPlacement {
  final int afterIndex;
  final PrecisionBus bus;

  /// 다음 정류장까지 남은 직선거리(m). 좌표가 없으면 null.
  final double? metersToNext;

  const PrecisionBusPlacement({
    required this.afterIndex,
    required this.bus,
    this.metersToNext,
  });
}

/// 차량의 직전·다음 정류장 ID로 노선 정류장 목록 안의 자리를 찾는다.
///
/// 같은 정류장이 양방향에 다 있으면(기·종점 등) 다음 정류장까지 맞는 쪽을 고른다.
/// 직전 정류장을 못 찾으면 다음 정류장 바로 앞에 둔다. 둘 다 없으면 뺀다.
List<PrecisionBusPlacement> placePrecisionBuses(
  List<RouteStation> stations,
  List<PrecisionBus> buses,
) {
  final placements = <PrecisionBusPlacement>[];
  for (final bus in buses) {
    final index = _afterIndex(stations, bus.fix.prevStopId, bus.fix.nextStopId);
    if (index == null) continue;
    double? meters;
    if (index + 1 < stations.length) {
      final next = stations[index + 1];
      if ((next.latitude ?? 0) != 0 && (next.longitude ?? 0) != 0) {
        meters = TripPlanner.distanceMeters(
          bus.fix.latitude,
          bus.fix.longitude,
          next.latitude!,
          next.longitude!,
        );
      }
    }
    placements.add(
      PrecisionBusPlacement(afterIndex: index, bus: bus, metersToNext: meters),
    );
  }
  placements.sort((a, b) {
    final byIndex = a.afterIndex.compareTo(b.afterIndex);
    if (byIndex != 0) return byIndex;
    // 같은 구간이면 다음 정류장에서 먼 차가 먼저(위쪽)
    return (b.metersToNext ?? 0).compareTo(a.metersToNext ?? 0);
  });
  return placements;
}

int? _afterIndex(List<RouteStation> stations, String prevId, String nextId) {
  int? fallback;
  for (var i = 0; i < stations.length; i++) {
    if (prevId.isEmpty || stations[i].stationId != prevId) continue;
    final hasNext = i + 1 < stations.length;
    if (hasNext && stations[i + 1].stationId == nextId) return i;
    fallback ??= i;
  }
  if (fallback != null) return fallback;
  if (nextId.isNotEmpty) {
    for (var i = 1; i < stations.length; i++) {
      if (stations[i].stationId == nextId) return i - 1;
    }
  }
  return null;
}
