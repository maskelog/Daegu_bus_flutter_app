# 노선 즐겨찾기와 방향별 노선도

> 이 문서는 **현재 상태**를 서술한다. 변경 이력은 [devlog.md](../devlog.md)를 참조한다.
> 마지막 갱신: 2026-12-24

## 노선도 탭 (`lib/widgets/favorite_routes_view.dart`)

- 노선도 화면 위쪽의 별을 누르면 노선 즐겨찾기에 들어간다. 저장은 SharedPreferences `favorite_routes`
  (`lib/utils/favorite_route_store.dart`, 추가한 순서). 정류장 즐겨찾기(`favorites`)·버스 즐겨찾기(`favorite_buses`)와 별개다.
- 카드마다 방향별로 **내 위치에서 가장 가까운 정류장**, 직선거리, 다음 버스를 보여 준다.
  방향 줄을 누르면 버스 상세(승차 알람), 노선 줄을 누르면 노선도가 열린다.
- 1km보다 멀면 도착 정보를 조회하지 않고 가장 가까운 정류장 이름과 거리만 알린다.
- 탭을 열 때, 앱으로 돌아올 때, 보이는 동안 1분마다 갱신한다. 여러 노선이 같은 정류장을 쓰면 한 번만 조회한다.
- 탭을 여는 것만으로 위치 권한을 묻지 않는다. "위치 확인"을 눌렀을 때만 묻는다.
  위치는 `LocationService.locateForStops`(높은 정확도, 8초)로 받고, 실패하면 5분 안의 마지막 위치만 쓴다.
- 도착 정보 조회 실패는 "오는 버스 없음"과 구분해 "도착 정보 확인 실패"로 보여 준다.

## 방향

- BIS `bs/route`의 `seq`는 **방향(`moveDir`)마다 1부터 다시 시작한다.** `seq`만으로 정렬하면 두 방향이 섞인다.
  순서는 `RouteStation.compareInRoute`(방향 → 순번)와 네이티브 `getBusRouteMap`의 같은 정렬을 쓴다.
- 노선도는 `splitRouteDirections`로 나눈 방향을 하나씩 보여 준다. 이름은 그 방향의 마지막 정류장이다.
  처음 방향은 선택한 정류장 → 하차 알람 정류장 → 도착 정보의 방향 → 첫 방향 순으로 고른다.
- 방향을 넘어가면 안 되는 계산: 초정밀 차량 배치(`placePrecisionBuses`), 출발·도착 구간(`TripPlanner.findLeg`),
  하차 알람의 이전 정류장(`AlightingAlarmPlan.stationsBefore`).
- 화면에는 `moveDir` 값을 그대로 쓰지 않는다(`BusArrival.directionText`).

## 좌표

`bs/route`의 `lat`/`lng`(WGS84)를 네이티브가 그대로 넘긴다. 노선도에서 지도를 열면 보고 있는 방향의
정류장만 순번 핀으로 찍는다. 차량은 양방향 모두 표시한다.

## 테스트

`test/route_directions_test.dart`, `test/favorite_routes_view_test.dart`
