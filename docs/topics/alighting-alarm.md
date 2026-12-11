# 하차 알람 (내릴 정류장 도착 알림)

> 이 문서는 **현재 상태**를 서술한다. 변경 이력은 [devlog.md](../devlog.md)를 참조한다.
> 마지막 갱신: 2026-12-11

## 개요

버스를 탄 사용자가 내릴 정류장을 고르면, GPS 위치가 그 정류장 반경(200/300/500m)
안에 들어올 때 진동·알림·TTS(선택 시 알람음)로 알려준다. 버스 실시간 위치 API 대신
**휴대폰 GPS**를 쓴다. 사용자가 어느 차량에 탔는지 몰라도 되고, 버스 위치 갱신 지연이 없기 때문이다.

## 진입 경로

노선도 화면(`RouteMapScreen`) → 정류장 탭 → 도착 예정 시트의
**"여기서 내릴 때 알려주기"** → 다이얼로그(알림 거리, 알람음) → 시작.
켜진 동안 노선도 상단에 **진행 카드**(`lib/widgets/alighting_progress_card.dart`)가 뜬다.
하차 정류장 포함 마지막 4정거장을 가로 노선으로 그리고, 가장 가까운 정류장에 버스 아이콘과
"내 위치" 말풍선, 아래에 "2정거장 전 · 1.2km" 같은 안내를 보여 준다. 도착 알림이 울리면
어두운 "곧 하차해주세요" 안내로 바뀐다(알림 제목도 같은 문구). 화면은 3초마다
`getAlightingAlarmStatus`(stopNames, distanceMeters, remainingStops, arrived)로 갱신한다.
노선 목록의 그 정류장에는 "내릴 곳" 태그가 붙는다. 끄는 방법은 카드의 "알람 끄기", 시작 스낵바의 "끄기",
같은 정류장 시트의 **"하차 알람 끄기"**, 진행 알림의 "알람 끄기" 액션이다.
다이얼로그는 정류장 이름 카드, 거리 세그먼트(선택에 따라 안내 문구가 바뀜), 알람음 스위치로 구성된다.
iOS 등 Android가 아니면 시작 버튼을 보이지 않는다(`AlightingAlarmService.isSupported`).
GPS가 꺼져 있으면 스낵바의 "위치 설정"으로 시스템 위치 설정을 연다.

## 구성 요소

| 위치 | 담당 |
|---|---|
| `lib/utils/alighting_alarm_plan.dart` | 채널 인자 생성, 하차 정류장 이전 정류장 추출(순환 노선은 `sequenceNo` 기준) — 순수 함수 |
| `lib/services/alighting_alarm_service.dart` | 권한(앱 사용 중 위치, 알림)·GPS 켜짐 확인 후 채널 호출, 상태 조회 |
| `channels/AlightingAlarmChannelHandler.kt` | `com.devground.daegubus/alighting_alarm` 채널. 정류장 ID → `bus_stops.db` 좌표 변환 후 서비스 시작 |
| `services/AlightingAlarmService.kt` | `foregroundServiceType="location"` 포그라운드 서비스. `LocationManager`(GPS+네트워크, 3초) 구독, 알림·진동·TTS·알람음 |
| `utils/AlightingAlarmTracker.kt` | 거리·남은 정류장 수·이벤트 판정 (JVM 단위 테스트 `AlightingAlarmTrackerTest`) |
| `utils/DatabaseHelper.getStationCoordinates()` | `station_id` 또는 `bsId`로 위경도 조회 |

## 판정 규칙 (`AlightingAlarmTracker`)

- 정확도 200m를 넘는 위치는 버린다.
- 하차 정류장까지 하버사인 거리가 반경 이하가 되면 `ARRIVED`를 **한 번만** 낸다.
- 노선 정류장 좌표로 "가장 가까운 정류장"(120m 이내)을 찾아 남은 정류장 수를 추정한다.
  처음엔 전체를, 이후엔 현재 인덱스부터 5개 앞까지만 보고 뒤로 가지 않는다.
  남은 정류장이 1이 되면 `NEXT_STOP_IS_TARGET`("다음 정류장은 …")을 한 번 낸다.
- 좌표가 없는 중간 정류장은 빠지고, 하차 정류장 좌표가 없으면 시작하지 않는다(`NO_COORDINATES`).
- 2시간(수동 승차알람과 같은 상한)이 지나면 자동 종료한다.

## 도착 시 동작과 종료

- 높은 중요도 채널(`alighting_alert`) 알림 + 긴 진동 패턴 + TTS 2회(12초 간격).
- 알람음은 다이얼로그에서 켠 경우만 `BusAlertAlarmSoundPlayer`로 재생한다(60초 자동 정지).
- TTS는 기존 출력 정책을 따른다: `AppSettings.speaker_mode`가 이어폰 전용이고 이어폰이 없으면
  말하지 않는다(진동·알림은 그대로). 용도는 `USAGE_ASSISTANCE_NAVIGATION_GUIDANCE`.
- 도착 알림의 "확인"이나 스와이프 삭제 시 즉시, 그렇지 않으면 60초 뒤 서비스가 끝난다.
  끝난 뒤 남는 알림에는 동작 버튼이 없다.

## 권한·Play 정책

- `ACCESS_BACKGROUND_LOCATION`은 쓰지 않는다. 사용자가 화면에서 직접 시작하는
  위치 포그라운드 서비스라 "앱 사용 중" 권한으로 충분하다.
- `FOREGROUND_SERVICE_LOCATION` 권한과 서비스 타입 `location`을 선언했다.
  **Play Console의 앱 콘텐츠 > 포그라운드 서비스 권한 신고에 location 용도와 시연 영상이 필요하다.**
- `LocationListener`의 `onStatusChanged`·`onProviderEnabled/Disabled`를 명시 구현해
  API 29 이하에서 `AbstractMethodError`를 피한다.

## 에뮬레이터 테스트

샘플 경로: [`docs/testing/alighting-alarm-banwoldang-to-dongdaegu.gpx`](../testing/alighting-alarm-banwoldang-to-dongdaegu.gpx)
(반월당역 → 동대구역 직선 약 3.5km, 시속 40km, 5초 간격, 동대구역을 약 200m 지나서 끝).

1. 에뮬레이터 Extended controls(`…`) > Location > Routes(또는 Single points 탭의 Load GPS/KML)에서 GPX를 불러온다.
2. 앱에서 동대구역을 지나는 노선(예: 156, 413, 650)의 노선도 → 동대구역(동대구역 방향 정류장) → "여기서 내릴 때 알려주기" → 300m.
3. GPX 재생(속도 배율 2~4배 권장). 진행 알림의 남은 거리가 줄고, 300m 안에서 도착 알림·진동이 울려야 한다.
4. 로그: `adb logcat -s AlightingAlarmService AlightingAlarmChannel`

직선 경로라 중간 정류장을 지나지 않으므로 "N정거장 전" 표시는 실기기 탑승으로 확인한다.

## 함정

- 노선도 API(`getRouteStations`)는 좌표를 `0.0`으로 준다. 좌표는 반드시 로컬 DB에서 찾는다.
- 반월당 같은 큰 정류장은 방향별로 ID가 다르다. 시트의 정류장(노선 방향 기준)을 그대로 쓴다.
