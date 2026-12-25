# 하차 알람 (내릴 정류장 도착 알림)

> 이 문서는 **현재 상태**를 서술한다. 변경 이력은 [devlog.md](../devlog.md)를 참조한다.
> 마지막 갱신: 2026-12-25

## 개요

버스를 탄 사용자가 내릴 정류장을 고르면, GPS 위치가 그 정류장 반경(200/300/500m)
안에 들어올 때 진동·알림·TTS(선택 시 알람음)로 알려준다. 버스 실시간 위치 API 대신
**휴대폰 GPS**를 쓴다. 사용자가 어느 차량에 탔는지 몰라도 되고, 버스 위치 갱신 지연이 없기 때문이다.

## 진입 경로

두 곳에서 켤 수 있다. 둘 다 같은 다이얼로그(알림 거리, 알람음)를 거친다.

- 노선도 화면(`RouteMapScreen`)의 정류장 목록에서 각 줄 오른쪽의 **알림 버튼**(`lib/widgets/route_station_row.dart`).
  켜진 정류장은 버튼이 채워지고 순번 원이 강조되며 "내릴 곳" 태그가 붙는다. 같은 버튼을 다시 누르면 끈다.
  줄의 나머지 부분을 누르면 기존처럼 도착 예정 시트가 열린다. 버튼은 줄과 따로 접근성 초점을 받는다
  (`Semantics(container: true)`, "OO에서 내릴 때 알려주기"/"OO 하차 알람 끄기").
- 정류장 탭 → 도착 예정 시트의 **"여기서 내릴 때 알려주기"**.

목록에서 켜면 위에 진행 카드가 끼어들므로, 목록 중간을 보고 있었다면 카드 높이만큼 스크롤을 보정해
누른 줄이 제자리에 있게 한다(`_setAlightingStatus`). 끌 때도 같다.
켜진 동안 노선도 상단에 **진행 카드**(`lib/widgets/alighting_progress_card.dart`)가 뜬다.
하차 정류장 포함 마지막 4정거장을 가로 노선으로 그리고, 가장 가까운 정류장에 버스 아이콘과
"내 위치" 말풍선, 아래에 "2정거장 전 · 1.2km" 같은 안내를 보여 준다. 도착 알림이 울리면
어두운 "곧 하차해주세요" 안내로 바뀐다(알림 제목도 같은 문구). 화면은 3초마다
`getAlightingAlarmStatus`(stopNames, distanceMeters, remainingStops, arrived)로 갱신한다.
끄는 방법은 목록의 채워진 알림 버튼, 카드의 "알람 끄기", 시작 스낵바의 "끄기",
같은 정류장 시트의 **"하차 알람 끄기"**, 진행 알림의 "알람 끄기" 액션이다.
다이얼로그는 정류장 이름 카드, 거리 세그먼트(선택에 따라 안내 문구가 바뀜), 알람음 스위치로 구성된다.
iOS 등 Android가 아니면 시작 버튼을 보이지 않는다(`AlightingAlarmService.isSupported`). 목록에서는 알림 버튼 대신 화살표가 보인다.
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

- 높은 중요도 채널(`alighting_alert_v2`) 알림 + 긴 진동 패턴(0.9초×5) + TTS 2회(12초 간격).
  채널 진동은 꺼 두고 서비스가 직접 진동한다. 채널 진동이 켜져 있으면 알림 진동이
  서비스 진동을 0.7초 만에 덮어써 끊는다(`cancelled_superseded`). 예전 `alighting_alert` 채널은 지운다.
- 알람음은 다이얼로그에서 켠 경우만 `BusAlertAlarmSoundPlayer`로 재생한다(60초 자동 정지).
- TTS는 기존 출력 정책을 따른다: 설정의 "음성 안내 사용"(`flutter.use_tts`)이 꺼져 있거나,
  출력 모드(`flutter.speaker_mode`, 없으면 `AppSettings.speaker_mode`)가 이어폰 전용이고 이어폰이
  없으면 말하지 않는다(진동·알림은 그대로). 용도는 `USAGE_ASSISTANCE_NAVIGATION_GUIDANCE`.
