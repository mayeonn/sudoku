//
//  sudokuUITests.swift
//  sudokuUITests
//
//  Created by 김하연 on 8/19/26.
//

import XCTest

final class sudokuUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testExample() throws {
        let app = makeApp()
        app.launch()
    }

    @MainActor
    func testSettingsShowsOnlyImplementedControls() throws {
        let app = makeApp()
        app.launch()

        let settingsTab = app.tabBars.buttons["설정"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 10))
        settingsTab.tap()

        let themePicker = app.buttons["settings_theme_picker"]
        XCTAssertTrue(themePicker.waitForExistence(timeout: 10))
        XCTAssertTrue(app.switches["settings_mistake_limit_toggle"].exists)
        XCTAssertTrue(app.switches["settings_number_highlight_toggle"].exists)
        XCTAssertTrue(app.switches["settings_haptic_toggle"].exists)
        XCTAssertFalse(app.switches["settings_sound_toggle"].exists)
        XCTAssertFalse(app.otherElements["settings_error_mode_picker"].exists)

        themePicker.tap()
        let darkTheme = app.buttons["다크"]
        XCTAssertTrue(darkTheme.waitForExistence(timeout: 10))
        darkTheme.tap()
        XCTAssertTrue(waitForPickerValue(themePicker, "다크"))
    }

    @MainActor
    func testRecordsTabUsesDifficultyTabsForSelectedEmptyStatistics() throws {
        let app = makeApp()
        app.launch()

        XCTAssertFalse(app.tabBars.buttons["랭킹"].exists)
        let picker = try openRecordsDifficultyPicker(app)

        XCTAssertTrue(picker.buttons["records_difficulty_tab_0"].isSelected)
        XCTAssertTrue(waitUntilOnScreen(app, "records_statistics_0"))
        XCTAssertTrue(app.descendants(matching: .any)["weekly_records_empty_0"].exists)

        picker.buttons["records_difficulty_tab_1"].tap()
        XCTAssertTrue(waitForSelection(picker.buttons["records_difficulty_tab_1"]))
        XCTAssertTrue(waitUntilOnScreen(app, "records_statistics_1"))
        XCTAssertFalse(isOnScreen(app, "records_statistics_0"))
        XCTAssertTrue(app.descendants(matching: .any)["weekly_records_empty_1"].exists)

        picker.buttons["records_difficulty_tab_2"].tap()
        XCTAssertTrue(waitForSelection(picker.buttons["records_difficulty_tab_2"]))
        XCTAssertTrue(waitUntilOnScreen(app, "records_statistics_2"))
        XCTAssertFalse(isOnScreen(app, "records_statistics_1"))
        XCTAssertTrue(app.descendants(matching: .any)["weekly_records_empty_2"].exists)
    }

    @MainActor
    func testRecordsDifficultySwipeStaysInSyncWithSegmentedPicker() throws {
        let app = makeApp()
        app.launch()

        let picker = try openRecordsDifficultyPicker(app)
        XCTAssertTrue(picker.buttons["records_difficulty_tab_0"].isSelected)
        XCTAssertTrue(waitUntilOnScreen(app, "records_statistics_0"))

        app.swipeLeft()
        XCTAssertTrue(waitForSelection(picker.buttons["records_difficulty_tab_1"]))
        XCTAssertTrue(waitUntilOnScreen(app, "records_statistics_1"))

        app.swipeLeft()
        XCTAssertTrue(waitForSelection(picker.buttons["records_difficulty_tab_2"]))
        XCTAssertTrue(waitUntilOnScreen(app, "records_statistics_2"))

        app.swipeRight()
        XCTAssertTrue(waitForSelection(picker.buttons["records_difficulty_tab_1"]))
        XCTAssertTrue(waitUntilOnScreen(app, "records_statistics_1"))

        picker.buttons["records_difficulty_tab_0"].tap()
        XCTAssertTrue(waitForSelection(picker.buttons["records_difficulty_tab_0"]))
        XCTAssertTrue(waitUntilOnScreen(app, "records_statistics_0"))
    }

    @MainActor
    private func makeApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SUDOKU_UI_TESTING"] = "1"
        return app
    }

    @MainActor
    private func openRecordsDifficultyPicker(_ app: XCUIApplication) throws -> XCUIElement {
        let recordsTab = app.tabBars.buttons["내 기록"]
        XCTAssertTrue(recordsTab.waitForExistence(timeout: 10))
        recordsTab.tap()

        let picker = app.segmentedControls["records_difficulty_picker"]
        XCTAssertTrue(
            picker.waitForExistence(timeout: 10),
            "기록 난이도 picker를 찾지 못했다"
        )
        return picker
    }

    @MainActor
    private func waitForPickerValue(
        _ picker: XCUIElement,
        _ expectedValue: String,
        timeout: TimeInterval = 10
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if picker.label.contains(expectedValue) || picker.value as? String == expectedValue {
                return true
            }
            usleep(200_000)
        }
        return picker.label.contains(expectedValue) || picker.value as? String == expectedValue
    }

    @MainActor
    private func waitForSelection(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isSelected == true"),
            object: element
        )
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Page-style `TabView` keeps every page in the hierarchy, so visibility is decided by
    /// whether the page content sits inside the window instead of by `exists`.
    @MainActor
    private func isOnScreen(_ app: XCUIApplication, _ identifier: String) -> Bool {
        let element = app.otherElements[identifier]
        guard element.exists else { return false }
        let frame = element.frame
        guard frame.width > 0, frame.height > 0 else { return false }
        return app.windows.firstMatch.frame.contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    @MainActor
    private func waitUntilOnScreen(
        _ app: XCUIApplication,
        _ identifier: String,
        timeout: TimeInterval = 10
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if isOnScreen(app, identifier) { return true }
            usleep(200_000)
        }
        return isOnScreen(app, identifier)
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            makeApp().launch()
        }
    }
}
