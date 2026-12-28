#!/usr/bin/env python3
"""프로덕션 계층의 금지 의존성을 빠르게 검증한다.

행동 테스트가 통과해도 View가 SwiftData를 직접 참조하면 계층 경계는 이미 무너진다.
이 검사는 그런 회귀를 Xcode 빌드 전에 결정적으로 차단한다.
"""

from __future__ import annotations

import argparse
import re
from dataclasses import dataclass
from pathlib import Path


@dataclass(frozen=True)
class Violation:
    path: Path
    line: int
    rule: str
    source: str


FEATURE_RULES = (
    ("Feature must not import SwiftData", re.compile(r"^\s*import\s+SwiftData\b")),
    ("Feature must not use @Query", re.compile(r"\@Query\b")),
    ("Feature must not access modelContext", re.compile(r"\bmodelContext\b")),
    ("Feature must not name ModelContext", re.compile(r"\bModelContext\b")),
    ("Feature must not name ModelContainer", re.compile(r"\bModelContainer\b")),
)


def _code_before_comment(line: str) -> str:
    return line.split("//", 1)[0]


def check(root: Path) -> list[Violation]:
    violations: list[Violation] = []
    features = root / "sudoku" / "Features"
    if features.is_dir():
        for path in sorted(features.rglob("*.swift")):
            for number, raw_line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                code = _code_before_comment(raw_line)
                for rule, pattern in FEATURE_RULES:
                    if pattern.search(code):
                        violations.append(
                            Violation(path.relative_to(root), number, rule, raw_line.strip())
                        )

    factory = root / "sudoku" / "App" / "LocalGameStores.swift"
    if factory.is_file():
        text = factory.read_text(encoding="utf-8")
        private_container = re.compile(
            r"\@ObservationIgnored\s+private\s+let\s+container\s*:\s*ModelContainer"
        )
        if not private_container.search(text):
            violations.append(
                Violation(
                    factory.relative_to(root),
                    1,
                    "LocalGameStores must keep ModelContainer private",
                    "expected @ObservationIgnored private let container: ModelContainer",
                )
            )
    return violations


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--root",
        type=Path,
        default=Path(__file__).resolve().parents[1],
        help="repository root",
    )
    args = parser.parse_args()
    root = args.root.resolve()
    violations = check(root)
    if violations:
        print("Architecture boundary violations:")
        for item in violations:
            print(f"- {item.path}:{item.line}: {item.rule}: {item.source}")
        return 1
    print("Verified architecture boundaries")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
