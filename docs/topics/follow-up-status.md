# 현재 후속 확인 항목

> 이 문서는 **아직 완료되지 않은 검증과 운영 후속 조치**만 모은다. 완료 이력은
> [devlog.md](../devlog.md), 코드 구조 개선 작업은
> [refactoring-plan.md](../refactoring-plan.md)를 참조한다.
>
> 마지막 갱신: 2026-12-19


## 우선순위 높음: 하차 알람 빌드·실기기 확인과 Play 신고

- 현재 상태: 하차 알람(`AlightingAlarmService`, `foregroundServiceType="location"`)을
  `feature/alight-alarm` 브랜치에 추가했다. 판정 로직 JVM 테스트 9개는 통과했지만,
  작업 환경에 Flutter/Android SDK가 없어 `flutter analyze`, `flutter test`,
  `./gradlew :app:compileDebugKotlin`은 아직 실행하지 않았다.
- 완료 기준: (1) 위 세 명령 통과, (2) 에뮬레이터에서 샘플 GPX로 도착 알림·진동 확인,
  (3) 실제 버스 탑승으로 "N정거장 전" 갱신과 "다음 정류장" 안내 확인,
  (4) Play Console 앱 콘텐츠 > 포그라운드 서비스 권한에 location 용도·시연 영상 신고.

## 우선순위 높음: Android 16 Live Update 회귀 수정 실기기 확인

- 현재 상태: 수동 추적과 자동알람 경로에 재도입돼 있던 네이티브
  `Notification.Builder`/`Notification.ProgressStyle`, Reflection, 수동 promoted 플래그
  조작을 제거하고 2026-02-16의 `NotificationCompat` 직접 호출 구조로 통일했다.
  소스 회귀 테스트와 Kotlin 컴파일은 통과했다. 이 변경을 포함한 릴리스 APK를
  Galaxy Note10+(Android 12/API 31, One UI 4.1)에 설치해 수동 추적 알림의
  도착 정보 갱신, 펼친 알림의 `추적 중지` 액션, foreground 서비스 정리를 확인했다.
  2026-09-01 Galaxy S25 Ultra(Android 17/API 37, One UI 9)에서 수동 추적 알림의
  `hasPromotableCharacteristics()`와 `canPostPromotedNotifications()`가 모두 true임을
  logcat으로 확인했고, 개발자 옵션 "모든 앱의 실시간 정보 보기"를 켠 상태에서
  실제 Now Bar 파란 칩(`🚌 N개소전`) 노출까지 확인했다(devlog 2026-09-01 참조).
- 남은 문제: 이 개발자 옵션 없이(일반 사용자 기기) 실제로 Now Bar가 노출되는지는
  검증하지 못했다 — 삼성이 앱을 화이트리스트에 등록해야 하는지, 자동으로 열리는지
  불명확하다. 또한 SystemUI가 `android.progressSegments`를 읽을 때
  `ClassCastException`(ArrayList를 Parcelable[]로 캐스팅 실패, androidx.core:1.17.0
  직렬화 이슈로 추정)을 반복 발생시키는 것을 확인했다 — 승격 자체는 막지 않았지만
  원인 규명과 수정은 남아 있다. 자동알람 경로의 Now Bar 승격은 아직 별도 검증하지
  않았다.
- 완료 기준: (1) 개발자 옵션을 켜지 않은 일반 기기 또는 Play 공개 테스트 사용자
  피드백으로 실제 Now Bar 노출 여부를 확인하고, (2) `progressSegments`
  `ClassCastException`의 원인을 규명해 수정하거나 영향 없음을 확인하고,
  (3) 자동알람 경로에서도 동일하게 Now Bar 승격을 확인한다.

## 우선순위 중간: 자동알람 수정 실기기 재검증

- 현재 상태: 자동알람 시작(foreground 5초 제한 내 기동, TTS 분기 진입)과
  도착임박 TTS 트리거, 추적 중지는 2026-07-28에 실기기로 확인했다(devlog
  2026-07-28 (7차) 참조). 이후 발견된 3~5초 중복 발화와 60~62초 재시작은
  `AlarmReceiver`가 사전 추적 직후 오늘 회차를 다시 체인하고,
  `BusAlertService`가 60초 지난 중복을 새 알람으로 오인한 결합 버그로
  코드에서 확인·수정했다. 다음 회차 계산, pending/active 중복 방지,
  타임아웃 경계, stationId 형식 판정은 JVM 단위 테스트로 검증했다. 2026-08-04
  데이터 보존 업데이트 뒤에도 기존 17:35 알람의 활성 상태와 17:30
  `RTC_WAKEUP` 예약이 유지되는 것은 확인했지만, 예약 시각의 실제 기동은 기다리지 않았다.
