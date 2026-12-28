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
#
# macOS에는 GNU timeout이 없다. 이전에는 백그라운드 `sleep $TIMEOUT` 서브셸(watchdog)로
# 직접 구현했으나, "자식이 끝났다"와 "부모가 그 사실을 관측했다" 사이의 간극을 셸의
# wait/kill -0/trap만으로는 원자적으로 없앨 수 없었다 — 실제 재현에서 xcodebuild는 이미
# 사라졌는데 `sleep 600`이 PPID 1(고아)로 남아 파이프라인이 계속 막히는 사례가 나왔다.
# 지금은 `scripts/run_with_timeout.py`(Python 프로세스 감시자, subprocess.Popen.communicate의
# 자체 타임아웃 메커니즘 사용, 별도 sleep/워치독 프로세스 없음)에 위임한다. 이 스크립트는
# 그 결과 상태를 그대로 반환한다.
TEST_TIMEOUT_SECONDS="${TEST_TIMEOUT_SECONDS:-900}"

# TERM 후 KILL로 넘어가기까지 기다리는 상한(초). xcodebuild가 결과 번들 마무리나
# 자식 프로세스(테스트 러너, XPC 브리지) 정리를 위해 TERM에 짧게 반응할 시간을 준다.
TEST_KILL_GRACE_SECONDS="${TEST_KILL_GRACE_SECONDS:-15}"

RUN_WITH_TIMEOUT_SCRIPT="$ROOT_DIR/scripts/run_with_timeout.py"

# run_with_timeout()는 각 호출 지점에서 이 스크립트의 마지막 동작이다(뒤에 정리할 상태가
# 없다) — 그래서 별도 자식으로 fork하는 대신 `exec`로 이 셸 프로세스 자체를
# run_with_timeout.py로 교체한다. fork였다면 이 셸이 python3 자식을 기다리는 동안
# 자신에게 온 INT/TERM을 별도로 처리해야 했고, 셸이 신호를 받아 트랩을 실행하는 시점과
# python3 자식이 같은 신호를 받는 시점 사이에 아주 짧은 간극이 생긴다(둘 다 같은 신호를
# 받긴 하지만 "셸이 트랩 실행 중일 때 자식은 아직 정리를 시작하지 않았을 수 있다"는 순서
# 보장이 없다). `exec`는 이 셸 프로세스의 PID를 그대로 python3가 물려받으므로 그런
# 중간 지연 자체가 없다 — 신호는 처음부터 run_with_timeout.py의 핸들러로 직행한다.
# exec가 성공하면 이 스크립트의 나머지 줄(trap 포함)은 실행되지 않으므로 INT/TERM 트랩은
# 두지 않는다 — 있어도 exec 이후에는 무의미하다.
run_with_timeout() {
  exec python3 "$RUN_WITH_TIMEOUT_SCRIPT" "$TEST_TIMEOUT_SECONDS" "$TEST_KILL_GRACE_SECONDS" -- "$@"
}

echo "==> mode: $MODE"
echo "==> project: $PROJECT"
echo "==> scheme: $SCHEME"
echo "==> derived data: $DERIVED_DATA_PATH"

echo "==> timeout: ${TEST_TIMEOUT_SECONDS}s"

echo "==> localization catalog"
python3 "$ROOT_DIR/scripts/gen_localizable.py" --check

echo "==> architecture boundaries"
python3 "$ROOT_DIR/scripts/check_architecture.py"

if [[ "$MODE" == "build" ]]; then
  run_with_timeout xcodebuild \
    "${common_args[@]}" \
    -destination "generic/platform=iOS Simulator" \
    build
  exit $?
fi

DESTINATION="$(select_destination)"
# UI 테스트는 시뮬레이터 clone 병렬 실행을 끈다. 병렬 실행은 실행마다 원본 시뮬레이터를
# 여러 개 복제·부팅하는데, 2026-10-08 측정에서 이 준비 단계만 약 9분이 걸려 900초 상한을
# 소진했다(테스트 자체는 약 5분). 선택한 시뮬레이터 하나를 직접 부팅해 재사용하면 준비 비용이
# 실행당 한 번의 부팅으로 줄고, 이후 실행에서는 이미 부팅된 기기를 그대로 쓴다.
ui_runner_args=(-parallel-testing-enabled NO)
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
      "${ui_runner_args[@]}" \
      -destination "$DESTINATION" \
      -only-testing:"$UI_TEST_TARGET" \
      test
    ;;
  all)
    run_with_timeout xcodebuild \
      "${common_args[@]}" \
      "${ui_runner_args[@]}" \
      -destination "$DESTINATION" \
      test
    ;;
esac
