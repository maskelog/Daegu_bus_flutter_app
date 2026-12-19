시작하기 전에 `AGENTS.md` → `docs/index.md` → 작업과 관련된 `docs/topics/*.md`를 읽어라.

`docs/refactoring-plan.md`를 열어 `[ ]`(미완료) 작업 중 우선순위가 가장 높은 것 **하나만**
고른다. 이 세션에서는 그 작업 하나만 진행한다 (다른 작업으로 넘어가지 말 것).

`docs/refactoring-plan.md`의 "공통 원칙"과 선택한 작업 섹션의 "읽기 순서"·"단계"를
그대로 따른다. 특히:
- 리팩토링 커밋에 기능 변경·스타일 개선을 섞지 않는다. 고치고 싶은 게 보이면
  devlog 백로그에 적어두고 넘어간다.
- 코드를 옮길 때는 verbatim 이동 + 최소 치환만 한다. "이해한 대로 다시 쓰기" 금지.
- 미묘하게 다른 중복 코드는 통일하지 말고 각각의 시맨틱을 보존한다.
- private 요소는 저장소 전체 grep 참조 0건일 때만 삭제하고, 삭제 목록을 커밋
  메시지와 devlog에 명시한다.

각 단계 후 반드시 검증한다: Dart 변경은 `flutter analyze`(0건)와 `flutter test`,
Kotlin 변경은 `android/`에서 `.\gradlew.bat :app:compileDebugKotlin --console=plain -q`.
검증 실패 상태로 다음 단계로 넘어가지 않는다. 이관 완전성은 컴파일만 믿지 말고
계획서에 나온 기계적 대조(grep 목록 diff) 방식으로 확인한다.

커밋은 conventional commits(`refactor:`/`test:`/`docs:`)로 단계당 1개, docs는 별도
커밋으로 분리한다. 커밋 전 `git status`로 의도한 파일만 스테이징됐는지 확인하고
`git add -A`나 `git add .`는 쓰지 않는다 (이 저장소에는 릴리스 관련 미추적 파일이
상존한다).

막히면 추측으로 밀어붙이지 말고, 진행분까지 커밋한 뒤 막힌 지점과 이유를
`docs/devlog.md`에 기록하고 세션을 끝낸다.

완료했든 막혔든 세션이 끝나면: ① `docs/devlog.md`에 날짜별 엔트리 추가
② `docs/refactoring-plan.md`의 체크박스와 줄 수를 실측값으로 갱신
③ 관련 `docs/topics/*.md`를 현재 상태로 갱신.

**push는 하지 않는다.** 이 자동화는 로컬 커밋까지만 수행한다.
