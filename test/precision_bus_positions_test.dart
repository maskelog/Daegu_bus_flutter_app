import 'dart:convert';

import 'package:daegu_bus_app/services/precision_bus_positions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  final now = DateTime.utc(2026, 12, 12, 8, 10, 30);
  const routeId = '3000623002';
  final fixture = <String, dynamic>{
    'source': 'KLID_GNSS',
    'vehicleId': 'one',
    'latitude': 35.87,
    'longitude': 128.6,
    'busNumber': '623',
    'observedAt': '2026-12-12T08:10:00Z',
  };
  Future<Map<String, dynamic>> legacy(String id) async => {
    'buses': [
      {'latitude': 35.81, 'longitude': 128.56, 'busNumber': 'legacy'},
    ],
  };
  PrecisionBusPositions loader(
    List<dynamic> rows, {
    int status = 200,
    String? resultRoute,
  }) => PrecisionBusPositions(
    endpoint: Uri.parse('https://transit.example/api/precision/positions'),
    now: () => now,
    get: (uri) async {
      expect(uri.queryParameters, {'routeId': routeId});
      return http.Response(
        jsonEncode({'routeId': resultRoute ?? routeId, 'buses': rows}),
        status,
      );
    },
  );

  test(
    'fresh GNSS uses precision and request contains only route ID',
    () async {
      final result = await loader([fixture])
          .load(routeId, (_) async => fail('unneeded fallback'));
      expect(result.isGnss, isTrue);
      expect(result.buses.single.label, '623');
    },
  );

  test('wrong route, 503, invalid and stale positions use Daegu BIS', () async {
    final timeRows = [
      {...fixture, 'observedAt': '2026-12-12T08:07:00Z'},
      {...fixture, 'observedAt': '2026-12-12T08:14:00Z'},
      {...fixture, 'latitude': 'NaN'},
      {...fixture, 'source': 'GPS'},
    ];
    for (final source in [
      loader(timeRows),
      loader([fixture], resultRoute: 'wrong'),
      loader([fixture], status: 503),
      loader([]),
    ]) {
      final result = await source.load(routeId, legacy);
      expect(result.isGnss, isFalse);
      expect(result.buses.single.label, 'legacy');
    }
  });

  test(
    'non-HTTPS or query-bearing URL is not called, fallback still works',
    () async {
      for (final uri in [
        'http://example.net',
        'https://example.net?key=unexpected',
      ]) {
        final result = await PrecisionBusPositions(
          endpoint: Uri.parse(uri),
          get: (_) async => fail('invalid endpoint'),
        ).load(routeId, legacy);
        expect(result.isGnss, isFalse);
        expect(result.buses.single.latitude, 35.81);
      }
    },
  );
}
