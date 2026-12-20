# 릴리스 버전 관리

> 이 문서는 **현재 상태**를 서술한다. 변경 이력은 [devlog.md](../devlog.md)를 참조한다.
> 마지막 갱신: 2026-12-19

## 현재 버전

- 사용자 표시 버전(`versionName`): `1.0.4`
- 다음 업로드용 빌드 번호(`versionCode`): `75`
- Flutter 선언: `pubspec.yaml`의 `version: 1.0.4+75`

## 배포 상태

`1.0.4+65`는 Google Play 전체 출시와 실기기 검증이 완료됐다. 지도에서 홈 화면으로
정류장 도착 정보를 여는 흐름과 홈 정류장 즐겨찾기 별표가 정상 표시된다.

`1.0.4+68`은 Play Console 내부 테스트에 등록되어 있다. `1.0.4+69`(배터리 최적화
안내 홈 진입 차단 수정, 앱 품질·메모리 변경, 노선 지도 뒤로가기 버튼 수정, 홈
검색바 정렬 수정 포함)는 로컬에서 서명·검사만 마쳤고 Play Console에는 업로드하지
않았다. 지도 CDN 차단 및 SDK 초기화 수정이 포함된 다음 업로드 후보는
`1.0.4+71`이며, 실제
업로드와 트랙 이동은 Play Console에서 수동으로 진행한다 (이 저장소에는 업로드
자동화가 없다).

`1.0.4+71`은 2026-12-08 서명·난독화 AAB 생성과 번들 내부 버전 검증을 완료했다.
산출물은 `build/app/outputs/bundle/release/daegu-bus-1.0.4-71.aab`이며
59,116,263바이트다. 지도 CDN 허용 및 SDK 완료 콜백 수정, ProGuard mapping,
3개 ABI의 native debug symbols가 포함돼 있다. JAR 서명 무결성 검사는 종료 코드
0이었다. 이후 Play Console에 업로드됐다(사용자 확인, 2026-12-19). 이 빌드의 소스는
`release/1.0.4-71` 브랜치에 보존했다.

`1.0.4+72`는 71 소스에 대구시 버스 서버 인증서 교체(GlobalSign Root R46) 대응만
더한 핫픽스 후보다. 구형 Android(10 이하)에서 실시간 도착·노선 조회가 실패하는 문제를
고친다. 홈 도착 시간 자동 갱신과 이어폰 전용 TTS 안내 수정도 포함한다. main에 병합됐다(PR #6).

`1.0.4+72`는 2026-12-19 main(fd706aa)에서 서명·난독화 AAB를 생성했다(상태: `빌드됨`).
산출물은 `build/app/outputs/bundle/release/daegu-bus-1.0.4-72.aab`이며
59,157,687바이트다. 이후 Play Console 내부 테스트에 배포됐고(사용자 진행), S25 Ultra(Android 17)에서
Play 배포본을 검증했다(상태: `검증됨`, 내부 테스트 트랙).

`1.0.4+73`은 72에 노선 지도 실시간 버스 마커 복구와 정류장 DB 갱신(서버 기준, 5,303개,
`user_version` 5)을 더한 업로드 후보다. 기존 설치본의 정류장 DB는 앱 업데이트 뒤 첫 실행에서
번들 DB로 교체된다.

`1.0.4+73`은 2026-12-19 `fix/bus-marker-tm-db-coords`(631669c)에서 서명·난독화 AAB를 생성했다(상태: `빌드됨`).
산출물은 `build/app/outputs/bundle/release/daegu-bus-1.0.4-73.aab`이며 59,234,875바이트다.
이후 Play Console 내부 테스트에 업로드돼 S25 Ultra에 설치됐다(사용자 진행). 초정밀 버스가 빠져 있었다.

`1.0.4+74`는 73에 초정밀 버스·하차 알람·출퇴근 기능(`codex/android-quality-refactor`)을 병합한 업로드 후보다(상태: `빌드됨`).
산출물은 `build/app/outputs/bundle/release/daegu-bus-1.0.4-74.aab`이며 59,938,309바이트다.
위치 포그라운드 서비스가 새로 들어가 Play Console 포그라운드 서비스 권한 신고가 필요할 수 있다.
이후 Play Console 내부 테스트에 업로드돼 S25 Ultra에서 검증했다(상태: `검증됨`, 내부 테스트 트랙, 2026-12-20).

`1.0.4+75`는 74에 초정밀 스위치가 켜지지 않던 문제의 수정을 더한 업로드 후보다(상태: `빌드됨`).
산출물은 `build/app/outputs/bundle/release/daegu-bus-1.0.4-75.aab`이며 59,938,181바이트다.

릴리스 작업은 아래 상태를 순서대로 기록한다. **빌드 성공은 업로드나 배포 완료를 뜻하지
않는다.**

1. `준비`: `pubspec.yaml` 버전과 변경 범위를 정함
2. `빌드됨`: 서명된 AAB를 생성하고 분석·테스트를 통과함
3. `업로드됨`: Play Console이 번들을 수락함
4. `배포됨`: 내부 테스트 트랙에서 테스터가 설치할 수 있음
5. `검증됨`: Play 배포본을 실기기에 설치해 핵심 변경을 확인함

상태가 바뀌면 [devlog.md](../devlog.md)에 날짜·대상 `versionCode`·Console 결과를
append하고, 이 절을 현재 상태로 갱신한다.

## 규칙

- `build_release.ps1`은 별도 인자가 없으면 `pubspec.yaml`의 `version`을 읽어 AAB 또는
  APK의 `build-name`과 `build-number`로 전달한다.
- Google Play에 한 번 사용한 `versionCode`는 다시 사용할 수 없으며, 후속 업로드는
  이전 코드보다 큰 값을 사용한다.
- 표시 버전이 `1.0.3`에서 `1.0.4`로 바뀌더라도 내부 코드를 `1`로 초기화하지 않는다.
  `1.0.3+63` 다음 업로드는 `1.0.4+64`다.
- Play Console의 릴리스 이름은 앱 번들의 버전 값과 별개이므로 필요하면 `1.0.4 (1)`처럼
  관리용 이름을 사용할 수 있다.

## 빌드

- Play Store AAB: `.\build_release.ps1`
- 실기기용 APK: `.\build_release.ps1 -Apk`
