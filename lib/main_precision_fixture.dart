/// Explicit local UI fixture. Not imported by the production entry point.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import 'models/bus_arrival.dart';
import 'models/bus_info.dart';
import 'models/bus_stop.dart';
import 'screens/home_widgets.dart';
import 'services/alarm_service.dart';
import 'services/notification_service.dart';
import 'services/precision_bus_positions.dart';
import 'services/settings_service.dart';

void main() {
  if (!kDebugMode ||
      !const bool.fromEnvironment('PRECISION_BUS_DEBUG_FIXTURE') ||
      !const bool.fromEnvironment('PRECISION_BUS_DAEGU_MANUAL')) {
    throw StateError(
      'This entry point requires an explicit debug fixture build.',
    );
  }
  WidgetsFlutterBinding.ensureInitialized();
  // The map reads its ordinary Kakao JS client define. No server credentials.
  dotenv.loadFromString(isOptional: true);
  runApp(
    ChangeNotifierProvider(
      create: (_) => AlarmService(
        notificationService: NotificationService(),
        settingsService: SettingsService(),
      ),
      child: const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PrecisionFixtureHome(),
      ),
    ),
  );
}

class PrecisionFixtureHome extends StatefulWidget {
  const PrecisionFixtureHome({super.key});

  @override
  State<PrecisionFixtureHome> createState() => _PrecisionFixtureHomeState();
}

class _PrecisionFixtureHomeState extends State<PrecisionFixtureHome> {
  final stop = BusStop(id: '00247', stationId: '7021023800', name: '경대교건너');
  final arrival = BusArrival(
    routeId: '3000623002',
    routeNo: '623',
    direction: '0',
    busInfoList: [
      BusInfo(
        busNumber: '',
        currentStation: '예시',
        remainingStops: '2',
        estimatedTime: '5분',
      ),
    ],
  );
  bool selected = false;
  // One public 623 display point captured at 12:51:44.382 KST. The same
  // observation is exercised end-to-end in scripts/daegu_positions.test.mjs.
  // Replay against capture time, without relabeling the record as current.
  final _capturedAt = DateTime.utc(2026, 12, 13, 3, 51, 44, 382);
  final _elapsed = Stopwatch();
  late final positions = PrecisionBusPositions(
    now: () => _capturedAt.add(_elapsed.elapsed),
    endpoint: Uri.parse('https://fixture.invalid/api/precision/positions'),
    get: (_) => throw StateError('No live requests in the fixture'),
    post: (_) async {
      _elapsed
        ..reset()
        ..start();
      return http.Response(
        jsonEncode({
          'routeId': '3000623002',
          'partial': true,
          'retryAfter': 10,
          'buses': [
            {
              'latitude': 35.901882915601036,
              'longitude': 128.59657596970234,
              'busNumber': '623',
              'source': 'DAEGU_ACCUBUS',
              'coordinateSource': 'WEB_LAST_VERTEX',
              'observedAt': '2026-12-13T03:51:42.000Z',
            },
          ],
        }),
        200,
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('홈 · 623번 기록 재생')),
      body: ListView(
        children: [
          const HomeSectionHeader(
            title: '근처 정류장',
            icon: Icons.location_on_rounded,
            iconColor: Colors.indigo,
          ),
          const SizedBox(height: 12),
          HomeNearbyStopsRow(
            nearbyStops: [stop],
            maxItems: 1,
            selectedStop: selected ? stop : null,
            stationArrivals: {
              stop.id: [arrival],
            },
            onStopSelected: (_) => setState(() => selected = true),
          ),
          const SizedBox(height: 16),
          HomeMainStationCard(
            selectedStop: selected ? stop : null,
            precisionPositions: positions,
            isLoading: false,
            errorMessage: null,
            busArrivals: [arrival],
            onClearSelectedStop: () => setState(() => selected = false),
            isFavoriteStop: false,
            onToggleFavoriteStop: () {},
            getBusColor: (_, _, _) => Colors.indigo,
            isFavoriteBus: (_) => false,
            onToggleFavorite: (_, _) async {},
            onAlarmTap: (_, _, _, _) async {},
          ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              '도착 시간은 예시입니다. 위치는 대구시 지도 기록 1건을 재생합니다.\n2026.12.13 12:51:42 KST · 실시간 아님',
            ),
          ),
        ],
      ),
    );
  }
}
