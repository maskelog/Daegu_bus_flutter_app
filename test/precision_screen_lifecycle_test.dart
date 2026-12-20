import 'dart:convert';

import 'package:daegu_bus_app/models/bus_route.dart';
import 'package:daegu_bus_app/screens/route_map_screen.dart';
import 'package:daegu_bus_app/services/accubus_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'helpers/test_app.dart';

void main() {
  for (final away in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.detached,
  ]) {
    testWidgets('노선 조회: ${away.name} 상태와 복귀 후에는 요청 0, 직접 켜야 재개', (
      tester,
    ) async {
      const api = MethodChannel('com.devground.daegubus/bus_api');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        api,
        (call) async => call.method == 'getRouteStations'
            ? jsonEncode([
                {
                  'stationId': '7021020000',
                  'stationName': '경대교건너',
                  'sequenceNo': 1,
                },
              ])
            : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(api, null));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      var listRequests = 0;
      PrecisionBusTracker tracker(String routeId) => PrecisionBusTracker(
        routeId,
        now: tester.binding.clock.now,
        api: AccubusApi(
          client: MockClient((request) async {
            expect(request.url.path, contains('/realtime/pos/3000304001'));
            listRequests++;
            return http.Response('{"header":{"success":true},"body":[]}', 200);
          }),
        ),
      );
      await tester.pumpWidget(
        await buildTestMaterialApp(
          home: RouteMapScreen(
            initialRoute: BusRoute(
              id: '3000304001',
              routeNo: '304',
              routeTp: '',
              startPoint: '',
              endPoint: '',
            ),
            trackerFactory: tracker,
          ),
        ),
      );
      await tester.pump();
      final toggle = find.byType(Switch);
      expect(tester.widget<Switch>(toggle).value, isTrue);
      expect(listRequests, 1);
      tester.binding.handleAppLifecycleStateChanged(away);
      await tester.pump(const Duration(minutes: 2));
      expect(listRequests, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(minutes: 2));
      expect(listRequests, 1);
      expect(tester.widget<Switch>(toggle).value, isFalse);
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pump();
      expect(tester.widget<Switch>(toggle).value, isTrue);
      expect(listRequests, 2);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(minutes: 2));
      expect(listRequests, 2);
    });
  }
  // S25(Android 17)에서 화면은 보이고 조작도 되는데 Flutter 수명 주기가 resumed로
  // 돌아오지 않은 채 노선도가 열렸다. 스위치를 눌러도 꺼진 채로 남았다.
  testWidgets('수명 주기가 resumed가 아니어도 사용자가 스위치를 켜면 조회를 시작한다', (
    tester,
  ) async {
    const api = MethodChannel('com.devground.daegubus/bus_api');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      api,
      (call) async => call.method == 'getRouteStations'
          ? jsonEncode([
              {
                'stationId': '7021020000',
                'stationName': '경대교건너',
                'sequenceNo': 1,
              },
            ])
          : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(api, null));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    addTearDown(() => tester.binding
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    var listRequests = 0;
    PrecisionBusTracker tracker(String routeId) => PrecisionBusTracker(
          routeId,
          now: tester.binding.clock.now,
          api: AccubusApi(
            client: MockClient((request) async {
              listRequests++;
              return http.Response('{"header":{"success":true},"body":[]}', 200);
            }),
          ),
        );
    await tester.pumpWidget(
      await buildTestMaterialApp(
        home: RouteMapScreen(
          initialRoute: BusRoute(
            id: '3000304001',
            routeNo: '304',
            routeTp: '',
            startPoint: '',
            endPoint: '',
          ),
          trackerFactory: tracker,
        ),
      ),
    );
    await tester.pump();
    final toggle = find.byType(Switch);
    expect(tester.widget<Switch>(toggle).value, isFalse);
    expect(listRequests, 0);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump();
    expect(tester.widget<Switch>(toggle).value, isTrue);
    expect(listRequests, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 2));
  });
}
