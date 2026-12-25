import 'package:daegu_bus_app/models/alighting_alarm_status.dart';
import 'package:daegu_bus_app/widgets/alighting_progress_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _stops = ['반월당', '경대병원역', '대구은행본점', '범어네거리', '동대구역'];

AlightingAlarmStatus _status({
  int? remaining,
  double? distance,
  bool arrived = false,
  List<String> stops = _stops,
}) {
  return AlightingAlarmStatus(
    active: true,
    targetStationId: '7011006700',
    targetName: stops.last,
    routeNo: '156',
    stopNames: stops,
    remainingStops: remaining,
    distanceMeters: distance,
    arrived: arrived,
  );
}

Future<void> _pump(
  WidgetTester tester,
  AlightingAlarmStatus status, {
  VoidCallback? onStop,
  Brightness brightness = Brightness.light,
  double width = 400,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blue,
          brightness: brightness,
        ),
      ),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: AlightingProgressCard(
            status: status,
            onStop: onStop ?? () {},
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('AlightingAlarmStatus', () {
    test('fromMap reads progress fields from the channel', () {
      final status = AlightingAlarmStatus.fromMap({
        'active': true,
        'targetStationId': '7011006700',
        'targetName': '동대구역',
        'routeNo': '156',
        'stopNames': ['반월당', '동대구역'],
        'distanceMeters': 1234,
        'remainingStops': 1,
        'arrived': false,
      });
      expect(status.stopNames, ['반월당', '동대구역']);
      expect(status.distanceMeters, 1234.0);
      expect(status.remainingStops, 1);
      expect(status.currentStopIndex, 0);
    });

    test('formatDistance matches the native notification text', () {
      expect(AlightingAlarmStatus.formatDistance(357), '350m');
      expect(AlightingAlarmStatus.formatDistance(1234), '1.2km');
    });
  });

  group('AlightingProgressCard', () {
    testWidgets('shows target, last four stops and remaining stops',
        (tester) async {
      await _pump(tester, _status(remaining: 2, distance: 1234));

      expect(find.text('동대구역에서 내려요'), findsOneWidget);
      expect(find.text('156번'), findsOneWidget);
      expect(find.text('2정거장 전 · 1.2km'), findsOneWidget);
      expect(find.text('내 위치'), findsOneWidget);
      expect(find.byIcon(Icons.directions_bus_filled_rounded), findsOneWidget);
      // 하차 정류장 포함 마지막 4개만 노선에 그린다.
      expect(find.text('반월당'), findsNothing);
      expect(find.text('경대병원역'), findsOneWidget);
      expect(find.text('동대구역'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('says next stop when one stop remains', (tester) async {
      await _pump(tester, _status(remaining: 1, distance: 420));
      expect(find.text('다음 정류장이에요 · 420m'), findsOneWidget);
    });

    testWidgets('waits for the first location fix', (tester) async {
      await _pump(tester, _status());
      expect(find.text('내 위치를 찾고 있어요'), findsOneWidget);
      expect(find.text('내 위치'), findsNothing);
    });

    testWidgets('shows the alight-now message after arrival', (tester) async {
      await _pump(tester, _status(remaining: 0, distance: 120, arrived: true));
      expect(find.text('곧 하차해주세요'), findsOneWidget);
      expect(find.text('동대구역 정류장에 거의 다 왔어요'), findsOneWidget);
      expect(find.byIcon(Icons.directions_bus_filled_rounded), findsNothing);
    });

    testWidgets('stop button calls back', (tester) async {
      var stopped = false;
      await _pump(tester, _status(remaining: 3, distance: 2000),
          onStop: () => stopped = true);
      await tester.tap(find.text('알람 끄기'));
      expect(stopped, isTrue);
    });

    testWidgets('long stop names fit a narrow dark screen', (tester) async {
      await _pump(
        tester,
        _status(
          remaining: 3,
          distance: 2500,
          stops: const [
            '반월당역(1번출구)1',
            '대구은행본점앞(범어네거리방면)',
            '범어네거리(수성구청방면)',
            '동대구역복합환승센터앞',
          ],
        ),
        brightness: Brightness.dark,
        width: 320,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('동대구역복합환승센터앞에서 내려요'), findsOneWidget);
    });

    // S25에서 확인: '약령시건너(동성로입구)'와 하차 정류장 이름이 겹쳤다.
    testWidgets('긴 정류장 이름이 옆 이름과 겹치지 않는다', (tester) async {
      const stops = ['남문시장건너2', '반월당역(2번출구)', '약령시건너(동성로입구)', '경상감영공원건너'];
      await _pump(tester, _status(distance: 1100, stops: stops), width: 380);
      final labels = [
        for (final stop in stops) tester.getRect(find.text(stop).last),
      ];
      for (var i = 0; i + 1 < labels.length; i++) {
        expect(labels[i].right, lessThanOrEqualTo(labels[i + 1].left));
      }
    });

    testWidgets('a single target stop still draws', (tester) async {
      await _pump(
        tester,
        _status(remaining: null, distance: 800, stops: const ['동대구역']),
      );
      expect(find.text('800m 남았어요'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
