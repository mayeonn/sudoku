#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="${1:-unit}"
PROJECT="${XCODE_PROJECT:-sudoku.xcodeproj}"
SCHEME="${XCODE_SCHEME:-sudoku}"
UNIT_TEST_TARGET="${UNIT_TEST_TARGET:-sudokuTests}"
UI_TEST_TARGET="${UI_TEST_TARGET:-sudokuUITests}"
CONFIGURATION="${XCODE_CONFIGURATION:-Debug}"

case "$MODE" in
  build|unit|ui|all) ;;
  *)
    echo "Usage: $0 [build|unit|ui|all]" >&2
    exit 64
    ;;
esac

for command in xcodebuild xcrun python3; do
  if ! command -v "$command" >/dev/null 2>&1; then
    echo "Required command not found: $command" >&2
    exit 69
  fi
done

if [[ ! -d "$ROOT_DIR/$PROJECT" ]]; then
  echo "Xcode project not found: $ROOT_DIR/$PROJECT" >&2
  exit 66
fi

DERIVED_DATA_PATH="${DERIVED_DATA_PATH:-$ROOT_DIR/DerivedData/local}"

select_destination() {
  if [[ -n "${SIMULATOR_DESTINATION:-}" ]]; then
    printf '%s\n' "$SIMULATOR_DESTINATION"
    return
  fi

  xcrun simctl list devices available -j | python3 -c '
import json
import re
import sys

payload = json.load(sys.stdin)
candidates = []
for runtime, devices in payload.get("devices", {}).items():
    if ".iOS-" not in runtime:
        continue
    version_match = re.search(r"iOS-(\d+(?:-\d+)*)$", runtime)
    version = tuple(int(part) for part in version_match.group(1).split("-")) if version_match else ()
    for device in devices:
        if not device.get("isAvailable", True):
            continue
        name = device.get("name", "")
        if not name.startswith("iPhone"):
            continue
        candidates.append({
            "udid": device.get("udid"),
            "name": name,
            "state": device.get("state", "Shutdown"),
            "version": version,
        })

if not candidates:
    print("No available iPhone simulator was found.", file=sys.stderr)
    raise SystemExit(1)

preferred_names = ("iPhone 17 Pro", "iPhone 17 Pro Max")
def rank(item):
    preferred = len(preferred_names) - preferred_names.index(item["name"]) if item["name"] in preferred_names else 0
    return (item["version"], item["state"] == "Booted", preferred)

selected = max(candidates, key=rank)
print(f"platform=iOS Simulator,id={selected['"'"'udid'"'"']}")
'
}

common_args=(
  -project "$ROOT_DIR/$PROJECT"
  -scheme "$SCHEME"
  -configuration "$CONFIGURATION"
  -derivedDataPath "$DERIVED_DATA_PATH"
  CODE_SIGNING_ALLOWED=NO
  COMPILER_INDEX_STORE_ENABLE=NO
)

export NSUnbufferedIO=YES

# 검증 시간 상한(초). 0이면 상한 없음.
# 목적: 느려진 테스트 하나가 호출자의 전체 시간 예산을 소진하는 것을 막는다.
# 상한을 넘기면 xcodebuild를 종료하고 exit 124로 끝내 "검증이 너무 오래 걸림"을 분명히 알린다.
# macOS에는 GNU timeout이 없어 watchdog 서브셸로 구현한다.
TEST_TIMEOUT_SECONDS="${TEST_TIMEOUT_SECONDS:-900}"

run_with_timeout() {
  if [[ "$TEST_TIMEOUT_SECONDS" -le 0 ]]; then
    "$@"
    return $?
  fi

  "$@" &
  local command_pid=$!

  ( sleep "$TEST_TIMEOUT_SECONDS"; kill -TERM "$command_pid" 2>/dev/null ) &
  local watchdog_pid=$!

  local status=0
  wait "$command_pid" || status=$?

  # watchdog이 아직 대기 중이면 정리한다.
  kill "$watchdog_pid" 2>/dev/null || true
  wait "$watchdog_pid" 2>/dev/null || true

  # SIGTERM(128+15)으로 종료됐다면 watchdog이 끊은 것으로 간주한다.
  if [[ "$status" -eq 143 ]]; then
    echo "==> 검증이 ${TEST_TIMEOUT_SECONDS}초 상한을 초과해 중단했습니다." >&2
    echo "==> 느린 테스트를 확인하거나 TEST_TIMEOUT_SECONDS로 상한을 조정하세요." >&2
    return 124
  fi
  return "$status"
}

echo "==> mode: $MODE"
echo "==> project: $PROJECT"
echo "==> scheme: $SCHEME"
echo "==> derived data: $DERIVED_DATA_PATH"

echo "==> timeout: ${TEST_TIMEOUT_SECONDS}s"

if [[ "$MODE" == "build" ]]; then
  run_with_timeout xcodebuild \
    "${common_args[@]}" \
    -destination "generic/platform=iOS Simulator" \
    build
  exit $?
fi

DESTINATION="$(select_destination)"
echo "==> destination: $DESTINATION"

case "$MODE" in
  unit)
    run_with_timeout xcodebuild \
      "${common_args[@]}" \
      -destination "$DESTINATION" \
      -only-testing:"$UNIT_TEST_TARGET" \
      test
    ;;
  ui)
    run_with_timeout xcodebuild \
      "${common_args[@]}" \
      -destination "$DESTINATION" \
      -only-testing:"$UI_TEST_TARGET" \
      test
    ;;
  all)
    run_with_timeout xcodebuild \
      "${common_args[@]}" \
      -destination "$DESTINATION" \
      test
    ;;
esac
