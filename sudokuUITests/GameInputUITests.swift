// GameInputUITests.swift
// sudokuUITests
//
// 게임 화면 입력 제스처 회귀 테스트.
//
// 왜 UI 테스트가 필요한가:
// - 순수 로직 단위 테스트는 "좌표를 주면 몇 번 칸인지", "고정 모드 전이 규칙"까지만 검증한다.
// - 실제 제스처가 그 함수를 올바른 순서로, 정확히 한 번 호출하는지는 검증하지 못한다.
// - 실제로 3단계에서 숫자 버튼의 탭과 Long Press가 한 번의 누름에서 함께 발생해
//   고정 모드가 즉시 풀리는 버그가 있었다. 이 유형을 여기서 고정한다.
//
// 입력 반영 확인 방법:
// - 숫자 패드의 "남은 개수"(remaining_N)는 보드에 놓인 개수에서 파생된다.
//   따라서 이 값이 줄었는지로 "실제로 입력됐는지"를 판정한다.
// - 3단계 mock 보드의 given 위치는 index 0, 1, 4, 9, 12, 13, 14, 19, 20, 25이므로
//   보드 중앙(index 40 이후)은 모두 빈 칸이다.

import XCTest

final class GameInputUITests: XCTestCase {

    private var app: XCUIApplication!

    /// 값이 비어 있는 mock 보드의 칸들(중앙 행).
    private let emptyCells = [39, 40, 41, 42]

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["SUDOKU_UI_TESTING"] = "1"
        app.launchEnvironment["SUDOKU_UI_TEST_MISTAKE_LIMIT_DISABLED"] = "1"
        app.launch()

        // 홈 → 게임 화면 진입.
        let start = app.buttons["start_game"]
        XCTAssertTrue(start.waitForExistence(timeout: 10), "홈 화면의 게임 시작 버튼을 찾지 못했다")
        start.tap()

        let easy = app.buttons["start_game_0"]
        XCTAssertTrue(easy.waitForExistence(timeout: 5), "난이도 선택 시트의 Easy 버튼을 찾지 못했다")
        easy.tap()

        XCTAssertTrue(
            app.otherElements["grid"].waitForExistence(timeout: 10),
            "게임 화면의 그리드를 찾지 못했다"
        )
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - 조회 헬퍼

    /// 게임은 탭 계층과 독립된 앱 루트의 전체 화면으로 표시된다.
    /// 게임 중에는 탭바와 상호작용할 수 없고, dismiss 뒤에는 기존 홈 탭이 그대로 드러난다.
    func testGameIsPresentedOutsideTabsAndDismissRestoresHome() {
        XCTAssertFalse(app.tabBars.firstMatch.isHittable, "게임 중 탭바가 상호작용 가능하다")
        XCTAssertTrue(
            app.navigationBars["Easy"].waitForExistence(timeout: 5),
            "게임 앱바에 실제 난이도가 표시되지 않았다"
        )

        let dismissButton = app.buttons["dismiss_game"]
        XCTAssertTrue(dismissButton.waitForExistence(timeout: 5), "게임 닫기 버튼을 찾지 못했다")
        dismissButton.tap()

        XCTAssertTrue(
            app.tabBars.buttons["홈"].waitForExistence(timeout: 5),
            "dismiss 뒤 기존 홈 탭바가 복원되지 않았다"
        )
        XCTAssertTrue(app.buttons["start_game"].exists, "dismiss 뒤 홈 화면이 드러나지 않았다")
    }

    func testGameControlsRemainVisibleInLandscape() {
        let device = XCUIDevice.shared
        device.orientation = .landscapeLeft
        defer { device.orientation = .portrait }

        XCTAssertTrue(app.otherElements["grid"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tool_erase"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.otherElements["number_5"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tool_erase"].isHittable)
        XCTAssertTrue(app.otherElements["number_5"].isHittable)
    }

    private func numberButton(_ number: Int) -> XCUIElement {
        app.otherElements["number_\(number)"]
    }

    private func cell(_ index: Int) -> XCUIElement {
        app.otherElements["cell_\(index)"]
    }

    /// 숫자 N의 남은 개수. 파싱에 실패하면 nil.
    private func remaining(_ number: Int) -> Int? {
        let element = app.staticTexts["remaining_\(number)"]
        guard element.exists else { return nil }
        return Int(element.label.trimmingCharacters(in: .whitespaces))
    }

    /// 남은 개수를 읽고, 없으면 테스트를 실패시킨다.
    private func requireRemaining(_ number: Int) throws -> Int {
        guard let value = remaining(number) else {
            XCTFail("remaining_\(number)를 읽지 못했다")
            throw XCTSkip("remaining 조회 실패")
        }
        return value
    }

