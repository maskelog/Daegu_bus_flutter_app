이 워크스페이스에는 스테이징되지 않은 변경사항이 이미 있다. 새로 작업을 시작하지
말고, `git status`와 `git diff`로 기존 변경사항부터 파악한다.

대상 파일: `lib/screens/map_screen.dart`(지도 정류장 액션 카드 정리),
`android/app/src/main/kotlin/com/devground/daegubus/MainActivity.kt`와
`android/app/build.gradle`(edge-to-edge / Material 의존성 정리),
`docs/devlog.md`·`docs/index.md`·`docs/topics/map-station-home-flow.md`(문서),
`pubspec.yaml`(버전), 신규 `test/edge_to_edge_config_test.dart`·
`test/map_station_action_card_test.dart`, 신규 `docs/topics/edge-to-edge.md`·
`docs/topics/follow-up-status.md`·`docs/topics/release-versioning.md`.

각 diff가 의도한 변경(지도 CTA 정리, edge-to-edge 대응)에 해당하는지 검토하고,
관련 없는 디버그 코드나 흔적이 섞여 있지 않은지 확인한다. `docs/devlog.md`에 이미
적힌 엔트리가 실제 diff 내용과 일치하는지 대조하고, 다르면 devlog 쪽을 실제
코드에 맞게 보정한다.

검증: `flutter analyze`(0건), `flutter test`(전체 통과), Kotlin/gradle 변경이
있으므로 `android/`에서 `.\gradlew.bat :app:compileDebugKotlin --console=plain -q`.

전부 통과하면 논리적 단위로 나눠 conventional commits로 커밋한다 (예: 코드 변경과
문서 변경을 분리, edge-to-edge 관련과 지도 UI 관련을 분리). `git add`는 파일을
명시적으로 나열하고 `git add -A`/`git add .`는 쓰지 않는다 — 이 저장소에는
릴리스 관련 미추적 파일이 상존하므로 의도치 않은 파일이 섞이기 쉽다.

애매한 부분(예: 어떤 diff가 어느 커밋에 속하는지 판단이 안 서는 경우)이 있으면
추측으로 커밋하지 말고 있는 그대로 남겨두고 devlog에 상황을 기록한 뒤 끝낸다.

**push는 하지 않는다.**