- 도착 알림의 "확인"이나 스와이프 삭제 시 즉시, 그렇지 않으면 60초 뒤 서비스가 끝난다.
  끝난 뒤 남는 알림에는 동작 버튼이 없다.

## 권한·Play 정책

- `ACCESS_BACKGROUND_LOCATION`은 쓰지 않는다. 사용자가 화면에서 직접 시작하는
  위치 포그라운드 서비스라 "앱 사용 중" 권한으로 충분하다.
- `FOREGROUND_SERVICE_LOCATION` 권한과 서비스 타입 `location`을 선언했다.
  Play Console 포그라운드 서비스 권한 선언은 2026-12-25에 **내비게이션** 용도와 시연 영상으로 냈다.
- **지오펜싱 용도로 신고하지 않는다.** Google이 2027-01-27부터 지오펜싱을 포그라운드 서비스 허용 용도에서 뺀다.
  이 기능은 가는 동안 남은 정류장과 거리를 계속 안내하지만 반경 안에서 울리므로, 심사에서 지오펜싱으로 보면 Geofence API로 바꿔야 할 수 있다.
- `ACCESS_FINE_LOCATION` 선언(기한 2027-01)도 주변 검색·내비게이션 용도로 냈다. targetSdk를 37로 올리면 한 번만 쓰는 위치는 위치 버튼이 필수다.
- `LocationListener`의 `onStatusChanged`·`onProviderEnabled/Disabled`를 명시 구현해
  API 29 이하에서 `AbstractMethodError`를 피한다.

## 에뮬레이터 테스트

샘플 경로: [`docs/testing/alighting-alarm-banwoldang-to-dongdaegu.gpx`](../testing/alighting-alarm-banwoldang-to-dongdaegu.gpx)
(반월당역 → 동대구역 직선 약 3.5km, 시속 40km, 5초 간격, 동대구역을 약 200m 지나서 끝).

1. 에뮬레이터 Extended controls(`…`) > Location > Routes(또는 Single points 탭의 Load GPS/KML)에서 GPX를 불러온다.
2. 앱에서 동대구역을 지나는 노선(예: 156, 413, 650)의 노선도 → 동대구역(동대구역 방향 정류장) → "여기서 내릴 때 알려주기" → 300m.
   156번 "동대구역복합환승센터앞"(7011004000)으로도 시험할 수 있지만, 이 경로에서 가장 가까울 때 약 291m라
   300m·500m에서만 울리고 200m에서는 울리지 않는다.
3. GPX 재생(속도 배율 2~4배 권장). 진행 알림의 남은 거리가 줄고, 300m 안에서 도착 알림·진동이 울려야 한다.
4. 로그: `adb logcat -s AlightingAlarmService AlightingAlarmChannel`
5. 에뮬레이터의 기본 출력 모드는 "이어폰 전용"이라 TTS가 생략된다. 설정 > 음성 안내 > 출력 모드를 "스피커 전용"으로 바꾼다.
   재생 여부는 `adb shell dumpsys audio`의 `com.google.android.tts` / `USAGE_ASSISTANCE_NAVIGATION_GUIDANCE` 항목,
   진동은 `adb shell dumpsys vibrator_manager`의 `finished`/`cancelled_superseded`로 확인한다.

직선 경로라 중간 정류장을 지나지 않으므로 "N정거장 전" 표시는 실기기 탑승으로 확인한다.

## 함정

- 노선도 API(`getRouteStations`)는 좌표를 `0.0`으로 준다. 좌표는 반드시 로컬 DB에서 찾는다.
- 반월당 같은 큰 정류장은 방향별로 ID가 다르다. 시트의 정류장(노선 방향 기준)을 그대로 쓴다.
- Flutter 3.47부터 `action`이 있는 `SnackBar`는 기본으로 사라지지 않는다(`persist`). 시작 스낵바는
  `persist: false`, 6초로 지정해 노선도 하단을 가리지 않게 한다.
