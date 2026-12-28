// GameFlowView.swift
// sudoku

import SwiftData
import SwiftUI

/// 탭 UI와 독립적으로 한 판을 표시하는 전체 화면 flow.
struct GameFlowView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSession.self) private var session
    @Environment(AppSettings.self) private var settings
    let activeGame: AppSession.ActiveGame

    var body: some View {
        NavigationStack {
            GameView(
                initialState: activeGame.state,
                progressRepository: SwiftDataGameProgressRepository(context: modelContext),
                recordRepository: SwiftDataGameRecordRepository(context: modelContext),
                numberHighlightEnabled: settings.numberHighlightEnabled,
                userID: activeGame.userID,
                onExit: session.dismissGame,
                onStartNewGame: session.dismissGameRequestingNewGame
            )
            .navigationTitle(activeGame.state.difficulty.presentation.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("common.close", systemImage: "xmark", action: session.dismissGame)
                        .accessibilityIdentifier("dismiss_game")
                }
            }
        }
    }
}
