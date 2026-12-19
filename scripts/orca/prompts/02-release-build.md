시작하기 전에 `AGENTS.md`, `docs/topics/release-versioning.md`,
`docs/topics/follow-up-status.md`를 읽어 현재 릴리스 상태(어느 versionCode까지
"배포됨"·"검증됨" 단계인지)를 파악한다.

`git log`로 마지막 릴리스 커밋 이후 병합된 변경사항을 확인한다. 사용자 표시
버전을 올려야 하는 특별한 이유(예: 새 기능 다수 누적)가 없다면 `versionName`은
유지하고 `versionCode`만 올린다. `pubspec.yaml`의 `version`을 갱신할 때:
- Google Play에 한 번 쓴 `versionCode`는 재사용 금지, 항상 이전 값보다 큰 값을 쓴다.
- 표시 버전이 바뀌어도 내부 코드를 1로 초기화하지 않는다.

`flutter analyze`와 `flutter test`를 통과시킨 뒤 `.\build_release.ps1`로 서명된
AAB를 빌드한다 (실기기 설치 검증용 APK가 필요하면 `-Apk`도 별도 실행).

빌드가 끝나면 산출물 경로·크기·SHA-256을 확인해 `docs/devlog.md`에 날짜,
대상 `versionCode`, 이 값들을 append한다. **"빌드됨"과 "배포됨"을 혼동하지 않는다**
— 이 자동화는 로컬 빌드·서명까지만 수행하며, Play Console 업로드·내부 테스트
배포·실기기 검증은 사용자가 수동으로 하고 그 결과를 devlog에 후속 기록한다.
`docs/topics/release-versioning.md`의 "현재 버전"·"배포 상태" 절과
`docs/topics/follow-up-status.md`를 이 세션에서 도달한 실제 상태로 갱신한다.

커밋은 `chore: bump version to X+Y and prep release` 형태로 1개, devlog/topics
갱신은 `docs:` 커밋으로 분리한다. **push는 하지 않는다.**
