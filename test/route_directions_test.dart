import 'package:daegu_bus_app/models/bus_route.dart';
import 'package:daegu_bus_app/models/route_station.dart';
import 'package:daegu_bus_app/services/accubus_service.dart';
import 'package:daegu_bus_app/utils/alighting_alarm_plan.dart';
import 'package:daegu_bus_app/utils/favorite_route_store.dart';
import 'package:daegu_bus_app/utils/precision_bus_placement.dart';
import 'package:daegu_bus_app/utils/route_directions.dart';
import 'package:daegu_bus_app/utils/trip_planner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// BIS처럼 방향마다 순번이 1부터 다시 시작하는 노선. 기점 T는 양방향에 다 있다.
RouteStation _station(String id, String direction, int seq, double lat) =>
    RouteStation(
      stationId: id,
      stationName: id,
      sequenceNo: seq,
      direction: direction,
      latitude: lat,
      longitude: 128.6,
    );

final _out = [
  _station('T', '0', 1, 35.80),
  _station('A', '0', 2, 35.81),
  _station('B', '0', 3, 35.82),
];
final _back = [
  _station('b', '1', 1, 35.8201),
  _station('a', '1', 2, 35.8101),
  _station('T', '1', 3, 35.80),
];

/// 순번만으로 정렬했을 때처럼 두 방향이 섞인 목록
final _interleaved = [
  for (var i = 0; i < 3; i++) ...[_out[i], _back[i]],
];

PrecisionBus _bus(String moveDir, String prev, String next) => PrecisionBus(
  crfId: '9',
  vehicleNo: '2240',
  moveDir: moveDir,
  recentPath: const [],
  fix: AccubusFix(
    crfId: '9',
    posNo: 8,
    latitude: 35.81,
    longitude: 128.6,
    heading: 0,
    speedKmh: 0,
    prevStopId: prev,
    nextStopId: next,
    nextStopName: '',
    gpsTime: '171100',
    path: const [],
    cursor: null,
  ),
);

void main() {
  test('섞인 목록을 방향별로 나누고 방향 안에서는 순번대로 둔다', () {
    final directions = splitRouteDirections(_interleaved);
    expect(directions.map((d) => d.code), ['0', '1']);
    expect(directions[0].stations.map((s) => s.stationId), ['T', 'A', 'B']);
    expect(directions[1].stations.map((s) => s.stationId), ['b', 'a', 'T']);
  });

  test('방향 이름은 종점 이름에서 만든다', () {
    String label(String name) => RouteDirection('0', [
      RouteStation(stationId: 'x', stationName: name, sequenceNo: 1),
    ]).label;
    expect(label('화원고등학교(종점)2'), '화원고등학교 방향');
    expect(label('성보교통앞'), '성보교통앞 방향');
  });

  test('방향마다 가장 가까운 정류장을 고르고 좌표 없는 정류장은 건너뛴다', () {
    final directions = splitRouteDirections(_interleaved);
    expect(directions[0].nearestTo(35.8102, 128.6)!.station.stationId, 'A');
    final back = directions[1].nearestTo(35.8102, 128.6)!;
    expect(back.station.stationId, 'a');
    expect(back.meters, closeTo(11, 2));
    expect(
      RouteDirection('0', [_station('x', '0', 1, 0)]).nearestTo(35.8, 128.6),
      isNull,
    );
    expect(formatMeters(124), '120m');
    expect(formatMeters(1240), '1.2km');
  });

  test('초정밀 차량은 자기 방향 구간에만 놓는다', () {
    final route = [..._out, ..._back];
    int? at(PrecisionBus bus) {
      final placed = placePrecisionBuses(route, [bus]);
      return placed.isEmpty ? null : placed.single.afterIndex;
    }

    expect(at(_bus('0', 'A', 'B')), 1);
    expect(at(_bus('1', 'b', 'a')), 3);
    // 양방향에 다 있는 기점도 차량 방향으로 구분한다.
    expect(at(_bus('0', 'T', '')), 0);
    expect(at(_bus('1', '', 'T')), 4);
    // 한 방향의 종점과 반대 방향의 첫 정류장은 이어진 구간이 아니다.
    expect(at(_bus('0', 'B', '')), isNull);
    expect(at(_bus('1', '', 'b')), isNull);
  });

  test('출발·도착 구간은 방향을 넘어가지 않는다', () {
    final route = [..._out, ..._back];
    TripLeg? leg(String from, String to) => TripPlanner.findLeg(
      route,
      originIds: {from},
      destinationIds: {to},
    );
    expect(leg('A', 'B')!.stopCount, 1);
    expect(leg('A', 'a'), isNull);
    expect(leg('b', 'T')!.stopCount, 2);
  });

  test('하차 알람의 이전 정류장은 같은 방향만 쓴다', () {
    final before = AlightingAlarmPlan.stationsBefore(_interleaved, _back[2]);
    expect(before.map((s) => s.stationId), ['b', 'a']);
  });

  test('노선 즐겨찾기: 중복 없이 저장하고 되돌리면 제자리에 넣는다', () async {
    SharedPreferences.setMockInitialValues({
      'favorite_routes': ['깨진 값'],
    });
    BusRoute route(String no) => BusRoute(
      id: 'id$no',
      routeNo: no,
      routeTp: '3',
      startPoint: '가',
      endPoint: '나',
    );
    Future<List<String>> saved() async =>
        [for (final r in await FavoriteRouteStore.load()) r.routeNo];

    expect(await saved(), isEmpty);
    await FavoriteRouteStore.add(route('304'));
    await FavoriteRouteStore.add(route('623'));
    await FavoriteRouteStore.add(route('623'));
    expect(await saved(), ['304', '623']);
    await FavoriteRouteStore.remove('id304');
    expect(await FavoriteRouteStore.contains('id304'), isFalse);
    await FavoriteRouteStore.add(route('304'), index: 0);
    expect(await saved(), ['304', '623']);
    expect((await FavoriteRouteStore.load()).first.endPoint, '나');
  });
}
