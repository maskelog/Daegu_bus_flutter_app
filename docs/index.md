# docs 색인

프로젝트 지식의 진입점. 질문에 답하거나 작업을 시작하기 전에 여기서 관련 문서를 찾을 것.

## 주제별 문서 (현재 상태 — 작업 후 갱신 대상)

| 문서 | 내용 |
|---|---|
| [topics/live-update-notification.md](topics/live-update-notification.md) | Android 16 Live Update / Samsung Now Bar 알림 — 현행 아키텍처, 작동 조건, 함정, 폐기된 접근 |
| [topics/auto-alarm.md](topics/auto-alarm.md) | 출퇴근 자동 알람 — 공휴일 제외, 커스텀 예외 날짜, 모듈 구성 |
| [topics/tts-audio.md](topics/tts-audio.md) | TTS·오디오 출력 정책 — 출근(스피커)/퇴근(이어폰) 분기 |
| [topics/method-channels.md](topics/method-channels.md) | Flutter ↔ 네이티브 메서드 채널 — 채널 6개, channels/ 핸들러 구조, 함정 |
| [topics/bus-detail-ui.md](topics/bus-detail-ui.md) | 버스 상세 모달 — 노선도 진입, 즐겨찾기·승차 알람 액션 |
| [topics/home-favorite-bus.md](topics/home-favorite-bus.md) | 홈 즐겨찾기 버스 카드 — 브랜드 색상 기반 노선 칩 |
| [topics/station-ui.md](topics/station-ui.md) | 정류장 번호 배지 — 다크모드 대비가 높은 테마 대응 칩 |
| [topics/edge-to-edge.md](topics/edge-to-edge.md) | Android 15/16 edge-to-edge — 현행 설정, 인셋 처리, Play 지원 중단 API 경고 |
| [topics/follow-up-status.md](topics/follow-up-status.md) | 현재 후속 확인 항목 — 배포·실기기·SDK 도구 검증 대기 상태 |
| [topics/map-station-home-flow.md](topics/map-station-home-flow.md) | 지도 정류장 선택 → 홈 전환 — 임베드/푸시 화면의 결과 전달 흐름 |
| [topics/route-branding.md](topics/route-branding.md) | 노선 배지 색상 — 직행/급행/순환/간선/지선/출근맞춤/군위/투어/DRT 팔레트 |
| [topics/release-versioning.md](topics/release-versioning.md) | 릴리스 버전 관리 — versionName/versionCode 증가 규칙과 현행 버전 |
| [topics/build-quality.md](topics/build-quality.md) | 빌드 품질·CI·의존성 — 현행 검증 게이트, 재현 가능한 체크아웃, 정책 민감 권한 |
| [topics/app-quality-memory-migration.md](topics/app-quality-memory-migration.md) | Google Play 2027 앱 품질 기준 — 메모리, DEX 최적화, 안전한 기기 이전의 현행 대응 |
| [topics/alighting-alarm.md](topics/alighting-alarm.md) | 하차 알람 — 노선도에서 내릴 정류장 선택, 위치 포그라운드 서비스, 판정 규칙, 에뮬레이터 GPX 테스트 |
| [topics/commute-trip.md](topics/commute-trip.md) | 출퇴근 즐겨찾기와 출발·도착으로 찾기 — 근처 정류장 묶음, 공통 노선·방향 판정, 홈 카드 |
| [topics/route-favorites.md](topics/route-favorites.md) | 노선 즐겨찾기와 방향별 노선도 — 가까운 정류장, 방향·순번 규칙, 노선 정류장 좌표 |
| [topics/precision-bus.md](topics/precision-bus.md) | 대구 정류장·선택 노선의 Accubus 직결 위치, 갱신 제한 및 별도 623/전국 경로 |

## 시간순 로그

- [devlog.md](devlog.md) — append-only 개발 일지. "언제 무엇을 왜 했나"의 기록.
  폐기된 접근에는 `⚠️ 폐기됨` 표시가 있으니 플래그 없이 인용하지 말 것.

## 계획 문서

- [refactoring-plan.md](refactoring-plan.md) — 리팩토링 백로그 실행 계획서.
  세션 단위 작업 지시서 (실행 에이전트용). 작업 완료 시 체크박스·실측값 갱신할 것.

## 워크플로

1. 작업 완료 → `devlog.md`에 날짜별 엔트리 추가 (append)
2. 관련 `topics/*.md`를 현재 상태에 맞게 **수정** (이력 나열이 아니라 현재형 서술 유지)
3. 기존 topic 문서와 모순되는 변경이면 옛 서술을 지우고, 필요 시 "폐기된 접근"에 한 줄 남김
4. 새 주제가 생기면 `topics/`에 문서를 만들고 이 색인에 등록

## 미정리 문서 (루트)

아래 루트 문서들은 이 색인 체계 이전의 산출물로, topic 문서로 흡수하거나 폐기 판정 필요:
`BUS_INFO_ISSUE_FIX.md`, `LIVE_UPDATE_INTEGRATION.md`, `MATERIAL3_EXPRESSIVE_COMPLETE.md`,
`MATERIAL3_EXPRESSIVE_UPGRADE.md`, `OPTIMIZATION_SUMMARY.md`, `plan.md`, `PLAY_STORE_COMPLIANCE.md`
(`Requirements.md`, `README.md`는 유지)
