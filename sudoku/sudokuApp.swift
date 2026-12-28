//
//  sudokuApp.swift
//  sudoku
//
//  Created by 김하연 on 8/19/26.
//

import Foundation
import SwiftData
import SwiftUI

@main
struct sudokuApp: App {
    @State private var appSession = AppSession()
    @State private var appSettings: AppSettings

    init() {
        let storage: any AppSettingsStorage
        if ProcessInfo.processInfo.environment["SUDOKU_UI_TESTING"] == "1" {
            storage = TransientAppSettingsStorage()
        } else {
            storage = UserDefaultsAppSettingsStorage(userDefaults: .standard)
        }
        let settings = AppSettings(storage: storage)
        if ProcessInfo.processInfo.environment["SUDOKU_UI_TEST_MISTAKE_LIMIT_DISABLED"] == "1" {
            settings.errorLimitEnabled = false
        }
        _appSettings = State(initialValue: settings)
    }

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .environment(appSession)
                .environment(appSettings)
        }
        .modelContainer(for: [PuzzleProgress.self, GameRecord.self, PuzzleBankEntry.self, PuzzleBankState.self])
    }
}
