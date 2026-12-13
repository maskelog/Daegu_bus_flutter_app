import 'dart:convert';

import 'package:daegu_bus_app/models/route_station.dart';
import 'package:daegu_bus_app/services/accubus_service.dart';
import 'package:daegu_bus_app/utils/precision_bus_placement.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _fixJson({
  int posNo = 100,
  String gpsTm = '172558',
  List<List<double>> points = const [
    [35.8372, 128.5408],
    [35.8373, 128.5409],
  ],
  String dstBsNm = '보광병원앞',
}) =>
    {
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
      final justAfterMidnight = DateTime.utc(2026, 12, 13, 15, 0, 5); // 00:00:05 KST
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

    test('도로 점이 없으면 원시 GPS, 대구 밖 좌표면 null', () {
      final raw = AccubusFix.fromJson(_fixJson(points: const []))!;
      expect(raw.latitude, 35.837277);
      expect(raw.cursor, isNull);
      final outside = _fixJson(points: const [])..['yPos'] = 0.0;
      expect(AccubusFix.fromJson(outside), isNull);
    });
  });

  group('placePrecisionBuses', () {
    final stations = [
      RouteStation(stationId: 'A', stationName: '가', sequenceNo: 1, latitude: 35.8372, longitude: 128.5408),
      RouteStation(stationId: 'B', stationName: '나', sequenceNo: 2, latitude: 35.8380, longitude: 128.5409),
      RouteStation(stationId: 'C', stationName: '다', sequenceNo: 3, latitude: 35.8390, longitude: 128.5410),
      // 순환 노선에서 같은 정류장이 다시 나오는 경우
      RouteStation(stationId: 'A', stationName: '가', sequenceNo: 4, latitude: 35.8372, longitude: 128.5408),
      RouteStation(stationId: 'D', stationName: '라', sequenceNo: 5, latitude: 35.8360, longitude: 128.5400),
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
      expect(placePrecisionBuses(stations, [bus('A', 'B')]).single.afterIndex, 0);
      expect(placePrecisionBuses(stations, [bus('A', 'D')]).single.afterIndex, 3);
    });

    test('다음 정류장까지 직선거리를 잰다', () {
      final placement = placePrecisionBuses(stations, [bus('A', 'B')]).single;
      expect(placement.metersToNext, closeTo(74, 5));
    });

    test('직전 정류장을 모르면 다음 정류장 앞, 둘 다 모르면 뺀다', () {
      expect(placePrecisionBuses(stations, [bus('X', 'C')]).single.afterIndex, 1);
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
          {'crfId': 1644318834, 'routeId': '3000156000', 'moveDir': '0', 'vhcNo2': '5072', 'bsId': 'A'},
        ];
      } else {
        body = _fixJson(posNo: posNo);
      }
      return http.Response.bytes(
        utf8.encode(jsonEncode({
          'header': {'success': true},
          'body': body,
        })),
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
}
