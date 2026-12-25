import '../models/bus_arrival.dart';
import '../models/commute_trip.dart';
import '../models/route_station.dart';
import '../utils/trip_planner.dart';
import 'api_service.dart';

/// 출발 → 도착 사이를 다니는 버스 한 대(노선 한 방향)
class TripRouteOption {
  final String routeNo;
  final String routeId;
  final TripLeg leg;

  /// 실제로 타는 정류장. 고른 출발 정류장이거나 걸어갈 수 있는 근처(길 건너편 등) 정류장.
  final TripStop boardingStop;

  /// 고른 출발 정류장에서 [boardingStop]까지 거리(m). 같은 정류장이면 0.
  final double walkMeters;

  /// 내리는 정류장([TripLeg.destination])에서 고른 도착 정류장까지 거리(m). 같으면 0.
  final double alightWalkMeters;

  /// 탈 정류장 도착 정보. 지금 운행 정보가 없으면 null.
  final BusArrival? arrival;

  const TripRouteOption({
    required this.routeNo,
    required this.routeId,
    required this.leg,
    required this.boardingStop,
    this.walkMeters = 0,
    this.alightWalkMeters = 0,
    this.arrival,
  });

  /// 고른 출발 정류장이 아닌 근처 정류장에서 타는지
  bool get boardsElsewhere => walkMeters > 0;

  /// 고른 도착 정류장이 아닌 근처 정류장에서 내리는지
  bool get alightsElsewhere => alightWalkMeters > 0;

  /// 다음 버스까지 남은 분. 운행 정보가 없거나 운행 종료면 null.
  int? get nextMinutes {
    final bus = arrival?.firstBus;
    if (bus == null || bus.isOutOfService) return null;
    final minutes = bus.getRemainingMinutes();
    return minutes < 0 ? null : minutes;
  }
}

typedef CommuteArrival = ({BusArrival arrival, TripStop stop});

class TripSearchResult {
  final List<TripRouteOption> options;

  /// 두 정류장 근처를 모두 지나지만 이 방향으로는 가지 않아 뺀 노선 번호
  final List<String> oppositeRouteNos;

  /// 로컬 DB 기준으로 두 정류장(근처 포함)을 함께 지나는 노선이 하나도 없음
  final bool noCommonRoute;

  const TripSearchResult({
    required this.options,
    this.oppositeRouteNos = const [],
    this.noCommonRoute = false,
  });

  int get oppositeDirectionCount => oppositeRouteNos.length;

  List<String> get routeNos =>
      {for (final option in options) option.routeNo}.toList();

  /// 실제로 타는 정류장들 (중복 없이, 결과 순서)
  List<TripStop> get boardingStops {
    final stops = <TripStop>[];
    for (final option in options) {
      if (!stops.any((stop) => stop.sameAs(option.boardingStop))) {
        stops.add(option.boardingStop);
      }
    }
    return stops;
  }
}

/// 출발·도착 빠른 설정의 조회.
///
/// 1) 고른 정류장과 걸어갈 수 있는 근처 정류장(길 건너편 포함)을 로컬 DB에서 모으고
/// 2) 로컬 DB의 정류장별 노선 목록으로 양쪽을 함께 지나는 노선을 바로 고른 뒤
/// 3) 탈 정류장 도착 정보로 지금 오는 버스와 노선 ID를 얻고
/// 4) 노선 정류장 순서로 출발 → 도착 방향이 맞는지 확인한다.
class TripSearchService {
  TripSearchService._();

  /// 탈 때 함께 찾는 근처 정류장 반경. 길 건너편 정류장이 대개 20~80m에 있다.
  static const double boardingWalkMeters = 150;

  /// 내릴 때 함께 찾는 반경. 내린 뒤 조금 걷는 것은 괜찮으므로 더 넓다.
  static const double alightingWalkMeters = 300;

  /// 노선 정류장 목록은 거의 바뀌지 않으므로 앱이 떠 있는 동안 기억한다.
  static final Map<String, List<RouteStation>> _routeStationsCache = {};
  static final Map<String, List<String>> _routeIdsByNoCache = {};

