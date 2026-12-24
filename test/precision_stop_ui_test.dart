import 'dart:convert';

import 'package:daegu_bus_app/models/bus_arrival.dart';
import 'package:daegu_bus_app/models/bus_info.dart';
import 'package:daegu_bus_app/models/bus_stop.dart';
import 'package:daegu_bus_app/models/precision_stop_focus.dart';
import 'package:daegu_bus_app/models/route_station.dart';
import 'package:daegu_bus_app/screens/home_widgets.dart';
import 'package:daegu_bus_app/screens/map_screen.dart';
import 'package:daegu_bus_app/screens/route_map_screen.dart';
import 'package:daegu_bus_app/services/accubus_service.dart';
import 'package:daegu_bus_app/utils/precision_bus_placement.dart';
import 'package:daegu_bus_app/widgets/precision_bus_row.dart';
import 'package:daegu_bus_app/widgets/precision_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/test_app.dart';

void main() {
  final stop = BusStop(id: '00247', name: '경대교건너', stationId: '7021020000');
  BusArrival arrival(String direction) => BusArrival(
    routeNo: '304',
    routeId: '3000304001',
    direction: direction,
    busInfoList: [
      BusInfo(
        busNumber: '2240',
        crfId: '111',
        currentStation: '경대교',
        remainingStops: '2',
        estimatedTime: '5분',
      ),
    ],
  );

  test('선택한 도착 차량은 노선·방향·고유번호 모두 일치해야 한다', () {
    final picked = PrecisionStopFocus.fromArrival(stop, arrival('1'));
    expect(picked.matches('3000304001', '1', '111'), isTrue);
    expect(picked.matches('3000304001', '0', '111'), isFalse);
    expect(picked.matches('3000304001', '1', '2240'), isFalse);
    expect(picked.matches('3000623002', '1', '111'), isFalse);
    expect(
      PrecisionStopFocus.fromArrival(
        stop,
        arrival(''),
      ).matches('3000304001', '', '111'),
      isFalse,
    );
  });
  test('노선 위치가 0,0이어도 정류장 좌표를 사용하고 반복 ID는 방향으로 구분한다', () {
    final origin = BusStop(
      id: '7010000001',
      name: '선택 정류장',
      latitude: 35.88001,
      longitude: 128.60002,
    );
    final focus = PrecisionStopFocus.fromArrival(origin, arrival('1'));
    final list = [
      for (final dir in ['0', '1'])
        RouteStation(
          stationId: origin.id,
          stationName: origin.name,
          sequenceNo: 1,
          direction: dir,
          latitude: 0,
          longitude: 0,
        ),
    ];
    expect(focus.indexIn(list), 1);
    expect(focus.pointIn(list), (35.88001, 128.60002));
    expect(
      PrecisionStopFocus.fromArrival(origin, arrival('')).indexIn(list),
      isNull,
    );
    expect(PrecisionStopFocus.validStopPoint(0, 0), false);
  });
  test('실패·운행 없음·신선한 좌표 없음·구간 미배치가 서로 다르다', () {
    String label(bool failed, int listed, int located, int placed) =>
        precisionStatus(
          enabled: true,
          loaded: true,
          failed: failed,
          listed: listed,
          located: located,
          placed: placed,
        );
    expect(label(true, 0, 0, 0), contains('갱신하지 못'));
    expect(label(false, 0, 0, 0), contains('운행 차량 없음'));
    expect(label(false, 2, 0, 0), contains('최신 위치 없음'));
    expect(label(false, 2, 2, 0), contains('지도 2대'));
    expect(label(true, 2, 1, 0), contains('일부 갱신 실패'));
  });
  test('정상 실시간 정보가 있거나 실제 빈 목록이면 일반 위치 대체 조회 안 함', () {
    bool need(bool on, bool loaded, bool failed, int listed, int located) =>
        needsStandardPositionFallback(
          precisionEnabled: on,
          loaded: loaded,
          failed: failed,
          listed: listed,
          located: located,
        );
    expect(need(true, false, false, 0, 0), false);
    expect(need(true, true, false, 0, 0), false);
    expect(need(true, true, false, 9, 9), false);
    expect(need(true, true, true, 9, 3), false);
    expect(need(true, true, true, 0, 0), true);
    expect(need(true, true, false, 9, 0), true);
    expect(need(false, false, false, 0, 0), true);
  });
  testWidgets('좁은 야간 화면과 큰 글씨에서 거리·관측 시각이 잘리지 않는다', (tester) async {
    const fix = AccubusFix(
      crfId: '111',
      posNo: 1,
      latitude: 35.8,
      longitude: 128.5,
      heading: 0,
      speedKmh: 0,
      prevStopId: 'A',
      nextStopId: 'B',
      nextStopName: '나',
      gpsTime: '120000',
      path: [],
      cursor: null,
    );
    const bus = PrecisionBus(
      crfId: '111',
      vehicleNo: '2240',
      moveDir: '1',
      fix: fix,
      recentPath: [],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: const Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Center(
              child: SizedBox(
                width: 250,
                child: PrecisionBusRow(
                  placement: PrecisionBusPlacement(
                    afterIndex: 0,
                    bus: bus,
                    metersToNext: 120,
                  ),
                  ageSeconds: 7,
                  selectedArrival: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('차량 2240 · 정차 중'), findsOneWidget);
    final text = tester.widget<Text>(find.textContaining('직선 약 120 m'));
    expect(text.data, contains('7초 전'));
    expect(text.maxLines, isNull);
    expect(tester.takeException(), isNull);
  });
  testWidgets('홈 도착 행에서 지정 정류장·방향으로 이동, OFF면 지도도 OFF', (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('com.devground.daegubus/bus_api');
    messenger.setMockMethodCallHandler(channel, (c) async {
      if (c.method == 'getRouteStations') {
        return jsonEncode([
          {'stationId': '7021019999', 'stationName': '앞 정류장', 'sequenceNo': 1},
          {'stationId': '7021020000', 'stationName': '경대교건너', 'sequenceNo': 2},
        ]);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      await buildTestMaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HomeMainStationCard(
              selectedStop: stop,
              isLoading: false,
              errorMessage: null,
              busArrivals: [arrival('0'), arrival('1')],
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
    // 카드 제목에 정류장 이름이 있으니 버스 행마다 다시 쓰지 않는다.
    expect(find.text('경대교건너'), findsOneWidget);
    final entry = find.byKey(const ValueKey('live-00247-3000304001-1'));
    // 따로 한 줄을 차지하던 버튼 대신, 행 안의 "N 개소전" 글자를 누른다.
    expect(find.text('이 정류장 주변 버스 위치'), findsNothing);
    expect(
      find.descendant(of: find.byType(HomeRouteItem), matching: entry),
      findsOneWidget,
    );
    expect(
      find.descendant(of: entry, matching: find.textContaining('개소전')),
      findsOneWidget,
    );
    // 방향(0·1)별로 한 행씩 있다.
    expect(find.byTooltip('304번 버스 위치 보기'), findsNWidgets(2));
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final page = tester.widget<RouteMapScreen>(find.byType(RouteMapScreen));
    expect(page.stopFocus!.direction, '1');
    expect(page.stopFocus!.stop.getEffectiveStationId(), '7021020000');
    expect(find.text('선택한 정류장 · 경대교건너'), findsOneWidget);
    final toggle = find.byType(Switch);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.map_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final map = tester.widget<MapScreen>(find.byType(MapScreen));
    expect(map.precisionEnabled, false);
    expect(map.stopFocus!.direction, '1');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 16));
  });
}
