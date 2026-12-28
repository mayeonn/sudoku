// GameFlowView.swift
// sudoku

import SwiftData
import SwiftUI

/// 탭 UI와 독립적으로 한 판을 표시하는 전체 화면 flow.
struct GameFlowView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSession.self) private var session
    let activeGame: AppSession.ActiveGame

    var body: some View {
        NavigationStack {
            GameView(
                initialState: activeGame.state,
                progressRepository: SwiftDataGameProgressRepository(context: modelContext),
                recordRepository: SwiftDataGameRecordRepository(context: modelContext),
                userID: activeGame.userID
            )
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("닫기", systemImage: "xmark", action: session.dismissGame)
                        .accessibilityIdentifier("dismiss_game")
                }
            }
        }
    }
}
