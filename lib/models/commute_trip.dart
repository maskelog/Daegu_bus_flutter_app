import 'bus_stop.dart';

/// 출발·도착 빠른 설정에서 쓰는 정류장. 저장·비교에 필요한 값만 담는다.
class TripStop {
  /// 로컬 DB의 bsId (검색 결과의 [BusStop.id])
  final String id;

  /// 도착 정보 API용 stationId(7로 시작하는 10자리). 모르면 [id]와 같다.
  final String stationId;
  final String name;

  /// 근처(길 건너편 등) 정류장을 함께 찾는 데 쓰는 좌표. 모르면 null.
  final double? latitude;
  final double? longitude;

  const TripStop({
    required this.id,
    required this.stationId,
    required this.name,
    this.latitude,
    this.longitude,
  });

  factory TripStop.fromBusStop(BusStop stop) {
    final stationId = (stop.stationId?.trim().isNotEmpty ?? false)
        ? stop.stationId!.trim()
        : stop.id;
    final hasCoordinates =
        (stop.latitude ?? 0) != 0 && (stop.longitude ?? 0) != 0;
    return TripStop(
      id: stop.id,
      stationId: stationId,
      name: stop.name,
      latitude: hasCoordinates ? stop.latitude : null,
      longitude: hasCoordinates ? stop.longitude : null,
    );
  }

  /// 노선 정류장·DB와 맞춰 볼 때 쓰는 ID들
  Set<String> get ids =>
      {id, stationId}..removeWhere((value) => value.trim().isEmpty);

  bool sameAs(TripStop other) => ids.intersection(other.ids).isNotEmpty;

  factory TripStop.fromJson(Map<String, dynamic> json) => TripStop(
    id: (json['id'] ?? '').toString(),
    stationId: (json['stationId'] ?? json['id'] ?? '').toString(),
    name: (json['name'] ?? '').toString(),
    latitude: (json['latitude'] as num?)?.toDouble(),
    longitude: (json['longitude'] as num?)?.toDouble(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'stationId': stationId,
    'name': name,
    if (latitude != null) 'latitude': latitude,
    if (longitude != null) 'longitude': longitude,
  };
}

/// 출근·퇴근 즐겨찾기 칸
enum CommuteSlot {
  work('출근'),
  home('퇴근');

  final String label;
  const CommuteSlot(this.label);

  /// 지금 시각에 먼저 보여 줄 칸: 오전은 출근, 오후는 퇴근
  static CommuteSlot suggestedAt(DateTime time) =>
      time.hour < 12 ? CommuteSlot.work : CommuteSlot.home;

  static CommuteSlot? fromName(String? name) {
    for (final slot in CommuteSlot.values) {
      if (slot.name == name) return slot;
    }
    return null;
  }
}

/// 방향 확인을 마친 실제 승차 정류장과 노선 ID의 조합.
class CommuteBoardingRoute {
  final String routeId;
  final TripStop stop;

  const CommuteBoardingRoute({required this.routeId, required this.stop});

  static CommuteBoardingRoute? fromJson(Map<String, dynamic> json) {
    final routeId = json['routeId']?.toString().trim();
    final stop = json['stop'];
    if (routeId == null || routeId.isEmpty || stop is! Map) return null;
    return CommuteBoardingRoute(
      routeId: routeId,
      stop: TripStop.fromJson(Map<String, dynamic>.from(stop)),
    );
  }

  Map<String, dynamic> toJson() => {'routeId': routeId, 'stop': stop.toJson()};
}

/// 저장한 출근길·퇴근길: 출발·도착 정류장과 그 사이를 다니는 버스
class CommuteTrip {
  final CommuteSlot slot;
  final TripStop origin;
  final TripStop destination;

  /// 저장할 때 방향까지 확인한 노선 번호들. 홈 카드에서 도착 정보를 거르는 데 쓴다.
  final List<String> routeNos;

  /// 주로 타는 버스. 있으면 홈 카드와 결과 목록에서 맨 앞에 둔다.
  final String? preferredRouteNo;

  /// 실제로 타는 정류장들. 출발 정류장 대신 길 건너편 등 근처 정류장에서 타는
  /// 버스가 있으면 그 정류장도 들어간다. 비어 있으면 [origin] 하나.
  final List<TripStop> boardingStops;
  final List<CommuteBoardingRoute> boardingRoutes;

  const CommuteTrip({
    required this.slot,
    required this.origin,
    required this.destination,
    this.routeNos = const [],
    this.preferredRouteNo,
    this.boardingStops = const [],
    this.boardingRoutes = const [],
  });

  /// 홈 카드에서 도착 정보를 불러올 정류장들
  List<TripStop> get arrivalStops =>
      boardingStops.isEmpty ? [origin] : boardingStops;

  static CommuteTrip? fromJson(Map<String, dynamic> json) {
    final slot = CommuteSlot.fromName(json['slot']?.toString());
    final origin = json['origin'];
    final destination = json['destination'];
    if (slot == null || origin is! Map || destination is! Map) return null;
    final preferred = json['preferredRouteNo']?.toString();
    return CommuteTrip(
      slot: slot,
      origin: TripStop.fromJson(Map<String, dynamic>.from(origin)),
      destination: TripStop.fromJson(Map<String, dynamic>.from(destination)),
      routeNos: (json['routeNos'] as List? ?? const [])
          .map((routeNo) => routeNo.toString())
          .toList(),
      preferredRouteNo: preferred == null || preferred.isEmpty
          ? null
          : preferred,
      boardingRoutes: (json['boardingRoutes'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (item) =>
                CommuteBoardingRoute.fromJson(Map<String, dynamic>.from(item)),
          )
          .whereType<CommuteBoardingRoute>()
          .toList(),
      boardingStops: [
        for (final stop in json['boardingStops'] as List? ?? const [])
          if (stop is Map) TripStop.fromJson(Map<String, dynamic>.from(stop)),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'slot': slot.name,
    'origin': origin.toJson(),
    'destination': destination.toJson(),
    'routeNos': routeNos,
    if (preferredRouteNo != null) 'preferredRouteNo': preferredRouteNo,
    if (boardingRoutes.isNotEmpty)
      'boardingRoutes': [for (final route in boardingRoutes) route.toJson()],
    if (boardingStops.isNotEmpty)
      'boardingStops': [for (final stop in boardingStops) stop.toJson()],
  };
}
