import '../models/route_station.dart';
import 'trip_planner.dart';

/// 노선의 한 방향: 기점에서 종점까지 이어지는 정류장들
class RouteDirection {
  /// BIS `moveDir` (보통 '0' 또는 '1', 모르면 빈 문자열)
  final String code;
  final List<RouteStation> stations;

  const RouteDirection(this.code, this.stations);

  /// 이 방향의 마지막 정류장 이름. 뒤의 "(종점)2" 같은 표시는 뺀다.
  String get terminal {
    final name = stations.last.stationName.trim();
    final short = name.replaceFirst(RegExp(r'\s*\(종점\)\s*\d*$'), '');
    return short.isEmpty ? name : short;
  }

  /// "화원고등학교 방향"
  String get label => '$terminal 방향';

  /// 이 방향에서 [lat], [lng]에 가장 가까운 정류장. 좌표가 있는 정류장이 없으면 null.
  NearestRouteStop? nearestTo(double lat, double lng) {
    NearestRouteStop? best;
    for (final station in stations) {
      final stopLat = station.latitude ?? 0;
      final stopLng = station.longitude ?? 0;
      if (stopLat == 0 || stopLng == 0) continue;
      final meters = TripPlanner.distanceMeters(lat, lng, stopLat, stopLng);
      if (best == null || meters < best.meters) {
        best = NearestRouteStop(station, meters);
      }
    }
    return best;
  }
}

class NearestRouteStop {
  final RouteStation station;

  /// 내 위치에서 정류장까지 직선거리(m)
  final double meters;

  const NearestRouteStop(this.station, this.meters);
}

/// 노선 정류장을 방향별로 나눈다. 방향 안에서는 순번대로 늘어놓는다.
List<RouteDirection> splitRouteDirections(List<RouteStation> stations) {
  final sorted = [...stations]..sort(RouteStation.compareInRoute);
  final byCode = <String, List<RouteStation>>{};
  for (final station in sorted) {
    (byCode[station.direction] ??= []).add(station);
  }
  return [
    for (final entry in byCode.entries) RouteDirection(entry.key, entry.value),
  ];
}

/// "120m", "1.2km"
String formatMeters(double meters) => meters < 1000
    ? '${(meters / 10).round() * 10}m'
    : '${(meters / 1000).toStringAsFixed(1)}km';
