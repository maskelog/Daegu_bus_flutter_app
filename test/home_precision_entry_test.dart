import 'dart:convert';

import 'package:daegu_bus_app/main_precision_fixture.dart' as fixture;
import 'package:daegu_bus_app/models/bus_arrival.dart';
import 'package:daegu_bus_app/models/bus_info.dart';
import 'package:daegu_bus_app/models/bus_stop.dart';
import 'package:daegu_bus_app/screens/home_widgets.dart';
import 'package:daegu_bus_app/screens/map_screen.dart';
import 'package:daegu_bus_app/services/precision_bus_positions.dart';
import 'package:daegu_bus_app/widgets/daegu_sample_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'helpers/test_app.dart';

void main() {
  const id = '3000623002';
  const enabled =
      bool.fromEnvironment('PRECISION_BUS_DEBUG_FIXTURE') &&
      bool.fromEnvironment('PRECISION_BUS_DAEGU_MANUAL');
  final endpoint = Uri.parse('https://transit.example/api/precision/positions');

  BusArrival arrival({
    String route = id,
    String number = '623',
    String dir = '0',
  }) => BusArrival(
    routeId: route,
    routeNo: number,
    direction: dir,
    busInfoList: [
      BusInfo(
        busNumber: '',
        currentStation: '예시',
        remainingStops: '2',
        estimatedTime: '5분',
      ),
    ],
  );

  Future<Widget> panel(
    List<BusArrival> arrivals,
    PrecisionBusPositions positions,
  ) => buildTestMaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: SizedBox(
          width: 320,
          child: HomeMainStationCard(
            selectedStop: BusStop(id: '00247', name: '경대교건너'),
            precisionPositions: positions,
            isLoading: false,
            errorMessage: null,
            busArrivals: arrivals,
            onClearSelectedStop: () {},
            isFavoriteStop: false,
            onToggleFavoriteStop: () {},
            getBusColor: (_, _, _) => Colors.blue,
            isFavoriteBus: (_) => false,
            onToggleFavorite: (_, _) async {},
            onAlarmTap: (_, _, _, _) async {},
          ),
        ),
      ),
    ),
  );

  testWidgets('disabled, wrong id and wrong number hide the action', (
    tester,
  ) async {
    await tester.pumpWidget(
      await panel([
        arrival(),
      ], PrecisionBusPositions(endpoint: endpoint, allowManual: false)),
    );
    expect(find.byType(DaeguSampleButton), findsNothing);
    await tester.pumpWidget(
      await panel([
        arrival(route: '623'),
        arrival(number: '304'),
      ], PrecisionBusPositions(endpoint: endpoint, allowManual: true)),
    );
    expect(find.byType(DaeguSampleButton), findsNothing);
  });

  testWidgets(
    'direction rows share one action; a tap forwards the already parsed result to the map',
    (tester) async {
      dotenv.loadFromString(isOptional: true);
      final requests = <Uri>[];
      final positions = PrecisionBusPositions(
        endpoint: endpoint,
        allowManual: true,
        post: (uri) async {
          requests.add(uri);
          return http.Response(
            jsonEncode({
              'routeId': id,
              'partial': true,
              'retryAfter': 300,
              'buses': [
                {
                  'latitude': 35.88,
                  'longitude': 128.6,
                  'busNumber': '623',
                  'source': 'DAEGU_ACCUBUS',
                  'coordinateSource': 'WEB_LAST_VERTEX',
                  'observedAt': DateTime.now().toUtc().toIso8601String(),
                },
              ],
            }),
            200,
          );
        },
      );
      await tester.pumpWidget(
        await panel([arrival(), arrival(dir: '1')], positions),
      );
      expect(find.text('초정밀'), findsOneWidget);
      expect(requests, isEmpty);
      await tester.tap(find.text('초정밀'));
      await tester.pumpAndSettle();
      final map = tester.widget<MapScreen>(find.byType(MapScreen));
      expect(map.routeId, id);
      expect(map.initialDaeguSample!.buses.single.latitude, 35.88);
      expect(find.byType(DaeguSampleButton), findsNothing);
      await tester.pump(const Duration(seconds: 91));
      expect(requests, [
        Uri.parse(
          'https://transit.example/api/precision/daegu-sample?routeId=3000623002',
        ),
      ]);
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      expect(find.textContaining('이후 다시 조회'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'fixture uses real stop choice, selected arrival card and one-tap map',
    (tester) async {
      if (!enabled) {
        expect(fixture.main, throwsStateError);
        return;
      }
      fixture.main();
      await tester.pumpAndSettle();
      expect(find.text('홈 · 623번 기록 재생'), findsOneWidget);
      expect(find.text('초정밀'), findsNothing);
      await tester.tap(find.text('경대교건너'));
      await tester.pumpAndSettle();
      expect(find.byType(HomeRouteItem), findsOneWidget);
      expect(find.text('초정밀'), findsOneWidget);
      await tester.tap(find.text('초정밀'));
      await tester.pumpAndSettle();
      final map = tester.widget<MapScreen>(find.byType(MapScreen));
      expect(map.routeId, id);
      final snapshot = map.initialDaeguSample!;
      final bus = snapshot.buses.single;
      expect(bus.latitude, 35.901882915601036);
      expect(bus.longitude, 128.59657596970234);
      expect(bus.observedAt, DateTime.utc(2026, 12, 13, 3, 51, 42));
      expect(snapshot.visibleAt(map.sampleClock!()).buses, hasLength(1));
      expect(
        snapshot.visibleAt(DateTime.utc(2026, 12, 13, 3, 53, 12)).buses,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
