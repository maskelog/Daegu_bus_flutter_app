import 'dart:io';

import 'package:daegu_bus_app/models/route_station.dart';
import 'package:daegu_bus_app/utils/alighting_alarm_plan.dart';
import 'package:flutter_test/flutter_test.dart';

RouteStation _station(String id, int seq) =>
    RouteStation(stationId: id, stationName: '정류장$id', sequenceNo: seq);

void main() {
  group('AlightingAlarmPlan', () {
    test('하차 정류장보다 앞선 정류장만 노선 순서대로 넘긴다', () {
      final route = [
        _station('C', 3),
        _station('A', 1),
        _station('B', 2),
        _station('D', 4),
      ];

      final before = AlightingAlarmPlan.stationsBefore(route, route[0]);

      expect(before.map((s) => s.stationId), ['A', 'B']);
    });

    test('순환 노선은 같은 정류장이 다시 나와도 sequenceNo 기준으로 자른다', () {
      final route = [
        _station('A', 1),
        _station('B', 2),
        _station('C', 3),
        _station('B', 4),
        _station('A', 5),
      ];
      final secondB = route[3];

      final before = AlightingAlarmPlan.stationsBefore(route, secondB);

      expect(before.map((s) => s.sequenceNo), [1, 2, 3]);
    });

    test('채널 인자에 하차 정류장 ID 후보와 설정값을 담는다', () {
      final route = [_station('A', 1), _station('B', 2), _station('C', 3)];

      final args = AlightingAlarmPlan.buildStartArguments(
        target: route[2],
        effectiveStationId: '7021042100',
        routeStations: route,
        routeNo: '623',
        radiusMeters: 500,
        alarmSound: true,
      );

      expect(args['targetIds'], ['C', '7021042100']);
      expect(args['targetName'], '정류장C');
      expect(args['routeNo'], '623');
      expect(args['radiusMeters'], 500);
      expect(args['alarmSound'], true);
      expect(args['previousStops'], [
        {
          'ids': ['A'],
          'name': '정류장A'
        },
        {
          'ids': ['B'],
          'name': '정류장B'
        },
      ]);
    });

    test('변환된 정류장 ID가 같으면 한 번만 넣는다', () {
      final target = _station('7021042100', 1);

      final args = AlightingAlarmPlan.buildStartArguments(
        target: target,
        effectiveStationId: '7021042100',
        routeStations: [target],
      );

      expect(args['targetIds'], ['7021042100']);
      expect(args['previousStops'], isEmpty);
    });
  });

  group('하차 알람 Android 선언', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final service = File(
      'android/app/src/main/kotlin/com/devground/daegubus/services/AlightingAlarmService.kt',
    ).readAsStringSync();

    test('위치 포그라운드 서비스로 선언하고 백그라운드 위치 권한은 쓰지 않는다', () {
      expect(manifest,
          contains('android.permission.FOREGROUND_SERVICE_LOCATION'));
      expect(
        manifest,
        contains(
          'android:name="com.devground.daegubus.services.AlightingAlarmService" '
          'android:exported="false" android:foregroundServiceType="location"',
        ),
      );
      expect(manifest,
          isNot(contains('android.permission.ACCESS_BACKGROUND_LOCATION')));
    });

    test('서비스는 location 타입으로 startForeground하고 구형 리스너 메서드를 구현한다', () {
      expect(service, contains('ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION'));
      expect(service, contains('override fun onStatusChanged('));
      expect(service, contains('override fun onProviderDisabled('));
      expect(service, contains('.setSmallIcon(R.drawable.notification_icon)'));
      expect(service, isNot(contains('IMPORTANCE_MAX')));
    });
  });
}
