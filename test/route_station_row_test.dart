import 'package:daegu_bus_app/models/route_station.dart';
import 'package:daegu_bus_app/widgets/route_station_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  RouteStation station() => RouteStation(
        stationId: '7011004000',
        stationName: '동대구역복합환승센터앞',
        sequenceNo: 3,
      );

  Future<({int taps, int alarms})> pump(
    WidgetTester tester, {
    bool target = false,
    bool busy = false,
    bool showButton = true,
    Future<void> Function(WidgetTester)? act,
  }) async {
    var taps = 0;
    var alarms = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RouteStationRow(
          index: 2,
          station: station(),
          isFirst: false,
          isLast: false,
          isAlightingTarget: target,
          alightingBusy: busy,
          showAlightingButton: showButton,
          onTap: () => taps++,
          onAlightingPressed: () => alarms++,
        ),
      ),
    ));
    if (act != null) await act(tester);
    return (taps: taps, alarms: alarms);
  }

  testWidgets('알람 버튼은 줄 탭과 따로 동작한다', (tester) async {
    final result = await pump(tester, act: (t) async {
      await t.tap(find.bySemanticsLabel('동대구역복합환승센터앞에서 내릴 때 알려주기'));
      await t.tap(find.text('동대구역복합환승센터앞'));
    });
    expect(result.alarms, 1);
    expect(result.taps, 1);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('내릴 곳'), findsNothing);
  }, semanticsEnabled: true);

  testWidgets('켜진 정류장은 내릴 곳 태그와 끄기 라벨을 보인다', (tester) async {
    await pump(tester, target: true);
    expect(find.text('내릴 곳'), findsOneWidget);
    expect(find.bySemanticsLabel('동대구역복합환승센터앞 하차 알람 끄기'), findsOneWidget);
    expect(find.byIcon(Icons.notifications_active_rounded), findsOneWidget);
  }, semanticsEnabled: true);

  testWidgets('처리 중에는 버튼이 눌리지 않는다', (tester) async {
    final result = await pump(tester, busy: true, act: (t) async {
      await t.tap(find.byType(CircularProgressIndicator));
    });
    expect(result.alarms, 0);
  }, semanticsEnabled: true);

  testWidgets('지원하지 않는 플랫폼은 버튼 대신 화살표', (tester) async {
    await pump(tester, showButton: false);
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    expect(find.byIcon(Icons.notifications_none_rounded), findsNothing);
  });
}
