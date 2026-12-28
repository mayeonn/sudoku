import SwiftData
import SwiftUI

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \PuzzleProgress.updatedAt, order: .reverse) private var progressItems: [PuzzleProgress]
    @Query private var recordItems: [GameRecord]
    @State private var viewModel = HomeViewModel()

    private let puzzleFactory: PuzzleFactory?
    private let bankSetupErrorMessage: String?
    private let onRetryBankSetup: (() -> Void)?

    init(
        puzzleFactory: PuzzleFactory? = nil,
        bankSetupErrorMessage: String? = nil,
        onRetryBankSetup: (() -> Void)? = nil
    ) {
        self.puzzleFactory = puzzleFactory
        self.bankSetupErrorMessage = bankSetupErrorMessage
        self.onRetryBankSetup = onRetryBankSetup
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Spacer()

                VStack(spacing: 4) {
                    Image(systemName: "trophy.fill")
                        .font(.title2)
                        .foregroundStyle(AppPalette.accent)
                        .padding(.bottom, 4)
                    Text("전체 최고 점수")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(
                        viewModel.didFailHighestScore
                            ? "불러오기 실패" : viewModel.highestScore.map { String($0) } ?? "-"
                    )
                    .font(.title2.bold())
                    .accessibilityIdentifier("home_highest_score")
                }
                .frame(maxWidth: .infinity)
                .appCard()
                .padding(.horizontal, 40)

                if !viewModel.isLoadingProgress,
                    let restorableProgress = viewModel.restorableProgress
                {
                    Button {
                        session.presentGame(restorableProgress)
                    } label: {
                        VStack(spacing: 5) {
                            Text("계속하기")
                                .font(AppTypography.primaryAction)

                            HStack(spacing: 16) {
                                Label(
                                    restorableProgress.requestedDifficulty.presentation.title,
                                    systemImage: restorableProgress.requestedDifficulty.presentation.symbolName
                                )
                                Label(
                                    ElapsedTimeFormatter.string(seconds: restorableProgress.elapsedSeconds),
                                    systemImage: "clock.fill"
                                )
                            }
                            .font(AppTypography.metadata)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: AppStyle.controlCornerRadius))
                    .padding(.horizontal, 40)
                    .accessibilityLabel(
                        "계속하기, \(restorableProgress.requestedDifficulty.presentation.title), 진행 시간 \(ElapsedTimeFormatter.string(seconds: restorableProgress.elapsedSeconds))"
                    )
                    .accessibilityIdentifier("continue_game")
                }

                if let message = viewModel.progressLoadErrorMessage {
                    HStack(spacing: 8) {
                        Text(message)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("다시 시도", action: viewModel.refresh)
                    }
                    .font(.footnote)
                    .padding(.horizontal, 40)
                    .accessibilityIdentifier("home_progress_load_error")
                }

                if let bankSetupErrorMessage {
                    HStack(spacing: 8) {
                        Text(bankSetupErrorMessage)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let onRetryBankSetup {
                            Button("다시 시도", action: onRetryBankSetup)
                        }
                    }
                    .font(.footnote)
                    .padding(.horizontal, 40)
                }

                Button {
                    viewModel.presentDifficultySheet()
                } label: {
                    Text("새 게임")
                        .font(AppTypography.primaryAction)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: AppStyle.controlCornerRadius))
                .padding(.horizontal, 40)
                .disabled(puzzleFactory == nil || viewModel.isPreparingNewGame)
                .accessibilityIdentifier("start_game")

                Spacer()
            }
            .containerRelativeFrame(.vertical, alignment: .center)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(AppPalette.background.ignoresSafeArea())
        .navigationTitle("Sudoku")
        .task(id: persistenceMembership) {
            start()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                viewModel.refresh()
            }
        }
        .sheet(isPresented: difficultySheetBinding, onDismiss: viewModel.dismissDifficultySheet) {
            difficultySheet
                .presentationDetents([.height(330)])
                .presentationDragIndicator(.visible)
                .presentationBackground(AppPalette.background)
        }
        .onChange(of: viewModel.preparedGameState?.attemptID) { _, attemptID in
            guard attemptID != nil, let state = viewModel.preparedGameState else { return }
            session.presentGame(state)
            viewModel.clearPreparedGameDestination()
        }
        .onChange(of: session.activeGame?.id) { _, activeGameID in
            if activeGameID == nil {
                viewModel.refresh()
            }
        }
        .onChange(of: session.pendingHomeIntent?.id, initial: true) { _, _ in
            consumePendingHomeIntent()
        }
        .onChange(of: puzzleFactory != nil) { _, isAvailable in
            if isAvailable {
                consumePendingHomeIntent()
            }
        }
    }

    private var difficultySheetBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isDifficultySheetPresented },
            set: { isPresented in
                if !isPresented { viewModel.dismissDifficultySheet() }
            }
        )
    }

    private var difficultySheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("난이도 선택")
                    .font(.title3.weight(.bold))
                Text("새 게임에서 사용할 난이도를 골라주세요.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 4)

            ForEach(Difficulty.allCases, id: \.self) { difficulty in
                Button {
                    startNewGame(difficulty: difficulty)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: difficulty.presentation.symbolName)
                            .frame(width: 22)
                        Text(difficulty.presentation.title)
                            .font(.body.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 18)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(
                        AppPalette.cardSurface,
                        in: RoundedRectangle(cornerRadius: AppStyle.controlCornerRadius)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: AppStyle.controlCornerRadius)
                            .stroke(AppPalette.divider, lineWidth: 0.75)
                    }
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isPreparingNewGame)
                .accessibilityIdentifier("start_game_\(difficulty.rawValue)")
            }

            if viewModel.isPreparingNewGame {
                ProgressView("새 게임 준비 중")
            } else if let message = viewModel.newGameErrorMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
    }

    private var persistenceMembership: HomePersistenceMembership {
        HomePersistenceMembership(
            progressIDs: progressItems.map(\.id),
            recordIDs: recordItems.map(\.id)
        )
    }

    private var progressRepository: SwiftDataGameProgressRepository {
        SwiftDataGameProgressRepository(context: modelContext)
    }

    private var recordRepository: SwiftDataGameRecordRepository {
        SwiftDataGameRecordRepository(context: modelContext)
    }

    private func start() {
        viewModel.start(
            progressRepository: progressRepository,
            recordRepository: recordRepository,
            userID: session.userId
        )
    }

    private func consumePendingHomeIntent() {
        guard
            let intent = session.pendingHomeIntent,
            intent.kind == .presentNewGameDifficulty,
            puzzleFactory != nil,
            viewModel.presentDifficultySheet()
        else { return }
        session.consumeHomeIntent(id: intent.id)
    }

    private func startNewGame(difficulty: Difficulty) {
        guard let puzzleFactory else { return }
        let factory: PuzzleFactory = { difficulty in
            try await puzzleFactory(difficulty)
        }
        viewModel.startNewGame(
            difficulty: difficulty,
            mistakeLimit: settings.errorLimitEnabled ? 3 : nil,
            errorMode: GameErrorMode.from(settings.errorMode),
            puzzleFactory: factory
        )
    }
}

#Preview("홈") {
    HomeView(
        puzzleFactory: { difficulty in AppPuzzleFixtures.make(difficulty: difficulty) }
    )
    .environment(AppSession())
    .environment(AppSettings.transient())
    .modelContainer(
        for: [PuzzleProgress.self, GameRecord.self, PuzzleBankEntry.self, PuzzleBankState.self],
        inMemory: true
    )
}
