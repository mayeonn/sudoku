// GameView.swift
// sudoku
//
// 게임 플레이 화면의 조립 지점. 게임 규칙은 GameViewModel이 소유한다.

import Combine
import SwiftData
import SwiftUI

struct GameView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: GameViewModel
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(
        requestedDifficulty: Difficulty = .easy,
        restoredState: GameState? = nil,
        repository: any GameProgressRepository,
        errorMode: AppSettings.ErrorMode = .immediate,
        errorLimitEnabled: Bool = true,
        userID: String? = nil,
        puzzleFactory: @escaping @Sendable (Difficulty) throws -> GeneratedPuzzle = { try PuzzleGenerator.generate(difficulty: $0) }
    ) {
        _viewModel = State(
            initialValue: GameViewModel(
                requestedDifficulty: requestedDifficulty,
                restoredState: restoredState,
                repository: repository,
                errorMode: errorMode,
                errorLimitEnabled: errorLimitEnabled,
                userID: userID,
                puzzleFactory: puzzleFactory
            )
        )
    }

    var body: some View {
        GeometryReader { proxy in
            let isLandscape = proxy.size.width > proxy.size.height
            Group {
                switch viewModel.loadState {
                case .loading:
                    ProgressView("퍼즐 생성 중")
                case .failed(let message):
                    ContentUnavailableView(
                        "게임을 시작할 수 없습니다",
                        systemImage: "exclamationmark.triangle",
                        description: Text(message)
                    )
                case .ready:
                    if isLandscape {
                        landscapeLayout
                    } else {
                        portraitLayout
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .sensoryFeedback(.warning, trigger: viewModel.rejectedPencilInput.tick) { _, _ in
            settings.hapticEnabled
        }
        .onAppear { viewModel.startIfNeeded() }
        .onDisappear { viewModel.cancelGenerationAndSave() }
        .onReceive(timer) { _ in
            guard scenePhase == .active else { return }
            viewModel.tick()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                viewModel.pauseTimerAndSave()
            }
        }
    }

    private var portraitLayout: some View {
        VStack(spacing: 0) {
            headerSection
            gridSection
                .layoutPriority(1)
            controlsSection
            AdBannerPlaceholderView()
        }
    }

    private var landscapeLayout: some View {
        VStack(spacing: 0) {
            headerSection
            HStack(spacing: 12) {
                gridSection
                    .layoutPriority(1)
                VStack(spacing: 12) {
                    Spacer(minLength: 0)
                    controlsSection
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: 320)
            }
            AdBannerPlaceholderView()
        }
    }

    private var headerSection: some View {
        GameHeaderView(
            score: 0,
            mistakeCount: viewModel.mistakeCount,
            mistakeLimit: viewModel.mistakeLimit,
            elapsedTimeText: viewModel.elapsedTimeText
        )
    }

    private var gridSection: some View {
        SudokuGridView(
            values: viewModel.values,
            isGiven: viewModel.isGiven,
            renderStates: viewModel.renderStates,
            pencilMarks: viewModel.pencilMarks,
            rejectedIndices: viewModel.rejectedPencilInput.indices,
            rejectionTick: viewModel.rejectedPencilInput.tick,
            onTap: viewModel.handleTap(index:),
            onDragBegin: viewModel.handleDragBegin,
            onDragSelect: viewModel.handleDragSelect(index:)
        )
        .padding(8)
    }

    private var controlsSection: some View {
        VStack(spacing: 12) {
            GameToolbarView(
                isPencilMode: viewModel.inputMode.isPencil,
                canUndo: viewModel.canUndo,
                hintCount: viewModel.hintCount,
                onUndo: viewModel.handleUndo,
                onErase: viewModel.handleErase,
                onTogglePencil: viewModel.handleTogglePencil,
                onHint: viewModel.handleHint
            )

            NumberPadView(
                remainingCounts: viewModel.remainingCounts,
                pinnedNumber: viewModel.fixedMode.fixedNumber,
                onTap: viewModel.handleNumberTap(number:),
                onLongPress: viewModel.handleNumberLongPress(number:)
            )
        }
        .padding(.vertical, 8)
    }
}

#Preview {
    let container = try! ModelContainer(
        for: PuzzleProgress.self,
        GameRecord.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
    GameView(repository: SwiftDataGameProgressRepository(context: container.mainContext))
        .environment(AppSettings())
}
