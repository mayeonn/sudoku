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

echo "==> mode: $MODE"
echo "==> project: $PROJECT"
echo "==> scheme: $SCHEME"
echo "==> derived data: $DERIVED_DATA_PATH"

if [[ "$MODE" == "build" ]]; then
  xcodebuild \
    "${common_args[@]}" \
    -destination "generic/platform=iOS Simulator" \
    build
  exit 0
fi

DESTINATION="$(select_destination)"
echo "==> destination: $DESTINATION"

case "$MODE" in
  unit)
    xcodebuild \
      "${common_args[@]}" \
      -destination "$DESTINATION" \
      -only-testing:"$UNIT_TEST_TARGET" \
      test
    ;;
  ui)
    xcodebuild \
      "${common_args[@]}" \
      -destination "$DESTINATION" \
      -only-testing:"$UI_TEST_TARGET" \
      test
    ;;
  all)
    xcodebuild \
      "${common_args[@]}" \
      -destination "$DESTINATION" \
      test
    ;;
esac
