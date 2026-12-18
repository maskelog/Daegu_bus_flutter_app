import 'dart:async';
import 'dart:convert';

import 'package:daegu_bus_app/models/route_station.dart';
import 'package:daegu_bus_app/services/accubus_service.dart';
import 'package:daegu_bus_app/utils/precision_bus_placement.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _AbortProbe extends http.BaseClient {
  final started = Completer<void>();
  final aborted = Completer<void>();
  int calls = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    final abort = (request as http.AbortableRequest).abortTrigger!;
    started.complete();
    await abort;
    aborted.complete();
    throw http.RequestAbortedException(request.url);
  }
}

Map<String, dynamic> _fixJson({
  int posNo = 100,
  String gpsTm = '172558',
  List<List<double>> points = const [
    [35.8372, 128.5408],
    [35.8373, 128.5409],
  ],
  String dstBsNm = '보광병원앞',
}) => {
  'posNo': posNo,
  'crfId': 1644318834,
  'routeId': '3000156000',
  'xPos': 128.54089,
  'yPos': 35.837277,
  'heading': 48,
  'speed': 0,
  'prevNodeId': 'A',
  'dstNodeId': 'B',
  'gpsTm': gpsTm,
  'vertexList': [
    for (var i = 0; i < points.length; i++)
      {
        'linkId': '160025320000,160025330000',
        'linkSeq': 27,
        'vertexSeq': 250 + i,
        'xPos': points[i][1],
        'yPos': points[i][0],
        'speed': 31,
        'dstBsId': 'B',
        'dstBsNm': dstBsNm,
      },
  ],
};

