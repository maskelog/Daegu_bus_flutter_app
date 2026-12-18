import 'package:daegu_bus_app/models/bus_stop.dart';
import 'package:daegu_bus_app/models/route_station.dart';
import 'package:daegu_bus_app/utils/map_station_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final a = RouteStation(
    stationId: '7361000280',
    stationName: '금구1리',
    sequenceNo: 1,
  );
  final b = RouteStation(
    stationId: '7361000286',
    stationName: '금구1리',
    sequenceNo: 2,
  );
  final nearby = BusStop(id: '7361000280', name: '금구1리');

  test('동명의 반대 방향 정류장이 먼저 있어도 누른 정류장 ID로 조회한다', () {
    final stop = resolveMapStationId(
      b.stationId,
      route: [a, b],
      nearby: [nearby],
    );
    expect(stop?.getEffectiveStationId(), b.stationId);
  });

  test('주변 마커에서 홈에 보낼 정류장과 도착 조회 ID가 같다', () {
    expect(
      resolveMapStationId(a.stationId, route: [b], nearby: [nearby]),
      same(nearby),
    );
  });

  test('더 이상 보이지 않는 마커를 누르면 동명 정류장으로 대체하지 않는다', () {
    expect(
      resolveMapStationId(b.stationId, route: [a], nearby: [nearby]),
      isNull,
    );
    expect(resolveMapStationId('', route: [a], nearby: [nearby]), isNull);
  });
}
