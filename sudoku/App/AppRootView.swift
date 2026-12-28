// AppRootView.swift
// sudoku

import Foundation
import SwiftData
import SwiftUI

/// 탭, 게임 presentation, 앱 수준 퍼즐 뱅크 수명을 소유하는 composition root.
/// 사용자 데이터 container는 environment로 받고, 재생성 가능한 퍼즐 뱅크 container는 별도 store로
/// 직접 연다. 뱅크 open 실패는 사용자 데이터와 무관하게 뱅크 오류·재시도 경로로만 드러난다.
struct AppRootView: View {
    /// 퍼즐 뱅크 전용 store를 연다. 실패하면 뱅크 설정 오류로 표시하고 재시도할 수 있다.
    let openPuzzleBankContainer: () throws -> ModelContainer

    @Environment(AppSession.self) private var session
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var scenePhase
    @State private var bankCoordinator: PuzzleBankCoordinator?
    @State private var bankSetupErrorMessage: String?

    var body: some View {
        MainTabView(
            puzzleFactory: puzzleFactory,
            bankSetupErrorMessage: bankSetupErrorMessage,
            onRetryBankSetup: setUpBankIfNeeded
        )
        .fullScreenCover(
            item: activeGameBinding,
            onDismiss: session.completeGameDismissal
        ) { activeGame in
            GameFlowView(activeGame: activeGame)
        }
        .task {
            setUpBankIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            bankCoordinator?.setRefillEnabled(phase == .active)
        }
        .preferredColorScheme(settings.theme.preferredColorScheme)
    }

    private var activeGameBinding: Binding<AppSession.ActiveGame?> {
        Binding(
            get: { session.activeGame },
            set: { activeGame in
                if activeGame == nil {
                    session.dismissGame()
                }
            }
        )
    }

    private var puzzleFactory: PuzzleFactory? {
        if isUITesting {
            return { difficulty in AppPuzzleFixtures.make(difficulty: difficulty) }
        }
        guard let bankCoordinator else { return nil }
        return { difficulty in
            try await bankCoordinator.serve(difficulty: difficulty)
        }
    }

    private func setUpBankIfNeeded() {
        guard !isUITesting, bankCoordinator == nil else { return }
        let container: ModelContainer
        do {
            container = try openPuzzleBankContainer()
        } catch {
            bankSetupErrorMessage = String(localized: "bank.error.setupFailed")
            return
        }
        let coordinator = PuzzleBankCoordinator(container: container)
        guard let bundle = Self.loadBundledPuzzleBank() else {
            bankSetupErrorMessage = String(localized: "bank.error.loadFailed")
            return
        }
        do {
            try coordinator.importBundleIfNeeded(bundle: bundle)
        } catch {
            bankSetupErrorMessage = String(localized: "bank.error.setupFailed")
            return
        }
        bankCoordinator = coordinator
        bankSetupErrorMessage = nil
        coordinator.setRefillEnabled(scenePhase == .active)
    }

    private var isUITesting: Bool {
        ProcessInfo.processInfo.environment["SUDOKU_UI_TESTING"] == "1"
    }

    private static func loadBundledPuzzleBank() -> PuzzleBankBundleDocument? {
        guard let url = Bundle.main.url(forResource: "PuzzleBank", withExtension: "json"),
            let data = try? Data(contentsOf: url)
        else { return nil }
        return try? JSONDecoder().decode(PuzzleBankBundleDocument.self, from: data)
    }
}