void main() {
  group('gpsAgeSeconds', () {
    // 2026-12-13 17:26:10 KST = 08:26:10 UTC
    final now = DateTime.utc(2026, 12, 13, 8, 26, 10);

    test('같은 날 몇 초 전인지 계산한다', () {
      expect(gpsAgeSeconds('172558', now), 12);
    });

    test('자정을 넘긴 관측도 계산한다', () {
      final justAfterMidnight = DateTime.utc(
        2026,
        12,
        13,
        15,
        0,
        5,
      ); // 00:00:05 KST
      expect(gpsAgeSeconds('235955', justAfterMidnight), 10);
    });

    test('형식이 맞지 않으면 null', () {
      expect(gpsAgeSeconds('', now), isNull);
      expect(gpsAgeSeconds('25xx00', now), isNull);
      expect(gpsAgeSeconds('246000', now), isNull);
    });
  });

  group('AccubusFix.fromJson', () {
    test('마지막 도로 점을 차량 위치로, 첫 링크 ID로 커서를 만든다', () {
      final fix = AccubusFix.fromJson(_fixJson())!;
      expect(fix.latitude, 35.8373);
      expect(fix.longitude, 128.5409);
      expect(fix.speedKmh, 31);
      expect(fix.nextStopId, 'B');
      expect(fix.nextStopName, '보광병원앞');
      expect(fix.path, hasLength(2));
      expect(fix.cursor!.linkId, '160025320000');
      expect(fix.cursor!.vertexSeq, 251);
      expect(fix.cursor!.posNo, 100);
    });

    test('깨진 정류장 이름은 버린다', () {
      final fix = AccubusFix.fromJson(_fixJson(dstBsNm: '더��건너'))!;
      expect(fix.nextStopName, '');
    });

    test('마지막 보정점이 없거나 잘못됐으면 원시 GPS나 앞점으로 대체하지 않는다', () {
      expect(AccubusFix.fromJson(_fixJson(points: const [])), isNull);
      final invalidLast = _fixJson();
      (invalidLast['vertexList'] as List).last['xPos'] = 0.0;
      expect(AccubusFix.fromJson(invalidLast), isNull);
      invalidLast['vertexList'] = [...invalidLast['vertexList'] as List, null];
      expect(AccubusFix.fromJson(invalidLast), isNull);
    });
  });

  group('placePrecisionBuses', () {
    final stations = [
      RouteStation(
        stationId: 'A',
        stationName: '가',
        sequenceNo: 1,
        latitude: 35.8372,
        longitude: 128.5408,
      ),
      RouteStation(
        stationId: 'B',
        stationName: '나',
        sequenceNo: 2,
        latitude: 35.8380,
        longitude: 128.5409,
      ),
      RouteStation(
        stationId: 'C',
        stationName: '다',
        sequenceNo: 3,
        latitude: 35.8390,
        longitude: 128.5410,
      ),
      // 순환 노선에서 같은 정류장이 다시 나오는 경우
      RouteStation(
        stationId: 'A',
        stationName: '가',
        sequenceNo: 4,
        latitude: 35.8372,
        longitude: 128.5408,
      ),
      RouteStation(
        stationId: 'D',
        stationName: '라',
        sequenceNo: 5,
        latitude: 35.8360,
        longitude: 128.5400,
      ),
    ];

    PrecisionBus bus(String prev, String next) {
      final json = _fixJson()
        ..['prevNodeId'] = prev
        ..['dstNodeId'] = next;
      for (final v in json['vertexList'] as List) {
        (v as Map)['dstBsId'] = next;
      }
      return PrecisionBus(
        crfId: '1',
        vehicleNo: '5072',
        moveDir: '0',
        fix: AccubusFix.fromJson(json)!,
        recentPath: const [],
      );
    }

    test('직전·다음 정류장이 모두 맞는 자리에 둔다', () {
      expect(
        placePrecisionBuses(stations, [bus('A', 'B')]).single.afterIndex,
        0,
      );
      expect(
        placePrecisionBuses(stations, [bus('A', 'D')]).single.afterIndex,
        3,
      );
    });

    test('다음 정류장까지 직선거리를 잰다', () {
      final placement = placePrecisionBuses(stations, [bus('A', 'B')]).single;
      expect(placement.metersToNext, closeTo(74, 5));
    });

    test('직전 정류장을 모르면 다음 정류장 앞, 둘 다 모르면 뺀다', () {
      expect(
        placePrecisionBuses(stations, [bus('X', 'C')]).single.afterIndex,
        1,
      );
      expect(placePrecisionBuses(stations, [bus('X', 'Y')]), isEmpty);
    });
  });

  test('PrecisionBusTracker: 커서를 이어 보내고 오래된 차량은 뺀다', () async {
    final requests = <String>[];
    var posNo = 100;
    final client = MockClient((request) async {
      requests.add(request.url.toString());
      final path = request.url.path;
      Object body;
      if (path.endsWith('/realtime/pos/3000156000')) {
        body = [
          {
            'crfId': 1644318834,
            'routeId': '3000156000',
            'moveDir': '0',
            'vhcNo2': '5072',
            'bsId': 'A',
          },
        ];
      } else {
        body = _fixJson(posNo: posNo);
      }
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'header': {'success': true},
            'body': body,
          }),
        ),
        200,
      );
    });
    var now = DateTime.utc(2026, 12, 13, 8, 26, 10); // GPS 12초 전
    final tracker = PrecisionBusTracker(
      '3000156000',
      api: AccubusApi(client: client),
      now: () => now,
    );

    await tracker.refreshNow();
    expect(tracker.buses.single.vehicleNo, '5072');
    expect(requests.last, contains('posNo=0'));

    posNo = 101;
    await tracker.refreshNow();
    expect(requests.last, contains('posNo=100'));
    expect(requests.last, contains('linkId=160025320000'));
    expect(requests.last, contains('vertexSeq=251'));
    expect(tracker.buses.single.recentPath, hasLength(2));

    now = now.add(const Duration(minutes: 3)); // GPS가 3분 넘게 멈춤
    expect(tracker.buses, isEmpty);
    tracker.dispose();
  });

  group('선택 노선 갱신', () {
    const id = 1644318834;
    const roster = [
      {'crfId': id, 'routeId': '3000156000', 'vhcNo2': '5072'},
    ];
    final now = DateTime.utc(2026, 12, 13, 8, 26, 10);
    http.Response ok(Object body) => http.Response.bytes(
      utf8.encode(
        jsonEncode({
          'header': {'success': true},
          'body': body,
        }),
      ),
      200,
    );

    test('차량 소속 노선이나 방향이 바뀌면 그 차량의 이전 위치까지 즉시 내린다', () async {
      final trackerApi = {'detail': _fixJson()};
      Object list = [
        {'crfId': id, 'routeId': '3000156000', 'moveDir': '0'},
      ];
      final tracker = PrecisionBusTracker(
        '3000156000',
        now: () => now,
        api: AccubusApi(
          client: MockClient(
            (r) async => ok(
              r.url.path.contains('/vhcPos/') ? trackerApi['detail']! : list,
            ),
          ),
        ),
      );
      addTearDown(tracker.dispose);
      await tracker.refreshNow();
      expect(tracker.buses, hasLength(1)); // 상세에 선택 필드가 없어도 crfId로 일치
      // 종점 회차 등으로 방향·노선만 바뀐 차량은 정상 응답이다: 화면에서만 뺀다.
      // 다른 차량 데이터가 온 것은 응답 이상이므로 실패로 센다.
      for (final (changed, failure) in [
        ({'moveDir': '1'}, false),
        ({'routeId': 'other'}, false),
        ({'crfId': 'different'}, true),
      ]) {
        trackerApi['detail'] = {..._fixJson(), ...changed};
        await tracker.refreshNow();
        expect(tracker.failed, failure, reason: '$changed');
        expect(tracker.buses, isEmpty);
        trackerApi['detail'] = _fixJson();
        await tracker.refreshNow();
        expect(tracker.buses, hasLength(1));
      }
      list = [
        {'crfId': '  ', 'routeId': '3000156000'},
        {'crfId': id, 'routeId': 'other'},
        {'crfId': true},
        {'crfId': 1.5},
        {'crfId': '0'},
      ];
      await tracker.refreshNow();
      expect(tracker.failed, isTrue); // 잘못된 목록은 정상 운행 0대가 아니다.
    });

    for (final dispose in [false, true]) {
      test(
        '${dispose ? "dispose" : "stop"} 시 실제 HTTP abort 트리거를 내리고, 늦은 응답은 알리지 않는다',
        () async {
          final probe = _AbortProbe();
          final tracker = PrecisionBusTracker(
            '3000156000',
            api: AccubusApi(client: probe),
          );
          var notifications = 0;
          tracker.addListener(() => notifications++);
          final pending = tracker.refreshNow();
          await probe.started.future;
          if (dispose) {
            tracker.dispose();
          } else {
            tracker.stop();
          }
          await pending;
          expect(probe.aborted.isCompleted, isTrue);
          expect(probe.calls, 1);
          expect(notifications, 0);
          if (!dispose) tracker.dispose();
        },
      );
    }

    testWidgets('재시도 대기 중에는 HTTP 없이 만료된 표시만 제거한다', (tester) async {
      var detailCalls = 0;
      var rosterCalls = 0;
      final clock = tester.binding.clock;
      final kst = clock.now().toUtc().add(const Duration(hours: 9));
      String digit(int n) => n.toString().padLeft(2, '0');
      final gps = '${digit(kst.hour)}${digit(kst.minute)}${digit(kst.second)}';
      final tracker = PrecisionBusTracker(
        '3000156000',
        now: clock.now,
        api: AccubusApi(
          client: MockClient((request) async {
            if (!request.url.path.contains('/vhcPos/')) {
              rosterCalls++;
              return ok(roster);
            }
            detailCalls++;
            if (detailCalls == 1) return ok(_fixJson(gpsTm: gps));
            return http.Response('', 429, headers: {'retry-after': '300'});
          }),
        ),
      );
      var visible = -1;
      tracker.addListener(() => visible = tracker.buses.length);
      tracker.start();
      await tester.pump();
      expect(visible, 1);
      await tester.pump(const Duration(seconds: 5));
      expect(detailCalls, 2);
      await tester.pump(const Duration(seconds: 86));
      expect(visible, 0);
      expect(rosterCalls, 1);
      expect(detailCalls, 2);
      tracker.dispose();
    });

    test('다른 추적 세션으로 옮겨도 같은 서버의 Retry-After는 지킨다', () async {
      var clock = now;
      var firstCalls = 0;
      var secondCalls = 0;
      final shared = AccubusRetryAfter();
      final first = PrecisionBusTracker(
        '3000156000',
        now: () => clock,
        api: AccubusApi(
          retryAfter: shared,
          client: MockClient((_) async {
            firstCalls++;
            return http.Response('', 503, headers: {'retry-after': '120'});
          }),
        ),
      );
      await first.refreshNow();
      expect(firstCalls, 1);
      expect(first.failed, true);
      first.dispose();

      final second = PrecisionBusTracker(
        'anotherRoute',
        now: () => clock,
        api: AccubusApi(
          retryAfter: shared,
          client: MockClient((_) async {
            secondCalls++;
            return ok([]);
          }),
        ),
      );
      addTearDown(second.dispose);
      await second.refreshNow();
      clock = clock.add(const Duration(seconds: 119));
      await second.refreshNow();
      expect(secondCalls, 0);
      clock = clock.add(const Duration(seconds: 1));
      await second.refreshNow();
      expect(secondCalls, 1);
      expect(second.failed, false);
    });

    test('정차 중 같은 posNo도 새 GPS 시각/속도를 반영하고 이전 궤적은 재생하지 않는다', () async {
      var clock = now;
      var detail = _fixJson();
      final tracker = PrecisionBusTracker(
        '3000156000',
        now: () => clock,
        api: AccubusApi(
          client: MockClient(
            (r) async => ok(r.url.path.contains('/vhcPos/') ? detail : roster),
          ),
        ),
      );
      addTearDown(tracker.dispose);
      await tracker.refreshNow();
      expect(tracker.buses.single.recentPath, isNotEmpty);
      clock = clock.add(const Duration(seconds: 95));
      detail = _fixJson(gpsTm: '172744');
      (detail['vertexList'] as List).last['speed'] = 0;
      await tracker.refreshNow();
      final bus = tracker.buses.single;
      expect(bus.fix.ageSeconds(clock), 1);
      expect(bus.fix.speedKmh, 0);
      expect(bus.recentPath, isEmpty);
      // 더 늦게 도착한 과거 관측은 기존의 신선한 관측을 되돌리지 않는다.
      detail = _fixJson(gpsTm: '172741', posNo: 97);
      await tracker.refreshNow();
      expect(tracker.buses.single.fix.gpsTime, '172744');
      // 앱이 다음날 같은 시각 재개되어도 캐시나 재전송 관측을 새 GPS로 취급하지 않는다.
      clock = clock.add(const Duration(days: 1));
      expect(tracker.buses, isEmpty);
      detail = _fixJson(gpsTm: '172744');
      await tracker.refreshNow();
      expect(tracker.buses, isEmpty);
    });

    test('상세 장애, 위치 미수신, 실제 운행 0대를 구분한다', () async {
      var detailsFail = false;
      var listFails = false;
      var clock = now;
      Object list = roster;
      Object detail = _fixJson();
      final tracker = PrecisionBusTracker(
        '3000156000',
        now: () => clock,
        api: AccubusApi(
          client: MockClient((r) async {
            if (!r.url.path.contains('/vhcPos/')) {
              if (listFails) {
                return http.Response(
                  '{"header":{"success":false},"body":[]}',
                  200,
                );
              }
              return ok(list);
            }
            return detailsFail ? http.Response('error', 500) : ok(detail);
          }),
        ),
      );
      addTearDown(tracker.dispose);
      await tracker.refreshNow();
      detailsFail = true;
      await tracker.refreshNow();
      expect(tracker.failed, isTrue);
      expect(tracker.listedVehicleCount, 1);
      expect(tracker.buses.single.recentPath, isEmpty);
      clock = clock.add(const Duration(minutes: 2));
      detailsFail = false;
      detail = _fixJson(points: const []);
      await tracker.refreshNow();
      expect(tracker.failed, isFalse);
      expect(tracker.listedVehicleCount, 1);
      expect(tracker.buses, isEmpty);
      list = [];
      await tracker.refreshNow();
      expect(tracker.listedVehicleCount, 0);
      expect(tracker.failed, isFalse);
      listFails = true;
      await tracker.refreshNow();
      expect(tracker.loaded, isTrue);
      expect(tracker.failed, isTrue);
      listFails = false;
      list = {'not': 'a list'};
      await tracker.refreshNow();
      expect(tracker.failed, isTrue);
    });

    test('화면을 벗어난 후 도착한 차량 상세 응답은 표시하거나 알리지 않는다', () async {
      final response = Completer<http.Response>();
      final started = Completer<void>();
      final tracker = PrecisionBusTracker(
        '3000156000',
        now: () => now,
        api: AccubusApi(
          client: MockClient((r) async {
            if (!r.url.path.contains('/vhcPos/')) return ok(roster);
            started.complete();
            return response.future;
          }),
        ),
      );
      addTearDown(tracker.dispose);
      var updates = 0;
      tracker.addListener(() {
        updates++;
      });
      final inProgress = tracker.refreshNow();
      await started.future;
      tracker.stop();
      response.complete(ok(_fixJson()));
      await inProgress;
      expect(tracker.buses, isEmpty);
      expect(updates, 0);
    });
  });
}
