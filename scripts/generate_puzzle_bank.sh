#!/usr/bin/env bash
# generate_puzzle_bank.sh
#
# 6-3c 오프라인 하네스 실행기. 엔진 소스 파일과 puzzle_bank_harness/main.swift를 함께
# `swiftc -O`로 컴파일해 실행하고, sudoku/Resources/PuzzleBank.json을 재생성한다.
#
# Debug 유닛 테스트의 900초 상한을 피하려고 이 생성은 항상 앱 빌드/테스트 파이프라인
# 밖에서 별도로 실행한다(6-3b 브리프 2절).
#
# 사용:
#   ./scripts/generate_puzzle_bank.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ENGINE_DIR="${REPO_ROOT}/sudoku/Core/Engine"
OBSERVABILITY_DIR="${REPO_ROOT}/sudoku/Core/Observability"
OUTPUT_DIR="${REPO_ROOT}/sudoku/Resources"
OUTPUT_PATH="${OUTPUT_DIR}/PuzzleBank.json"
BUILD_PATH="$(mktemp -t sudoku-puzzle-bank)"
trap 'rm -f "${BUILD_PATH}"' EXIT

mkdir -p "${OUTPUT_DIR}"

echo "Compiling offline harness (Release, -O)..."
swiftc -O \
  "${ENGINE_DIR}/Board.swift" \
  "${ENGINE_DIR}/CandidateGrid.swift" \
  "${ENGINE_DIR}/Solver.swift" \
  "${ENGINE_DIR}/PuzzleGenerator.swift" \
  "${OBSERVABILITY_DIR}/SudokuPerformanceSignposts.swift" \
  "${ENGINE_DIR}/SudokuTransformation.swift" \
  "${ENGINE_DIR}/BoardIdentity.swift" \
  "${ENGINE_DIR}/SudokuCanonicalizer.swift" \
  "${SCRIPT_DIR}/puzzle_bank_harness/main.swift" \
  -o "${BUILD_PATH}"

echo "Running harness..."
"${BUILD_PATH}" "${OUTPUT_PATH}"

echo "Done. Output: ${OUTPUT_PATH}"