    // MARK: - 고정 모드

    /// 숫자를 길게 누르면 고정 모드에 들어가고, 이어서 칸을 탭하면 그 숫자가 즉시 입력된다.
    /// 이것이 3단계에서 깨졌던 동작이다.
    func testLongPressPinsNumberThenCellTapEntersIt() throws {
        let before = try requireRemaining(5)

        numberButton(5).press(forDuration: 1.0)
        cell(emptyCells[0]).tap()

        let after = try requireRemaining(5)
        XCTAssertEqual(
            after,
            before - 1,
            "고정 모드에서 칸을 탭했는데 숫자가 입력되지 않았다 (고정 모드가 유지되지 않음)"
        )
    }

    /// 고정 모드는 칸에 입력한 뒤에도 유지된다. 연속으로 여러 칸을 채울 수 있어야 한다.
    func testPinnedModeSurvivesRepeatedCellTaps() throws {
        let before = try requireRemaining(5)

        numberButton(5).press(forDuration: 1.0)
        cell(emptyCells[0]).tap()
        cell(emptyCells[1]).tap()
        cell(emptyCells[2]).tap()

        let after = try requireRemaining(5)
        XCTAssertEqual(after, before - 3, "고정 모드가 연속 입력 중에 풀렸다")
    }

    /// 고정 모드에서 그리드를 드래그하면 지나간 칸마다 고정 숫자가 입력된다.
    func testPinnedModeDragEntersMultipleCells() throws {
        let before = try requireRemaining(5)

        numberButton(5).press(forDuration: 1.0)
        cell(emptyCells[0]).press(forDuration: 0.1, thenDragTo: cell(emptyCells[3]))

        let after = try requireRemaining(5)
        XCTAssertLessThan(after, before - 1, "드래그로 여러 칸에 입력되지 않았다")
    }

    /// 같은 숫자를 짧게 탭하면 고정 모드가 풀린다.
    /// 풀린 뒤 칸을 탭해도 입력되지 않아야 한다(선택만 된다).
    func testShortTapReleasesPinnedMode() throws {
        numberButton(5).press(forDuration: 1.0)
        numberButton(5).tap()

        let before = try requireRemaining(5)
        cell(emptyCells[0]).tap()
        let after = try requireRemaining(5)

        XCTAssertEqual(after, before, "고정 모드가 해제됐는데 칸 탭으로 숫자가 입력됐다")
    }

    /// 다른 숫자를 길게 누르면 고정 대상이 그 숫자로 바뀐다.
    func testLongPressOtherNumberSwitchesPinnedNumber() throws {
        let before5 = try requireRemaining(5)
        let before7 = try requireRemaining(7)

        numberButton(5).press(forDuration: 1.0)
        numberButton(7).press(forDuration: 1.0)
        cell(emptyCells[0]).tap()

        XCTAssertEqual(try requireRemaining(5), before5, "5가 여전히 고정되어 잘못 입력됐다")
        XCTAssertEqual(try requireRemaining(7), before7 - 1, "고정 숫자가 7로 전환되지 않았다")
    }

    // MARK: - 일반 입력

    /// 고정 모드가 아니고 선택된 칸도 없으면, 숫자 탭만으로는 아무것도 입력되지 않는다.
    func testNumberTapWithoutSelectionEntersNothing() throws {
        let before = try requireRemaining(5)

        numberButton(5).tap()

        XCTAssertEqual(try requireRemaining(5), before, "선택된 칸이 없는데 숫자가 입력됐다")
    }

    /// 칸을 먼저 선택하고 숫자를 탭하면 그 칸에만 입력된다.
    func testSelectCellThenTapNumberEntersOnce() throws {
        let before = try requireRemaining(5)

        cell(emptyCells[0]).tap()
        numberButton(5).tap()

        XCTAssertEqual(try requireRemaining(5), before - 1, "선택한 칸에 숫자가 입력되지 않았다")
    }

    /// 완성된 숫자(남은 개수 0)는 입력에 반응하지 않는다.
    /// mock 보드에서는 완성 숫자가 없으므로, 여기서는 조회만 확인하고 판정은 4단계 이후로 둔다.
    func testCompletedNumberIsNotTappable() throws {
        // mock 보드에는 9개가 모두 놓인 숫자가 없다. 남은 개수가 0인 버튼이 나타나면
        // 그 버튼은 탭해도 값이 변하지 않아야 한다.
        for number in 1...9 where remaining(number) == 0 {
            let before = try requireRemaining(number)
            numberButton(number).tap()
            XCTAssertEqual(try requireRemaining(number), before, "완성 숫자가 입력을 받았다")
        }
    }
}
