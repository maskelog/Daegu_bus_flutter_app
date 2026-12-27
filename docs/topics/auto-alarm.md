# 자동 알람 (출퇴근 알람)

> 이 문서는 **현재 상태**를 서술한다. 변경 이력은 [devlog.md](../devlog.md)의 해당 날짜 참조.
> 마지막 갱신: 2026-07-28 (반복 회차 체인·중복 방지·stationId 보정 반영)

## 개요

요일·시각 기반으로 반복되는 버스 승차 알람. 공휴일 제외, 사용자 지정 예외 날짜(연차 등),
출근/퇴근 오디오 분기를 지원한다.

## 구성 요소

### Flutter (`lib/`)

- `models/auto_alarm.dart` — 알람 모델. `getNextAlarmTime({List<DateTime>? holidays})`가
  `excludeHolidays` 옵션에 따라 휴일을 건너뛰고 다음 알람 시각 계산
- `services/alarm_service.dart` — ChangeNotifier 코디네이터. CRUD 진입점·추적 제어·notifyListeners만 담당 (로드 주기: 2분 간격 스로틀)
- `services/alarm/` — 실질 로직 모듈:
  - `alarm_facade.dart` — state/cache/scheduler/engine 묶음의 진입점
  - `alarm_repository.dart` — SharedPreferences 영속화 (알람 로드·저장, 유효성 필터)
  - `alarm_event_handler.dart` — 네이티브→Flutter MethodChannel 이벤트 처리 (취소 동기화, 중복 이벤트 방지)
  - `auto_alarm_engine.dart` — 자동 알람 저장·직렬화
  - `auto_alarm_arrival_parser.dart` — 네이티브 도착 응답(String/List/Map) 정규화
  - `arrival_time_parser.dart` — "5분"/"곧 도착"/"운행종료" → 분 변환
  - `auto_alarm_validator.dart` — 자동 알람 JSON 필수 필드 검증
  - `station_id_resolver.dart` — 정류장 이름→stationId 하드코딩 fallback 매핑
  - `alarm_keys.dart` — 알람/캐시 키 표준 포맷 (반드시 이걸로만 키 생성)
  - `holiday_service.dart` — 한국 공휴일 조회 (싱글턴). 우선순위:
    메모리 → 영속 캐시(7일 TTL) → CDN(jsdelivr open-data, 성공 시 영속화) →
    만료 캐시 → 번들 에셋(assets/holidays/2024~2027.json) → 계산 fallback
    (양력 고정 + klc 음력 변환 설날·부처님오신날·추석 연휴 + 대체공휴일 규칙,
    테이블 1900~2049). 실패는 30분 백오프 후 재시도.
    **음력 변환은 반드시 klc(한국천문연 기준)** — 중국력 기반 변환기는 자오선
    차이로 하루 어긋나는 해가 있음(2027 설날). 정확성은 테스트에서 2025~2027
    확정 공휴일 전체와 대조 검증.
    **노동절·제헌절**은 [2026년부터 공휴일](https://www.mpm.go.kr/mpm/comm/newsPress/newsPressRelease/?cntId=4250&mode=view)이다.
    [2027년 월력요항](https://astro.kasi.re.kr/kor/life/post/calendarData?search_year=2027)의 5/3·7/19 대체공휴일은 번들에 포함되며 기존 날짜 캐시와 CDN에 누락되어도 보완한다.
  - `alarm_scheduler.dart`, `alarm_native_bridge.dart`, `alarm_state.dart`, `alarm_cache.dart`
- `services/settings_service.dart` — `customExcludeDates` (SharedPreferences 영구 저장)

### Android (`android/.../com/devground/daegubus/`)

- `utils/AutoAlarmScheduleCalculator.kt` — 네이티브 측 스케줄 계산
- `services/BusAlertAutoAlarmNotifier.kt` — 자동알람 알림
- `workers/` — WorkManager 기반 백그라운드 실행
- `receivers/` — 부팅/알람 브로드캐스트 수신

## 네이티브 스케줄링 계약 (2026-07-06 확립 — 어길 시 유령 알람·공휴일 오발화)

- **alarmId는 `AlarmKeys.autoAlarmNativeId(id)`로만 생성** (결정적 Java-style 해시).
  네이티브는 이 값을 `auto_alarm_store`에 저장해 재사용할 뿐, 절대 재계산하지 않는다.
  과거 Dart `String.hashCode`/`Math.abs(javaHash)` 혼용이 "삭제해도 계속 울리는" 유령
  알람의 원인이었고, 취소 시 legacy ID 2종도 함께 정리한다.
- **재부팅 재등록은 네이티브 prefs `auto_alarm_store` 기반** (MainActivity
  `scheduleNativeAlarm`이 기록, `cancelNativeAutoAlarm`이 제거, BootReceiver가 읽음).
  FlutterSharedPreferences의 StringList는 플러그인이 인코딩된 String으로 저장하므로
  Kotlin `getStringSet`으로 읽을 수 없다 — 옛 방식은 재부팅 재등록이 아예 동작하지 않았다.
- **추적 서비스의 포그라운드 유형은 `specialUse`만 쓴다.** Android 15+는 부팅(BOOT_COMPLETED)에서 이어진
  `dataSync` 시작을 막는다. 재등록된 알람이 `BusAlertService`를 시작하므로 `dataSync`를 다시 넣지 말 것.
  `BusAlertService`와 `StationTrackingService`는 `utils/TrackingForeground.kt`의 `startTrackingForeground()`로만 올린다.
- **공휴일 제외는 네이티브 경로에도 적용**: Flutter가 `excluded_dates` prefs 키(JSON,
  "yyyy-MM-dd")로 2개월치 제외 날짜를 내려두고, `excludeHolidays` 플래그가 인텐트
  extras로 왕복한다. `AutoAlarmScheduleCalculator.findNextTargetTime`이 해당 날짜를
  스킵한다(탐색 창 60일). 노동절·제헌절 및 2027년 두 확정 대체일은 앱이 오래
  실행되지 않아 목록이 낡았어도 등록·재부팅·발화 시 네이티브가 오프라인에서 확인한다.
- **알람 등록은 `AutoAlarmScheduleCalculator.scheduleExactAlarm`으로만**: Android
  12+(API 31+)에서는 사용자 승인형 `SCHEDULE_EXACT_ALARM`만 선언한다. 권한이
  허용되지 않은 경우 `setAndAllowWhileIdle`(부정확)로 저하해 알람 소실을 막는다.
  Play 정책 제한이 큰 `USE_EXACT_ALARM`은 선언하지 않으며 `setAlarmClock`을 직접
  부르지 말 것.
  권한 상태는 permission 채널의 `canScheduleExactAlarms`로 조회
  (`PermissionService.canScheduleExactAlarms()`), 설정 화면 알람 섹션의
  `_ExactAlarmTile`이 회수 상태를 안내하고 시스템 권한 화면으로 유도한다.
- 예약 실패 시 별도 "백업 알람"은 없다 — 네이티브가 이미 5분 전(trackingStartTime)에
  발화하므로 중복이다. 실패는 TTS 안내만 한다(`_notifySchedulingFailure`).
- 사전 추적이 발화하면 다음 반복 회차는 `targetAlarmTime` 이후를 기준으로 계산한다.
  현재 시각만 기준으로 계산하면 아직 미래인 오늘 본 시각을 같은 회차로 다시 선택해
  3~5초 간격 재발화 루프가 생기므로, `findNextTargetTimeAfterOccurrence`를 사용한다.
- **발화 시점 공휴일 게이트**(`HolidayGate`): 스케줄 등록 후 지정된 임시공휴일 대응.
  1단계 — AlarmReceiver가 저장된 excluded_dates를 실제 예약일 기준으로 동기 확인, 해당하면 추적 생략 +
  다음 알람만 체인. 2단계 — BusAlertService가 FGS 시작 후 CDN을 신선 조회(3초
  타임아웃)해서 실제 예약일이 공휴일로 확인되면 자동알람 중단. 조회 실패는
  이미 알려진 제외일 이외의 알람을 막지 않는다.

## 동작 규칙

- 알람 계산 전에 **현재 달 + 다음 달(2개월치)** 공휴일을 로드해서 `getNextAlarmTime(holidays:)`에 전달
- `customExcludeDates`는 공휴일 리스트에 결합되어 동일하게 스킵 처리됨 (설정 화면에서 캘린더 피커로 관리)
- 출근 알람(`isCommuteAlarm == true`): TTS 스피커 강제. 퇴근 알람: 이어폰 전용 —
  상세는 [tts-audio.md](tts-audio.md)
- 알림 소리는 편집 화면에서 넷 중 하나를 고른다.
  - 음성 안내: `useTTS=true, silent=false`
  - 알람음: `useTTS=false, silent=false`. 추적 시작 시 알람음을 최대 60초 반복 재생한다(퇴근 알람은 이어폰 연결 시에만).
    도착 음성은 전역 음성 설정을 따르므로 알람음을 골라도 도착 때 음성이 나올 수 있다.
  - 무음: `useTTS=false, silent=true`. 음성, 시작 알람음, 도착 임박 진동을 모두 내지 않고 알림만 갱신한다.
  - 진동: `useTTS=false, silent=true, vibrate=true`. 소리 없이 추적 시작 때 짧게 두 번, 도착 임박 때 길게 세 번씩 세 묶음(약 10초) 진동한다.
    "추적 중지"를 누르면 울리던 진동도 바로 멈춘다.
    도착 진동은 버스 한 대당 한 번이며 5분 이상으로 늘어나면 다음 버스로 본다. 알람마다 직접 고른 값이라 전역 진동 설정과 무관하다.
- `silent`나 `vibrate`가 없는 예전 저장 데이터는 `false`로 읽는다. 값은 예약 인텐트, `auto_alarm_store`(재부팅 재등록),
  다음 회차 인텐트, `TrackingInfo`까지 둘 다 전달돼야 한다. 한 곳이라도 빠지면 무음 알람이 소리를 낸다.
- 무음 알람을 추적하는 중에 같은 노선의 승차 알람을 직접 켜면 `silent`와 `vibrate`가 풀린다.
- 알람 저장은 SharedPreferences 기반, 수동 중지 플래그 별도 관리
- 저장된 알람의 `isActive=false`는 모든 복원·새로고침 경로에서 예약 차단 조건이다.
  `AlarmService.loadAutoAlarms()`는 비활성 알람을 활성 목록이나 스케줄러에 넣지 않고,
  남아 있을 수 있는 현행·레거시 네이티브 예약과 재부팅 재등록 저장소 항목을 정리한다.
- 자동알람은 설정 시각 5분 전부터 추적할 수 있지만, ETA가 바뀌었다는 이유만으로 사전
  진동하지 않는다. `NotificationHandler`는 남은 정거장 1~2개 또는 3분 이내(`곧 도착`
  포함)일 때만 ETA 변경 진동을 허용한다. 수동 승차 알람의 ETA 변경 진동은 유지한다.
  `remainingStops="0"`은 정보 없음 placeholder이므로 임박으로 판정하지 않는다.
  "기점출발예정" 버스는 정류장이 기점과 가까우면 남은 정류장이 1~2개로 오므로 임박에서 제외한다.
- 추적 알림의 제목·본문·상태칩은 `LiveUpdateText`가 만든다. 남은 시간이 음수면 모름이며 0분("곧 도착")과
  섞지 않는다. 첫 조회 전에는 "도착 정보 확인 중", 조회했는데 버스가 없으면 "도착 정보 없음",
  기점 대기 버스는 "출발 예정"이다. 급행·직행은 한 정류장 전에도 10분 넘게 남을 수 있어, 5분 이상이면
  "곧 도착" 대신 남은 시간을 보여주고 진동 알람의 도착 진동도 아직 울리지 않는다.
- 같은 노선의 자동알람이 이미 pending 또는 active이면 동기 진입 단계에서 중복을
  거부한다. pending은 추적이 `activeTrackings`에 등록되면 바로 지운다. 남아 있으면 "추적 중지" 뒤 앱이
  살아 있는 동안 같은 노선의 다음 알람이 무시되고 포그라운드 시작 시간 초과로 앱이 종료된다. 활성 상태인 같은 노선 요청은 경과 시간으로 새 회차를 추정하지 않는다.
  정상 다음 회차 전에는 기존 추적이 설정된 타임아웃으로 종료되어야 한다.
- 앱은 목록을 새로 고칠 때마다 자동알람을 다시 예약하고, 알람 5분 전부터는 그 예약이 3초 뒤에 울린다.
  이미 추적을 시작한 회차는 `StartedOccurrenceStore`로 걸러 다음 회차로 예약한다. 거르지 않으면 "추적 중지"를
  눌러도 같은 알람이 되살아난다. 알람을 고치거나 껐다 켜면 예약 취소와 함께 이 기록도 지운다.
- `BusAlertService`가 요청을 추적 없이 끝내는 경로(중지 직후 시작 거부, 중지 명령, 모르는 명령)는 반드시
  `acknowledgeForegroundStart()`를 부른다. `startForegroundService()`로 받은 요청에 `startForeground()`를 부르지 않으면
  시스템이 앱을 강제 종료한다.
- 자동알람 진입 시 stationId가 `7`로 시작하는 10자리 숫자 형식이 아니면
  `wincId`/노선 정류장 목록/bsId fallback 순으로 보정한 뒤, 유효한 결과일 때만
  실시간 추적을 시작한다.

## devlog 참조

2026-02-20 (TTS/진동 분기, 공휴일 CRUD 연동, 커스텀 예외 날짜). 최근 재예약 버그 수정은
git 이력 참조 (`bd589ad Fix auto alarm rescheduling`).
