#!/usr/bin/env bash
# daegu_bus_app용 Orca 자동화 설정.
#
# 사전 조건: Orca 앱이 실행 중이어야 한다 (`orca status`로 runtime.reachable 확인).
# repoId는 `orca repo list --json`으로 확인한 이 저장소의 실제 id다.
#
# 사용법:
#   ./scripts/orca/setup_automations.sh setup        # 3개의 예약 자동화를 '비활성' 상태로 생성
#   ./scripts/orca/setup_automations.sh finish-wip    # 지금 이 워크트리의 미커밋 변경을 마무리하는 1회성 세션 시작
#
# 생성된 자동화는 기본적으로 --disabled 상태다. `orca automations list --json`으로 id를
# 확인한 뒤 Orca 앱이나 `orca automations edit --id <id> --enabled`로 켤 것 — 자동으로
# 커밋을 만드는 예약 작업이므로 프롬프트 내용을 먼저 검토하고 켜는 것을 권장한다.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

REPO_ID="36933b5c-269a-406e-a2aa-2d94478b4eeb"  # orca repo list --json 기준 daegu_bus_app
PROVIDER="${ORCA_PROVIDER:-claude}"              # claude | codex | gemini (orca automations create --help 참조)
TIMEZONE="Asia/Seoul"

cmd_setup() {
  echo "== 1) 리팩토링 세션 (매주 월요일 09:00, 미완료 작업이 있을 때만 실행) =="
  orca automations create \
    --name "daegu_bus_app: 리팩토링 세션" \
    --trigger weekly --day 1 --time "$TIME_REFACTOR" --timezone "$TIMEZONE" \
    --precheck "grep -q '^- \[ \]' docs/refactoring-plan.md" \
    --prompt "$(cat prompts/01-refactor-session.md)" \
    --provider "$PROVIDER" \
    --repo "id:$REPO_ID" \
    --disabled --json

  echo "== 2) 릴리스 빌드 준비 (스케줄은 걸어두되 기본 비활성 — 릴리스 시점은 사람이 판단) =="
  orca automations create \
    --name "daegu_bus_app: 릴리스 빌드 준비" \
    --trigger weekly --day 4 --time "$TIME_RELEASE" --timezone "$TIMEZONE" \
    --prompt "$(cat prompts/02-release-build.md)" \
    --provider "$PROVIDER" \
    --repo "id:$REPO_ID" \
    --disabled --json

  echo "== 3) devlog/topics 동기화 점검 (매주 금요일 18:00) =="
  orca automations create \
    --name "daegu_bus_app: 문서 동기화 점검" \
    --trigger weekly --day 5 --time "$TIME_DOCS" --timezone "$TIMEZONE" \
    --prompt "$(cat prompts/04-docs-sync.md)" \
    --provider "$PROVIDER" \
    --repo "id:$REPO_ID" \
    --disabled --json

  echo
  echo "생성된 자동화 확인: orca automations list --json"
  echo "켜기: orca automations edit --id <id> --enabled"
}

# 지도 화면 WIP 마무리는 반복 자동화가 아니라 지금 이 워크트리의 기존 미커밋
# 변경사항을 다루는 1회성 작업이라 automations 대신 현재 워크트리에 바로
# 에이전트 터미널을 띄워 프롬프트를 전달한다.
cmd_finish_wip() {
  local prompt handle
  prompt="$(cat prompts/03-finish-map-wip.md)"
  handle=$(orca terminal create --worktree active --command "$PROVIDER" --focus --json \
    | jq -r '.result.terminal.handle')
  if [[ -z "$handle" || "$handle" == "null" ]]; then
    echo "터미널 handle을 얻지 못했다. 'orca terminal list --json'으로 직접 확인할 것." >&2
    exit 1
  fi
  orca terminal send --terminal "$handle" --text "$prompt" --enter --json
  echo "터미널 $handle 에서 세션을 시작했다. 'orca terminal read --terminal $handle'로 진행상황 확인."
}

TIME_REFACTOR="09:00"
TIME_RELEASE="09:00"
TIME_DOCS="18:00"

case "${1:-}" in
  setup) cmd_setup ;;
  finish-wip) cmd_finish_wip ;;
  *)
    echo "사용법: $0 {setup|finish-wip}" >&2
    exit 1
    ;;
esac
