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
/// 한쪽만 알려진 경우 유일한 정류장만 쓴다. 두 ID가 노선에서 서로 모순되거나
/// 반복 구간을 구분할 수 없으면 추정하지 않는다. 지도상의 실측 위치는 별개다.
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
      if (next.stationId == bus.fix.nextStopId &&
          (next.latitude ?? 0) != 0 &&
          (next.longitude ?? 0) != 0) {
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
  final prev = <int>[];
  final next = <int>[];
  final exact = <int>[];
  for (var i = 0; i < stations.length; i++) {
    if (prevId.isNotEmpty && stations[i].stationId == prevId) {
      prev.add(i);
      if (nextId.isNotEmpty &&
          i + 1 < stations.length &&
          stations[i + 1].stationId == nextId) {
        exact.add(i);
      }
    }
    if (nextId.isNotEmpty && stations[i].stationId == nextId) next.add(i);
  }
  if (exact.length == 1) return exact.single;
  if (prev.isNotEmpty && next.isNotEmpty) return null;
  if (prev.length == 1 && prev.single < stations.length - 1) return prev.single;
  if (next.length == 1 && next.single > 0) return next.single - 1;
  return null;
}
