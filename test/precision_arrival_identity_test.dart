import 'dart:convert';

import 'package:daegu_bus_app/models/bus_info.dart';
import 'package:daegu_bus_app/services/station_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'arr2 preserves route + direction + crfId, including cache round trip',
    () async {
      SharedPreferences.setMockInitialValues({});
      const channel = MethodChannel('com.devground.daegubus/bus_api');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'getStationInfo');
        calls++;
        final rows = [
          for (var i = 0; i < 2; i++)
            {
              'routeId': 3000304001,
              'routeNo': '304',
              'moveDir': i,
              'crfId': 9910 + i,
              'vhcNo2': '2240',
              'bsNm': '예시',
              'bsGap': 3,
              'arrState': '7분',
            },
        ];
        return jsonEncode([
          {'routeNo': '304', 'arrList': rows},
        ]);
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final service = StationService();
      for (var i = 0; i < 2; i++) {
        final rows = await service.getStationInfo('7000000001');
        expect(
          rows.map((a) => '${a.routeId}/${a.direction}/${a.firstBus?.crfId}'),
          ['3000304001/0/9910', '3000304001/1/9911'],
        );
        expect(rows.map((a) => a.firstBus?.busNumber), ['2240', '2240']);
      }
      expect(calls, 1);
    },
  );

  test('legacy records never substitute plate, zero or missing ID', () {
    for (final id in [null, 0, '000', '', 'null', '/', '12.0']) {
      final bus = BusInfo.fromJson({'busNumber': '2240', 'crfId': id});
      expect(bus.crfId, isNull);
      expect(bus.toJson().containsKey('crfId'), isFalse);
    }
    expect(BusInfo.fromJson({'crfId': '0009'}).copyWith().crfId, '0009');
    expect(BusInfo.fromJson({'crfId': 'DG_9910-A'}).crfId, 'DG_9910-A');
  });
}