  static Future<TripSearchResult> search(
    TripStop origin,
    TripStop destination,
  ) async {
    final groups = await Future.wait([
      walkGroup(origin, radiusMeters: boardingWalkMeters),
      walkGroup(destination, radiusMeters: alightingWalkMeters),
    ]);
    final origins = groups[0];
    final destinations = groups[1];
    // 그룹의 첫 정류장은 고른 정류장(좌표를 채운 것). 걷는 거리는 이것을 기준으로 잰다.
    final originAnchor = origins.first;
    final destinationAnchor = destinations.first;
    final destinationIds = {for (final stop in destinations) ...stop.ids};
    double alightWalk(TripLeg leg) {
      final id = leg.destination.stationId;
      for (final stop in destinations) {
        if (stop.ids.contains(id)) return _distance(destinationAnchor, stop);
      }
      return 0;
    }

    final routeLists = await ApiService.getStationRouteLists({
      for (final stop in [...origins, ...destinations]) ...stop.ids,
    });
    List<String> routesOf(TripStop stop) => [
      for (final id in stop.ids) ...?routeLists[id],
    ];
    final destinationRoutes = [
      for (final stop in destinations) ...routesOf(stop),
    ];

    // 탈 수 있는 정류장마다 도착 쪽과 겹치는 노선
    final routeNosByOrigin = <TripStop, List<String>>{};
    for (final stop in origins) {
      final common = TripPlanner.commonRouteNos(
        routesOf(stop),
        destinationRoutes,
      );
      if (common.isNotEmpty) routeNosByOrigin[stop] = common;
    }
    if (routeNosByOrigin.isEmpty) {
      return const TripSearchResult(options: [], noCommonRoute: true);
    }

    final originStops = routeNosByOrigin.keys.toList();
    final arrivalLists = await Future.wait(originStops.map(_arrivals));
    final arrivalsByOrigin = {
      for (var i = 0; i < originStops.length; i++)
        originStops[i]: arrivalLists[i],
    };

    // (탈 정류장, 노선 ID) 후보: 도착 정보에 있으면 그 노선 ID, 없으면 노선 검색
    final candidates =
        <
          ({TripStop stop, String routeNo, String routeId, BusArrival? arrival})
        >[];
    for (final entry in routeNosByOrigin.entries) {
      final arrivals = arrivalsByOrigin[entry.key] ?? const <BusArrival>[];
      for (final routeNo in entry.value) {
        final matching = arrivals.where((a) => a.routeNo.trim() == routeNo);
        if (matching.isNotEmpty) {
          for (final arrival in matching) {
            candidates.add((
              stop: entry.key,
              routeNo: routeNo,
              routeId: arrival.routeId,
              arrival: arrival,
            ));
          }
        } else {
          for (final routeId in await _routeIdsFor(routeNo)) {
            candidates.add((
              stop: entry.key,
              routeNo: routeNo,
              routeId: routeId,
              arrival: null,
            ));
          }
        }
      }
    }

    final checked = await Future.wait([
      for (final candidate in candidates)
        if (candidate.routeId.isNotEmpty)
          routeStations(candidate.routeId).then(
            (stations) => (
              candidate: candidate,
              loaded: stations.isNotEmpty,
              leg: TripPlanner.findLeg(
                stations,
                originIds: candidate.stop.ids,
                destinationIds: destinationIds,
              ),
            ),
          ),
    ]);

    // 같은 노선 ID는 한 번만: 고른 정류장 → 가까운 근처 정류장 순으로 먼저 맞는 것
    final options = <TripRouteOption>[];
    final usedRouteIds = <String>{};
    final loadedRouteNos = <String, String>{}; // routeId → routeNo
    for (final stop in origins) {
      for (final result in checked) {
        final candidate = result.candidate;
        if (result.loaded) {
          loadedRouteNos[candidate.routeId] = candidate.routeNo;
        }
        final leg = result.leg;
        if (candidate.stop != stop || leg == null) continue;
        if (!usedRouteIds.add(candidate.routeId)) continue;
        options.add(
          TripRouteOption(
            routeNo: candidate.routeNo,
            routeId: candidate.routeId,
            leg: leg,
            boardingStop: stop,
            walkMeters: _distance(originAnchor, stop),
            alightWalkMeters: alightWalk(leg),
            arrival: candidate.arrival,
          ),
        );
      }
    }
    sortOptions(options);
    final usedRouteNos = {for (final option in options) option.routeNo};
    return TripSearchResult(
      options: options,
      oppositeRouteNos: {
        for (final entry in loadedRouteNos.entries)
          if (!usedRouteIds.contains(entry.key) &&
              !usedRouteNos.contains(entry.value))
            entry.value,
      }.toList(),
    );
  }

  /// 고른 정류장과 걸어갈 수 있는 근처 정류장. 고른 정류장이 맨 앞, 나머지는 가까운 순.
  static Future<List<TripStop>> walkGroup(
    TripStop stop, {
    double radiusMeters = boardingWalkMeters,
  }) async {
    stop = await _withCoordinates(stop);
    final lat = stop.latitude;
    final lng = stop.longitude;
    if (lat == null || lng == null) return [stop];
    try {
      final nearby = await ApiService.findNearbyStations(
        lat,
        lng,
        radiusMeters: radiusMeters,
      );
      final group = [stop];
      final others = nearby.map(TripStop.fromBusStop).toList()
        ..sort((a, b) => _distance(stop, a).compareTo(_distance(stop, b)));
      for (final other in others) {
        if (_distance(stop, other) > radiusMeters) continue;
        if (group.any((member) => member.sameAs(other))) continue;
        group.add(other);
      }
      return group;
    } catch (_) {
      return [stop];
    }
  }

  /// 좌표가 없는 정류장(예전에 저장한 길, 좌표 없는 즐겨찾기 등)은 로컬 DB에서 채운다.
  static Future<TripStop> _withCoordinates(TripStop stop) async {
    if (stop.latitude != null && stop.longitude != null) return stop;
    try {
      final found = await ApiService.searchStationsLocal(stop.id);
      for (final candidate in found) {
        final withCoordinates = TripStop.fromBusStop(candidate);
        if (withCoordinates.sameAs(stop) && withCoordinates.latitude != null) {
          return TripStop(
            id: stop.id,
            stationId: stop.stationId,
            name: stop.name,
            latitude: withCoordinates.latitude,
            longitude: withCoordinates.longitude,
          );
        }
      }
    } catch (_) {
      // 좌표 없이 그 정류장만 쓴다.
    }
    return stop;
  }

