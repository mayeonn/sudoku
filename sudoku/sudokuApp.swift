//
//  sudokuApp.swift
//  sudoku
//
//  Created by 김하연 on 8/19/26.
//

import SwiftUI
import SwiftData

@main
struct sudokuApp: App {
    @State private var appSession = AppSession()
    @State private var appSettings = AppSettings()

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environment(appSession)
                .environment(appSettings)
        }
        .modelContainer(for: [PuzzleProgress.self, GameRecord.self, PuzzleBankEntry.self, PuzzleBankState.self])
    }
}
