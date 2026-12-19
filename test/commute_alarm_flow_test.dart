import 'package:daegu_bus_app/models/auto_alarm.dart';
import 'package:daegu_bus_app/models/favorite_bus.dart';
import 'package:daegu_bus_app/screens/auto_alarm_edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('출퇴근 예약 편집은 실제 승차 정류장과 노선을 유지한다', (tester) async {
    AutoAlarm? saved;
    const boarding = FavoriteBus(
      stationId: '7011004000',
      stationName: '실제 승차 정류장',
      routeId: '3000623002',
      routeNo: '623',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                saved = await Navigator.of(context).push<AutoAlarm>(
                  MaterialPageRoute(
                    builder: (_) => const AutoAlarmEditScreen(
                      selectedFavoriteBus: boarding,
                      lockRoute: true,
                      initialExcludeHolidays: true,
                      initialIsCommuteAlarm: false,
                    ),
                  ),
                );
              },
              child: const Text('퇴근길 반복 알람'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('퇴근길 반복 알람'));
    await tester.pumpAndSettle();
    expect(find.text('실제 승차 정류장'), findsOneWidget);
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(saved!.stationId, '7011004000');
    expect(saved!.routeId, '3000623002');
    expect(saved!.repeatDays, [1, 2, 3, 4, 5]);
    expect(saved!.isCommuteAlarm, isFalse);
    expect(saved!.excludeHolidays, isTrue);
  });
}
