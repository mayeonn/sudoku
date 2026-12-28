// UITestApp.swift
// sudokuUITests
//
// 모든 UI 테스트가 같은 실행 조건으로 앱을 띄우게 한다.
//
// 언어를 고정하는 이유: 테스트는 탭·난이도·테마처럼 String Catalog로 현지화된 label을 조회한다.
// 시뮬레이터의 시스템 언어를 그대로 따르면 같은 테스트가 실행 기기 설정에 따라 통과·실패가
// 바뀐다. 앱별 언어 인자로 한국어를 고정하고, 기대 문자열은 `scripts/gen_localizable.py`의 ko 값과
// 맞춘다.

import XCTest

extension XCUIApplication {
    static func sudokuUITestApp(mistakeLimitDisabled: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SUDOKU_UI_TESTING"] = "1"
        if mistakeLimitDisabled {
            app.launchEnvironment["SUDOKU_UI_TEST_MISTAKE_LIMIT_DISABLED"] = "1"
        }
        app.launchArguments += ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        return app
    }
}
