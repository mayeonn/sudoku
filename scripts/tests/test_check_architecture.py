"""정적 아키텍처 경계 검사의 회귀 테스트."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import check_architecture  # noqa: E402


class ArchitectureBoundaryTests(unittest.TestCase):
    def fixture(self, feature_source: str, factory_source: str | None = None) -> Path:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        feature = root / "sudoku" / "Features" / "Home" / "HomeView.swift"
        feature.parent.mkdir(parents=True)
        feature.write_text(feature_source, encoding="utf-8")
        if factory_source is not None:
            factory = root / "sudoku" / "App" / "LocalGameStores.swift"
            factory.parent.mkdir(parents=True)
            factory.write_text(factory_source, encoding="utf-8")
        return root

    def test_accepts_feature_that_depends_only_on_port_factory(self) -> None:
        root = self.fixture(
            "import SwiftUI\nstruct HomeView: View { var body: some View { EmptyView() } }\n",
            "import Observation\nimport SwiftData\n"
            "final class LocalGameStores {\n"
            "  @ObservationIgnored private let container: ModelContainer\n"
            "}\n",
        )
        self.assertEqual(check_architecture.check(root), [])

    def test_rejects_swiftdata_query_and_context_in_feature(self) -> None:
        root = self.fixture(
            "import SwiftData\n"
            "struct HomeView {\n"
            "  @Query var rows: [Row]\n"
            "  let context: ModelContext\n"
            "}\n"
        )
        rules = {violation.rule for violation in check_architecture.check(root)}
        self.assertIn("Feature must not import SwiftData", rules)
        self.assertIn("Feature must not use @Query", rules)
        self.assertIn("Feature must not name ModelContext", rules)

    def test_rejects_factory_that_exposes_container(self) -> None:
        root = self.fixture(
            "import SwiftUI\n",
            "import SwiftData\nfinal class LocalGameStores {\n"
            "  let container: ModelContainer\n"
            "}\n",
        )
        rules = {violation.rule for violation in check_architecture.check(root)}
        self.assertIn("LocalGameStores must keep ModelContainer private", rules)


if __name__ == "__main__":
    unittest.main()