- 완료 기준: 수정 빌드를 실기기에 설치한 뒤 트리거가 임박한 자동알람으로
  (1) 본 시각 전 3~5초 재발화가 없는지, (2) 설정 타임아웃 후 서비스·알림이
  정리되는지 확인한다. stationId 보정은 형식이 잘못된 실제 정류장 데이터를
  특정할 수 있을 때 로그의 `stationId 보정 후 추적 시작`까지 확인한다.

## 우선순위 높음: 지도 수정 1.0.4+71 Play 업로드 및 회귀 확인

- 현재 상태: Kakao CDN 요청 차단과 SDK 초기화를 수정한 서명·난독화 AAB
  `1.0.4+71`을 생성하고 버전·서명·수정 포함 여부를 확인했다. 기존 설치본과
  로컬 서명이 달라, 별도 패키지의 릴리스 APK로 Galaxy S25 Ultra에서 지도 타일과
  주변 정류장 마커를 확인했다. `1.0.4+71`의 Play 업로드는 아직 수행하지 않았다.
- 완료 기준: Play Console이 `versionCode 71`을 수락하고 원하는 트랙에 배포한 뒤,
  **Play 배포본**에서 지도 진입·주변 정류장 표시를 재확인한다. sideload 검증과
  Play 배포본 검증은 별개로 취급한다.

## 우선순위 중간: Android SDK 도구 경고 해소

- 현재 상태: 2026-07-15 AAB 빌드에서 Android Studio와 command-line tools 사이의
  SDK XML 버전 불일치 경고가 1건 발생했고, 2026-07-29 디버그 APK 빌드에서도
  SDK XML 3/4 불일치 경고가 재현됐다. 2026-08-04 `build_release.ps1 -Apk`에서도
  같은 경고가 재현됐으며 세 빌드 모두 성공했다.
- 완료 기준: 두 도구의 SDK 구성 버전을 정렬하고 다음 `build_release.ps1` 실행에서
  같은 경고가 재발하지 않는지 확인한다.

## 우선순위 중간: Play 메모리 품질 지표 기준선 수집

- 현재 상태: 홈 시작 시 숨은 WebView 생성을 제거하고 지도 런타임 캐시 상한과
  background/메모리 압박 정리를 적용했다. 소스 회귀 테스트와 로컬 빌드 게이트는
  메모리 실측을 대신하지 않는다.
- 완료 기준: 같은 릴리스 후보로 저RAM/중RAM 기기에서 홈, 지도 foreground, 지도에서
  홈으로 복귀, 앱 background/cached 상태의 `dumpsys meminfo` 기준선을 기록한다.
  Play Console Android vitals에서 Anonymous RSS + Swap, Bitmap memory, OOM 필터와
  새 AAB의 DEX optimization coverage가 기준을 만족하는지 확인한다.

## 우선순위 높음: Android lint 게이트 복구

- 현재 상태: 2026-12-11 `MissingPermission` 3건(`NotificationHandler.kt` 2건,
  `StationTrackingService.kt` 1건)은 `notify()`를 `SecurityException` 처리로 감싸 고쳤다
  (`feature/alight-alarm`, CI 결과로 확인 예정). 개발자 로컬 `android/local.properties`의
  `PropertyEscape` 2건은 남아 있다. 2026-08-29 기록: 위 5건으로 `:app:lintDebug`가 실패했다. 같은 실행의
  `:app:testDebugUnitTest`는 성공했고, 앱 품질 최적화 변경 파일에서 새 lint 오류는
  나오지 않았다.
- 완료 기준: 알림 권한 거부/SecurityException 경로를 동작 테스트로 고정해 3개 호출을
  안전하게 처리하고, 로컬 SDK 경로 표기를 Gradle properties 문법에 맞춘 뒤
  `:app:testDebugUnitTest :app:lintDebug`가 종료 코드 0으로 완료돼야 한다.

## 관리 원칙

- 과거 devlog의 `아직 검증하지 않음` 표기는 그 뒤의 전체 검증이 해당 변경을 포함했는지
  불명확할 수 있다. 새 작업에서는 검증 명령뿐 아니라 검증한 범위와 대상 빌드도 함께
  기록한다.
- 항목이 완료되면 이 문서에서 제거하고, 완료 사실과 증거를 devlog에 append한다.
- 코드 분리·테스트 보강처럼 계획된 개발 작업은 이 문서에 중복하지 않고
  `refactoring-plan.md`의 체크박스로 관리한다.
