// GameFlowView.swift
// sudoku

import SwiftUI

/// 탭 UI와 독립적으로 한 판을 표시하는 전체 화면 flow.
struct GameFlowView: View {
    @Environment(LocalGameStores.self) private var localStores
    @Environment(AppSession.self) private var session
    @Environment(AppSettings.self) private var settings
    let activeGame: AppSession.ActiveGame

    var body: some View {
        NavigationStack {
            GameView(
                initialState: activeGame.state,
                progressStore: localStores.makeProgressStore(),
                recordStore: localStores.makeRecordStore(),
                numberHighlightEnabled: settings.numberHighlightEnabled,
                onExit: session.dismissGame,
                onStartNewGame: session.dismissGameRequestingNewGame
            )
            .navigationTitle(activeGame.state.difficulty.presentation.title)
            .navigationBarTitleDisplayMode(.inline)
            // 닫기 버튼은 닫기 전 명시적 저장과 실패 확인을 소유하는 GameView가 둔다.
        }
    }
}
