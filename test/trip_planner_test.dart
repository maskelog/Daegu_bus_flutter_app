import 'package:daegu_bus_app/models/commute_trip.dart';
import 'package:daegu_bus_app/models/bus_arrival.dart';
import 'package:daegu_bus_app/models/bus_info.dart';
import 'package:daegu_bus_app/services/trip_search_service.dart';
import 'package:daegu_bus_app/models/route_station.dart';
import 'package:daegu_bus_app/utils/commute_trip_store.dart';
import 'package:daegu_bus_app/utils/trip_planner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<RouteStation> route(List<String> ids) => [
  for (var i = 0; i < ids.length; i++)
    RouteStation(
      stationId: ids[i],
      stationName: '정류장${ids[i]}',
      sequenceNo: i + 1,
    ),
];

const origin = TripStop(id: '20069', stationId: '7001001700', name: '반월당');
const destination = TripStop(
  id: '09059',
  stationId: '7011004000',
  name: '동대구역복합환승센터앞',
);

void main() {
  test('same route number at another stop or direction does not win', () {
    final trip = CommuteTrip(
      slot: CommuteSlot.work,
      origin: origin,
      destination: destination,
      boardingRoutes: const [
        CommuteBoardingRoute(routeId: 'valid', stop: origin),
      ],
    );
    final restored = CommuteTrip.fromJson(trip.toJson())!;
    BusArrival bus(String routeId, String eta) => BusArrival(
      routeId: routeId,
      routeNo: '623',
      busInfoList: [
        BusInfo(
          busNumber: '623',
          currentStation: '테스트',
          remainingStops: '0',
          estimatedTime: eta,
        ),
      ],
    );
    final result = TripSearchService.selectBoardingArrivals(
      restored.boardingRoutes,
      [
        (arrival: bus('other-direction', '1분'), stop: origin),
        (arrival: bus('valid', '2분'), stop: destination),
        (arrival: bus('valid', '7분'), stop: origin),
      ],
    );
    expect(result.single.arrival.getFirstArrivalMinutes(), 7);
    expect(result.single.stop.sameAs(origin), isTrue);
  });

  group('commonRouteNos', () {
    test('출발 순서를 지키고 공백과 중복을 정리한다', () {
      expect(
        TripPlanner.commonRouteNos(
          ['650', ' 156', '402', '156', '805'],
          ['156', '402 ', '650', '937'],
        ),
        ['650', '156', '402'],
      );
    });

    test('겹치는 노선이 없으면 빈 목록', () {
      expect(TripPlanner.commonRouteNos(['306'], ['156']), isEmpty);
    });
  });

  group('findLeg', () {
    test('출발 뒤 도착이 있으면 정거장 수와 하차 정류장을 준다', () {
      final leg = TripPlanner.findLeg(
        route(['a', '7001001700', 'b', 'c', '7011004000', 'd']),
        originIds: origin.ids,
        destinationIds: destination.ids,
      );
      expect(leg, isNotNull);
      expect(leg!.stopCount, 3);
      expect(leg.destination.stationId, '7011004000');
    });

    test('도착이 출발보다 앞에만 있으면 반대 방향(null)', () {
      expect(
        TripPlanner.findLeg(
          route(['7011004000', 'a', '7001001700']),
          originIds: origin.ids,
          destinationIds: destination.ids,
        ),
        isNull,
      );
    });

    test('순환 노선에서 출발이 두 번 나오면 가까운 구간을 고른다', () {
      final leg = TripPlanner.findLeg(
        route(['7001001700', 'a', 'b', 'c', '7001001700', '7011004000']),
        originIds: origin.ids,
        destinationIds: destination.ids,
      );
      expect(leg!.stopCount, 1);
      expect(leg.originIndex, 4);
    });

    test('bsId로 들어온 정류장도 맞춘다', () {
      final leg = TripPlanner.findLeg(
        route(['20069', 'a', '09059']),
        originIds: origin.ids,
        destinationIds: destination.ids,
      );
      expect(leg!.stopCount, 2);
    });
  });

  test('distanceMeters: 길 건너편 정도 거리를 미터로 계산한다', () {
    // 위도 0.000365도 ≈ 40.6m
    final meters = TripPlanner.distanceMeters(
      35.87753531777345,
      128.62992386690667,
      35.87790,
      128.62992386690667,
    );
    expect(meters, closeTo(40.6, 1.0));
    expect(TripPlanner.distanceMeters(35.8, 128.6, 35.8, 128.6), 0);
  });

  group('CommuteSlot', () {
    test('오전은 출근, 오후는 퇴근을 먼저 권한다', () {
      expect(
        CommuteSlot.suggestedAt(DateTime(2026, 12, 11, 7, 40)),
        CommuteSlot.work,
      );
      expect(
        CommuteSlot.suggestedAt(DateTime(2026, 12, 11, 18, 5)),
        CommuteSlot.home,
      );
    });
  });

  group('CommuteTripStore', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('칸마다 저장하고 다시 읽는다', () async {
      await CommuteTripStore.save(
        const CommuteTrip(
          slot: CommuteSlot.work,
          origin: origin,
          destination: destination,
          routeNos: ['156', '650'],
          preferredRouteNo: '156',
          boardingStops: [
            TripStop(
              id: '20070',
              stationId: '7001011800',
              name: '반월당역(1번출구)2',
              latitude: 35.8625,
              longitude: 128.5929,
            ),
          ],
        ),
      );
      await CommuteTripStore.save(
        const CommuteTrip(
          slot: CommuteSlot.home,
          origin: destination,
          destination: origin,
        ),
      );

      final trips = await CommuteTripStore.load();
      expect(trips.keys, containsAll(CommuteSlot.values));
      final work = trips[CommuteSlot.work]!;
      expect(work.origin.stationId, '7001001700');
      expect(work.destination.name, '동대구역복합환승센터앞');
      expect(work.routeNos, ['156', '650']);
      expect(work.preferredRouteNo, '156');
      expect(work.arrivalStops.single.name, '반월당역(1번출구)2');
      expect(work.arrivalStops.single.latitude, 35.8625);
      final home = trips[CommuteSlot.home]!;
      expect(home.preferredRouteNo, isNull);
      // 탈 정류장을 따로 저장하지 않았으면 출발 정류장에서 도착 정보를 본다.
      expect(home.arrivalStops.single.stationId, destination.stationId);
    });

    test('지우면 그 칸만 빠지고 깨진 항목은 건너뛴다', () async {
      SharedPreferences.setMockInitialValues({
        'commute_trips': ['{깨짐', '{"slot":"nope"}'],
      });
      expect(await CommuteTripStore.load(), isEmpty);

      await CommuteTripStore.save(
        const CommuteTrip(
          slot: CommuteSlot.work,
          origin: origin,
          destination: destination,
        ),
      );
      await CommuteTripStore.remove(CommuteSlot.work);
      expect(await CommuteTripStore.load(), isEmpty);
    });
  });
}