  /// 저장한 출퇴근길의 다음 버스들 (홈 카드용). 실제 승차 정류장과 노선 ID가 모두 맞아야 한다.
  static Future<List<CommuteArrival>> upcomingArrivals(CommuteTrip trip) async {
    if (trip.boardingRoutes.isEmpty) {
      // 구버전 즐겨찾기는 노선 번호만 보고 다른 방향을 안내하지 않고 다시 검증한다.
      final result = await search(trip.origin, trip.destination);
      final wanted = trip.routeNos.toSet();
      return [
        for (final option in result.options)
          if (option.arrival != null &&
              (wanted.isEmpty || wanted.contains(option.routeNo)))
            (arrival: option.arrival!, stop: option.boardingStop),
      ];
    }

    final stops = <TripStop>[];
    for (final route in trip.boardingRoutes) {
      if (!stops.any(route.stop.sameAs)) stops.add(route.stop);
    }
    final perStop = await Future.wait(stops.map(_arrivals));
    return selectBoardingArrivals(trip.boardingRoutes, [
      for (var i = 0; i < stops.length; i++)
        for (final arrival in perStop[i]) (arrival: arrival, stop: stops[i]),
    ]);
  }

  static List<CommuteArrival> selectBoardingArrivals(
    List<CommuteBoardingRoute> routes,
    List<CommuteArrival> arrivals,
  ) {
    final byRoute = <String, CommuteArrival>{};
    for (final item in arrivals) {
      final routeId = item.arrival.routeId.trim();
      if (!routes.any(
        (route) => route.routeId == routeId && route.stop.sameAs(item.stop),
      )) {
        continue;
      }
      final existing = byRoute[routeId];
      if (existing == null ||
          _minutes(item.arrival) < _minutes(existing.arrival)) {
        byRoute[routeId] = item;
      }
    }
    return byRoute.values.toList();
  }

  /// 자주 타는 버스가 맨 앞, 그다음 곧 오는 버스, 운행 정보 없는 노선은 정거장 수가 적은 순으로 뒤
  static void sortOptions(
    List<TripRouteOption> options, {
    String? preferredRouteNo,
  }) {
    options.sort((a, b) {
      if (preferredRouteNo != null) {
        final ap = a.routeNo == preferredRouteNo;
        final bp = b.routeNo == preferredRouteNo;
        if (ap != bp) return ap ? -1 : 1;
      }
      final am = a.nextMinutes;
      final bm = b.nextMinutes;
      if (am != null && bm != null && am != bm) return am.compareTo(bm);
      if ((am == null) != (bm == null)) return am == null ? 1 : -1;
      return a.leg.stopCount.compareTo(b.leg.stopCount);
    });
  }

  static int _minutes(BusArrival arrival) {
    final bus = arrival.firstBus;
    if (bus == null || bus.isOutOfService) return 1 << 20;
    final minutes = bus.getRemainingMinutes();
    return minutes < 0 ? 1 << 20 : minutes;
  }

  static double _distance(TripStop a, TripStop b) {
    if (a.sameAs(b)) return 0;
    if (a.latitude == null ||
        a.longitude == null ||
        b.latitude == null ||
        b.longitude == null) {
      return 0;
    }
    return TripPlanner.distanceMeters(
      a.latitude!,
      a.longitude!,
      b.latitude!,
      b.longitude!,
    );
  }

  static Future<List<BusArrival>> _arrivals(TripStop stop) async {
    try {
      return await ApiService.getStationInfo(stop.stationId);
    } catch (_) {
      return const [];
    }
  }

  static Future<List<String>> _routeIdsFor(String routeNo) async {
    final cached = _routeIdsByNoCache[routeNo];
    if (cached != null) return cached;
    try {
      final routes = await ApiService.searchBusRoutes(routeNo);
      final ids = [
        for (final route in routes)
          if (route.routeNo.trim() == routeNo && route.id.isNotEmpty) route.id,
      ];
      _routeIdsByNoCache[routeNo] = ids;
      return ids;
    } catch (_) {
      return const [];
    }
  }

  /// 노선 정류장 목록(방향 → 순서). 한 번 받으면 앱이 떠 있는 동안 다시 쓴다.
  static Future<List<RouteStation>> routeStations(String routeId) async {
    final cached = _routeStationsCache[routeId];
    if (cached != null) return cached;
    try {
      final data = await ApiService.getRouteStations(routeId);
      final stations =
          data
              .map((s) => RouteStation.fromJson(Map<String, dynamic>.from(s)))
              .toList()
            ..sort(RouteStation.compareInRoute);
      if (stations.isNotEmpty) _routeStationsCache[routeId] = stations;
      return stations;
    } catch (_) {
      return const [];
    }
  }
}
