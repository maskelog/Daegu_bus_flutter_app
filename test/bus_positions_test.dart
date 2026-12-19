import 'dart:math' as math;

import 'package:daegu_bus_app/utils/bus_positions.dart';
import 'package:flutter_test/flutter_test.dart';

double _meters(double lat1, double lng1, double lat2, double lng2) {
  final dy = (lat1 - lat2) * 111320;
  final dx = (lng1 - lng2) * 111320 * math.cos(lat1 * math.pi / 180);
  return math.sqrt(dx * dx + dy * dy);
}

void main() {
  group('daeguTmToWgs84', () {
    // 대구 버스 서버 bs/route 응답에서 같은 정류장의 TM(ngisXPos/YPos)과 위경도 쌍
    const samples = [
      // 가창초등학교앞 (남쪽 끝)
      (168198.6446, 352533.539, 35.76956665, 128.64831406666667),
      // 새동네아파트앞 (도심)
      (163951.89900867, 365079.87387946, 35.8824925, 128.60078511666666),
    ];

    for (final s in samples) {
      test('서버 위경도와 0.5m 이내로 일치 (${s.$3}, ${s.$4})', () {
        final p = daeguTmToWgs84(s.$1, s.$2);
        expect(_meters(p.latitude, p.longitude, s.$3, s.$4), lessThan(0.5));
      });
    }
  });

  group('parseBusPositions', () {
    test('realtime/pos 응답 body의 TM 좌표를 버스 위치로 바꾼다', () {
      final response = {
        'header': {'success': true, 'resultCode': '0000'},
        'body': [
          {
            'routeId': '3000304001',
            'moveDir': '1',
            'bsId': '7021024000',
            'ngisXPos': 163951.89900867,
            'ngisYPos': 365079.87387946,
            'vhcNo2': '2246',
            'routeNo': '304',
            'style': 'vhc',
          },
        ],
      };

      final buses = parseBusPositions(response);

      expect(buses, hasLength(1));
      expect(buses.single.routeNo, '304');
      expect(buses.single.vehicleNo, '2246');
      expect(
        _meters(buses.single.latitude, buses.single.longitude, 35.8824925,
            128.60078511666666),
        lessThan(0.5),
      );
    });

    test('좌표가 없거나 대구 밖인 항목과 형식이 다른 응답은 버린다', () {
      expect(parseBusPositions({'body': 'x'}), isEmpty);
      expect(parseBusPositions({'error': 'timeout'}), isEmpty);
      expect(
        parseBusPositions({
          'body': [
            {'routeNo': '304', 'ngisXPos': null, 'ngisYPos': 365079.8},
            {'routeNo': '304', 'ngisXPos': 0, 'ngisYPos': 0},
            {'routeNo': '304', 'ngisXPos': '163951.9', 'ngisYPos': '365079.9'},
          ],
        }),
        hasLength(1),
      );
    });
  });
}
