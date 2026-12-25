import 'dart:convert';

import 'package:daegu_bus_app/models/bus_arrival.dart';
import 'package:daegu_bus_app/models/bus_info.dart';
import 'package:daegu_bus_app/models/bus_route.dart';
import 'package:daegu_bus_app/models/route_station.dart';
import 'package:daegu_bus_app/screens/route_map_screen.dart';
import 'package:daegu_bus_app/services/accubus_service.dart';
import 'package:daegu_bus_app/utils/favorite_route_store.dart';
import 'package:daegu_bus_app/widgets/favorite_routes_view.dart';
import 'package:daegu_bus_app/widgets/route_station_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'helpers/test_app.dart';

final _route = BusRoute(
  id: 'R304',
  routeNo: '304',
  routeTp: '3',
  startPoint: '삼산리',
  endPoint: '유통단지',
);

const _stops = [
  ('T', '삼산리', '0', 1, 35.80),
  ('A', '새동네아파트앞', '0', 2, 35.81),
  ('B', '유통단지', '0', 3, 35.82),
  ('b', '유통단지건너', '1', 1, 35.8201),
  ('a', '새동네아파트건너', '1', 2, 35.8101),
  ('t', '삼산리종점', '1', 3, 35.8001),
];

List<RouteStation> get _stations => [
  for (final (id, name, dir, seq, lat) in _stops)
    RouteStation(
      stationId: id,
      stationName: name,
      sequenceNo: seq,
      direction: dir,
      latitude: lat,
      longitude: 128.6,
    ),
];

BusArrival _arrival(String direction, String minutes) => BusArrival(
  routeNo: '304',
  routeId: 'R304',
  direction: direction,
  busInfoList: [
    BusInfo(
      busNumber: '2240',
      currentStation: '',
      remainingStops: '4',
      estimatedTime: minutes,
    ),
  ],
);

void main() {
  Future<List<String>> pumpView(
    WidgetTester tester, {
    (double, double)? position = (35.8101, 128.6),
    List<bool>? asks,
    List<BusRoute>? opened,
    Size size = const Size(320, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final requested = <String>[];
    final app = await buildTestMaterialApp(
      home: Scaffold(
        body: FavoriteRoutesView(
          onOpenRoute: (route) async => opened?.add(route),
          locate: ({required ask}) async {
            asks?.add(ask);
            return position;
          },
          loadStations: (_) async => _stations,
          loadArrivals: (id) async {
            requested.add(id);
            if (id == 'a') throw Exception('offline');
            return [_arrival('1', '99분'), _arrival('0', '5분')];
          },
        ),
      ),
    );
    await FavoriteRouteStore.add(_route);
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    return requested;
  }

  testWidgets('방향마다 가까운 정류장과 그 방향의 버스를 보여 준다', (tester) async {
    final opened = <BusRoute>[];
    final requested = await pumpView(tester, opened: opened);

    expect(requested.toSet(), {'A', 'a'});
    expect(find.text('유통단지 방향'), findsOneWidget);
    expect(find.text('새동네아파트앞'), findsOneWidget);
    expect(find.text('5분'), findsOneWidget);
    expect(find.text('99분'), findsNothing);
    expect(find.text('4 개소전'), findsOneWidget);
    // 실패한 방향은 "버스 없음"이 아니라 실패로 말한다.
    expect(find.text('삼산리종점 방향'), findsOneWidget);
    expect(find.text('도착 정보 확인 실패'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 상세 창에는 방향 내부 코드('0')를 내보이지 않는다.
    await tester.tap(find.text('새동네아파트앞'));
    await tester.pumpAndSettle();
    expect(find.text('→ 0'), findsNothing);
    expect(find.text('4 개소전'), findsNWidgets(2));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.text('삼산리 ⇄ 유통단지'));
    await tester.pumpAndSettle();
    expect(opened.single.id, 'R304');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('멀리 있으면 도착 정보를 조회하지 않고 가장 가까운 곳만 알린다', (tester) async {
    final requested = await pumpView(tester, position: (35.90, 128.6));
    expect(requested, isEmpty);
    expect(find.textContaining('근처에 정류장이 없어요'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('탭을 여는 것만으로 위치 권한을 묻지 않고, 버튼을 눌러야 묻는다', (tester) async {
    final asks = <bool>[];
    await pumpView(tester, position: null, asks: asks);
    expect(asks, [false]);
    await tester.tap(find.text('위치 확인'));
    await tester.pumpAndSettle();
    expect(asks, [false, true]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('별을 눌러 빼고 되돌릴 수 있다', (tester) async {
    await pumpView(tester);
    await tester.tap(find.byTooltip('304번 노선 즐겨찾기 해제'));
    await tester.pumpAndSettle();
    expect(find.text('자주 보는 노선을 모아 보세요'), findsOneWidget);
    await tester.tap(find.text('되돌리기'));
    await tester.pumpAndSettle();
    expect(find.text('삼산리 ⇄ 유통단지'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  // S25에서 확인: 검색으로 연 노선도에서 별을 누르고 돌아오면 탭이 빈 화면 그대로였다.
  testWidgets('다른 화면에서 별을 누르면 열려 있던 탭에 바로 나타난다', (tester) async {
    await pumpView(tester);
    await FavoriteRouteStore.remove('R304');
    await tester.pumpAndSettle();
    expect(find.text('자주 보는 노선을 모아 보세요'), findsOneWidget);
    await FavoriteRouteStore.add(_route);
    await tester.pumpAndSettle();
    expect(find.text('삼산리 ⇄ 유통단지'), findsOneWidget);
    expect(find.text('5분'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await FavoriteRouteStore.remove('R304');
    expect(tester.takeException(), isNull);
  });

  testWidgets('노선도: 한 방향씩 보여 주고 별로 즐겨찾기한다', (tester) async {
    const api = MethodChannel('com.devground.daegubus/bus_api');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      api,
      (call) async => call.method == 'getRouteStations'
          ? jsonEncode([for (final s in _stations.reversed) s.toJson()])
          : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(api, null));
    tester.view.physicalSize = const Size(360, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      await buildTestMaterialApp(
        home: RouteMapScreen(
          initialRoute: _route,
          trackerFactory: (id) => PrecisionBusTracker(
            id,
            api: AccubusApi(
              client: MockClient(
                (_) async => http.Response(
                  '{"header":{"success":true},"body":[]}',
                  200,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    List<String> names() => [
      for (final row in tester.widgetList<RouteStationRow>(
        find.byType(RouteStationRow),
      ))
        row.station.stationName,
    ];
    expect(names(), ['삼산리', '새동네아파트앞', '유통단지']);
    expect(find.text('정류장 목록 (3개)'), findsOneWidget);
    await tester.tap(find.text('삼산리종점').first);
    await tester.pump();
    expect(names(), ['유통단지건너', '새동네아파트건너', '삼산리종점']);

    await tester.tap(find.byIcon(Icons.star_outline_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.star_rounded), findsOneWidget);
    expect(await FavoriteRouteStore.contains('R304'), isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 1));
  });
}
