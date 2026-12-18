import 'package:daegu_bus_app/models/route_station.dart';
import 'package:daegu_bus_app/services/accubus_service.dart';
import 'package:daegu_bus_app/utils/precision_bus_placement.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<PrecisionBusPlacement> locate(
    String ordered,
    String previous,
    String next,
  ) {
    final ids = ordered.split('');
    final route = [
      for (var i = 0; i < ids.length; i++)
        RouteStation(
          stationId: ids[i],
          stationName: ids[i],
          sequenceNo: i + 1,
          latitude: 35.87,
          longitude: 128.60,
        ),
    ];
    final vehicles = [
      PrecisionBus(
        crfId: '9',
        vehicleNo: '2240',
        moveDir: '1',
        recentPath: const [],
        fix: AccubusFix(
          crfId: '9',
          posNo: 8,
          latitude: 35.8701,
          longitude: 128.6,
          heading: 0,
          speedKmh: 0,
          prevStopId: previous,
          nextStopId: next,
          nextStopName: '',
          gpsTime: '171100',
          path: const [],
          cursor: null,
        ),
      ),
    ];
    return placePrecisionBuses(route, vehicles);
  }

  test(
    'nonadjacent, duplicate pair and terminal are not invented route segments',
    () {
      expect(locate('ABCD', 'A', 'D'), isEmpty);
      expect(locate('ABABC', 'A', 'B'), isEmpty);
      expect(locate('ABCD', 'D', ''), isEmpty);
      expect(locate('ABCD', '', 'A'), isEmpty);
      expect(locate('ABCD', '', 'D').single.afterIndex, 2);
    },
  );

  test(
    'partial reference never shows distance to an unconfirmed next stop',
    () {
      expect(locate('ABCD', 'B', 'X').single.metersToNext, isNull);
      expect(locate('ABCAD', 'A', 'X'), isEmpty);
      expect(locate('ABCAD', 'A', 'D').single.afterIndex, 3);
    },
  );
}
