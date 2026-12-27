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

  AutoAlarm alarm({required bool useTTS, bool silent = false}) => AutoAlarm(
        id: 'a',
        routeNo: '651',
        stationName: '대구역건너',
        stationId: '7001010500',
        routeId: '3000651000',
        hour: 8,
        minute: 0,
        repeatDays: [1, 2, 3],
        useTTS: useTTS,
        silent: silent,
      );

  Future<AutoAlarm?> edit(
    WidgetTester tester,
    AutoAlarm initial, {
    String? choose,
    required String expectHint,
  }) async {
    AutoAlarm? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              saved = await Navigator.of(context).push<AutoAlarm>(
                MaterialPageRoute(
                  builder: (_) => AutoAlarmEditScreen(
                    autoAlarm: initial,
                    lockRoute: true,
                  ),
                ),
              );
            },
            child: const Text('열기'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    if (choose != null) {
      await tester.ensureVisible(find.text(choose));
      await tester.tap(find.text(choose));
      await tester.pumpAndSettle();
    }
    expect(find.text(expectHint), findsOneWidget);
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    return saved;
  }

  testWidgets('무음을 고르면 음성과 알람음이 모두 꺼진 알람으로 저장한다', (tester) async {
    final saved = await edit(
      tester,
      alarm(useTTS: true),
      choose: '무음',
      expectHint: '소리와 진동 없이 알림만 표시해요',
    );
    expect(saved!.silent, isTrue);
    expect(saved.useTTS, isFalse);
    expect(saved.vibrate, isFalse);
  });

  testWidgets('진동을 고르면 소리 없이 진동하는 알람으로 저장한다', (tester) async {
    const hint = '소리 없이 추적을 시작할 때와 버스가 곧 도착할 때 진동해요';
    final saved = await edit(
      tester,
      alarm(useTTS: true),
      choose: '진동',
      expectHint: hint,
    );
    expect(saved!.vibrate, isTrue);
    expect(saved.silent, isTrue);
    expect(saved.useTTS, isFalse);

    final reopened = await edit(
      tester,
      AutoAlarm.fromJson(saved.toJson()),
      expectHint: hint,
    );
    expect(reopened!.vibrate, isTrue);
  });

  testWidgets('음성을 꺼 둔 기존 알람은 알람음으로 이어진다', (tester) async {
    final saved = await edit(
      tester,
      alarm(useTTS: false),
      expectHint: '추적을 시작할 때 알람음이 최대 60초 울려요',
    );
    expect(saved!.silent, isFalse);
    expect(saved.useTTS, isFalse);
  });

  testWidgets('무음 알람에서 음성 안내로 바꾸면 무음이 풀린다', (tester) async {
    final saved = await edit(
      tester,
      alarm(useTTS: false, silent: true),
      choose: '음성 안내',
      expectHint: '버스 도착 정보를 음성으로 안내해요',
    );
    expect(saved!.silent, isFalse);
    expect(saved.useTTS, isTrue);
  });

  test('무음 값이 없는 예전 저장 데이터는 무음이 아니다', () {
    final json = alarm(useTTS: false, silent: true).toJson();
    expect(AutoAlarm.fromJson(json).silent, isTrue);
    json.remove('silent');
    json.remove('vibrate');
    expect(AutoAlarm.fromJson(json).silent, isFalse);
    expect(AutoAlarm.fromJson(json).vibrate, isFalse);
  });
}
