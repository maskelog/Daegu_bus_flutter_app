import 'dart:convert';

import 'package:daegu_bus_app/services/precision_bus_positions.dart';
import 'package:daegu_bus_app/widgets/daegu_sample_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  const id = '3000623002';
  final time = DateTime.utc(2026, 12, 13, 2, 27, 40);
  final uri = Uri.parse('https://transit.example/api/precision/positions');
  final row = {
    'source': 'DAEGU_ACCUBUS',
    'coordinateSource': 'WEB_LAST_VERTEX',
    'busNumber': '623',
    'latitude': 35.821487,
    'longitude': 128.527777,
    'observedAt': '2026-12-13T02:27:38.000Z',
  };
  http.Response payload(List<Object> rows, {String route = id}) =>
      http.Response(
        jsonEncode({
          'routeId': route,
          'partial': true,
          'retryAfter': 300,
          'buses': rows,
        }),
        200,
      );
  Future<Map<String, dynamic>?> fallback(String _) async => {
    'buses': [
      {'latitude': 35.8, 'longitude': 128.5, 'busNumber': '623'},
    ],
  };
  test('default off, wrong route disabled, regular GET cannot trigger manual lookup', () async {
    var calls = 0;
    final source = PrecisionBusPositions(
      endpoint: uri,
      now: () => time,
      get: (_) async => payload([]),
      post: (_) async {
        calls++;
        return payload([row]);
      },
    );
    expect(source.canSample(id), isFalse);
    expect((await source.sample(id)).snapshot.buses, isEmpty);
    final legacy = await source.load(id, fallback);
    expect(legacy.source, BusPositionSource.legacy);
    expect(legacy.interval.inSeconds, 90);
    expect(
      PrecisionBusPositions(endpoint: uri, allowManual: true).canSample('123'),
      isFalse,
    );
    expect(calls, 0);
  });
  test('city-only manual sample rejects future/stale/wrong coordinates/route/partial overflow', () async {
    for (final data in [
      payload([
        {...row, 'observedAt': '2026-12-13T02:27:41Z'},
      ]),
      payload([
        {...row, 'observedAt': '2026-12-13T02:26:10Z'},
      ]),
      payload([
        {...row, 'longitude': 127},
      ]),
      payload([Map.of(row)..remove('coordinateSource')]),
      payload([{...row, 'coordinateSource': 'GPS'}]),
      payload([row], route: 'x'),
      payload([
        {...row, 'busNumber': '304'},
      ]),
      payload([row, row, row]),
      payload([
        {...row, 'source': 'KLID_GNSS', 'vehicleId': 'one'},
      ]),
    ]) {
      final source = PrecisionBusPositions(
        endpoint: uri,
        allowManual: true,
        now: () => time,
        post: (_) async => data,
      );
      expect((await source.sample(id)).snapshot.buses, isEmpty);
    }
  });
  test('city, national, stop and legacy labels/dates do not mix', () async {
    Future<BusPositionSnapshot> read(List<Object> rows) =>
        PrecisionBusPositions(
          endpoint: uri,
          now: () => time,
          get: (_) async => payload(rows),
        ).load(id, fallback);
    final stop = {
      ...row,
      'source': 'DAEGU_BIS_STOP',
      'fetchedAt': time.toIso8601String(),
    }..remove('observedAt');
    final national = {...row, 'source': 'KLID_GNSS', 'vehicleId': '1'};
    final city = await read([national, stop, row]);
    expect(city.source.label, '대구 초정밀');
    expect(city.buses, hasLength(1));
    expect(
      city.visibleAt(time.add(const Duration(seconds: 88))).buses,
      isEmpty,
    );
    expect((await read([national, stop])).source.label, '전국 GNSS');
    final reference = await read([stop]);
    expect(reference.source.label, '대구 BIS · 정류장 기준');
    expect(reference.interval.inSeconds, 90);
    expect(
      (await read([
        {...stop, 'fetchedAt': '2026-12-13T02:20:00Z'},
      ])).source,
      BusPositionSource.legacy,
    );
  });
  testWidgets(
    'only a tap submits one lookup; cooldown and expiry never request again',
    (tester) async {
      final requests = <Uri>[];
      final samples = <BusPositionSnapshot>[];
      final service = PrecisionBusPositions(
        endpoint: uri,
        allowManual: true,
        now: () => time,
        post: (url) async {
          requests.add(url);
          return payload([row]);
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 220,
              child: DaeguSampleButton(
                positions: service,
                routeId: id,
                onSample: samples.add,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(minutes: 10));
      expect(requests, isEmpty);
      final label = find.text('대구 초정밀 · 일부 조회');
      await tester.tap(label);
      await tester.tap(label);
      await tester.pumpAndSettle();
      expect(requests, [
        Uri.parse(
          'https://transit.example/api/precision/daegu-sample?routeId=3000623002',
        ),
      ]);
      expect(samples.single.buses.single.latitude, 35.821487);
      expect(find.textContaining('이후 다시 조회'), findsOneWidget);
      await tester.pump(const Duration(minutes: 5));
      expect(label, findsOneWidget);
      expect(requests, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );
}
