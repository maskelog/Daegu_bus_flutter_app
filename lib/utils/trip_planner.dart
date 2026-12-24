import 'dart:math' as math;

import '../models/route_station.dart';

/// 출발·도착 빠른 설정의 순수 계산 (네트워크 없음, 테스트 대상)
class TripPlanner {
  TripPlanner._();

  /// 두 정류장 노선 목록에 함께 있는 노선 번호. 출발 쪽 순서를 따른다.
  static List<String> commonRouteNos(
    Iterable<String> originRoutes,
    Iterable<String> destinationRoutes,
  ) {
    final destination = destinationRoutes.map(_normalize).toSet();
    final seen = <String>{};
    return [
      for (final route in originRoutes.map(_normalize))
        if (route.isNotEmpty && destination.contains(route) && seen.add(route))
          route,
    ];
  }

  /// 노선 정류장 목록에서 출발 → 도착 구간을 찾는다.
  ///
  /// 출발 정류장 뒤에 나오는 가장 가까운 도착 정류장을 고른다. 도착이 출발보다
  /// 앞에만 있거나 다른 방향 목록에만 있으면 null. 같은 정류장이 두 번 나오는 순환 노선도 다룬다.
  static TripLeg? findLeg(
    List<RouteStation> stations, {
    required Set<String> originIds,
    required Set<String> destinationIds,
  }) {
    TripLeg? best;
    for (var i = 0; i < stations.length; i++) {
      if (!originIds.contains(stations[i].stationId)) continue;
      for (var j = i + 1; j < stations.length; j++) {
        if (stations[j].direction != stations[i].direction) break;
        if (!destinationIds.contains(stations[j].stationId)) continue;
        if (best == null || j - i < best.stopCount) {
          best = TripLeg(originIndex: i, destinationIndex: j, stations: stations);
        }
        break;
      }
    }
    return best;
  }

  /// 두 좌표 사이 거리(m, 하버사인)
  static double distanceMeters(
      double lat1, double lng1, double lat2, double lng2) {
    const earthRadius = 6371000.0;
    double rad(double degree) => degree * math.pi / 180;
    final dLat = rad(lat2 - lat1);
    final dLng = rad(lng2 - lng1);
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(rad(lat1)) *
            math.cos(rad(lat2)) *
            math.pow(math.sin(dLng / 2), 2);
    return earthRadius * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static String _normalize(String routeNo) => routeNo.trim();
}

/// 한 노선에서의 출발 → 도착 구간
class TripLeg {
  final int originIndex;
  final int destinationIndex;
  final List<RouteStation> stations;

  const TripLeg({
    required this.originIndex,
    required this.destinationIndex,
    required this.stations,
  });

  /// 출발 정류장에서 도착 정류장까지 지나는 정거장 수
  int get stopCount => destinationIndex - originIndex;

  RouteStation get destination => stations[destinationIndex];
}
