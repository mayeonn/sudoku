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
    /// 사용자 데이터 store는 폐기로 회복하지 않는다. 열 수 없으면 데이터를 보존한 채 안내·재시도한다.
    @State private var userDataStore = UserDataStoreLoader(open: {
        try UserDataContainer.open(layout: .applicationSupport())
    })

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
            switch userDataStore.state {
            case .ready(let userDataContainer):
                AppRootView(openPuzzleBankContainer: {
                    try PuzzleBankContainer.open(layout: .applicationSupport())
                })
                .environment(appSession)
                .environment(appSettings)
                .modelContainer(userDataContainer)
            case .failed:
                UserDataUnavailableView(onRetry: userDataStore.retry)
                    .preferredColorScheme(appSettings.theme.preferredColorScheme)
            }
        }
    }
}
