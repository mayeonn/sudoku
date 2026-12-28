import SwiftUI

struct HomeView: View {
    @Environment(LocalGameStores.self) private var localStores
    @Environment(AppSettings.self) private var settings
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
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
                Spacer()

                VStack(spacing: 4) {
                    Image(systemName: "trophy.fill")
                        .font(.title2)
                        .foregroundStyle(AppPalette.accent)
                        .padding(.bottom, 4)
                    Text("home.highestScore")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    highestScoreText
                        .font(.title2.bold())
                        .accessibilityIdentifier("home_highest_score")
                }
                .frame(maxWidth: .infinity)
                .appCard()

                if !viewModel.isLoadingProgress,
                    let restorableProgress = viewModel.restorableProgress
                {
                    Button {
                        session.presentGame(restorableProgress)
                    } label: {
                        VStack(spacing: 5) {
                            Text("home.continue")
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
                    .accessibilityLabel(
                        Text(
                            "home.continue.a11y \(restorableProgress.requestedDifficulty.presentation.title) \(ElapsedTimeFormatter.string(seconds: restorableProgress.elapsedSeconds))"
                        )
                    )
                    .accessibilityIdentifier("continue_game")
                }

                if let message = viewModel.progressLoadErrorMessage {
                    HStack(spacing: 8) {
                        Text(message)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("common.retry", action: viewModel.refresh)
                    }
                    .font(.footnote)
                    .accessibilityIdentifier("home_progress_load_error")
                }

                if let bankSetupErrorMessage {
                    HStack(spacing: 8) {
                        Text(bankSetupErrorMessage)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let onRetryBankSetup {
                            Button("common.retry", action: onRetryBankSetup)
                        }
                    }
                    .font(.footnote)
                }

                Button {
                    viewModel.presentDifficultySheet()
                } label: {
                    Text("home.newGame")
                        .font(AppTypography.primaryAction)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: AppStyle.controlCornerRadius))
                .disabled(puzzleFactory == nil || viewModel.isPreparingNewGame)
                .accessibilityIdentifier("start_game")

                Spacer()
                Spacer()
                Spacer()
            }
            // 카드·버튼이 공유하던 가로 여백(40pt)을 요소마다 반복하지 않고 컬럼에 한 번 적용한다.
            // readableContentWidth가 넓은 화면에서 컬럼을 가운데로 모으므로 iPad에서 버튼이
            // 끝까지 늘어나지 않는다.
            .padding(.horizontal, 40)
            .readableContentWidth()
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical, alignment: .center)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(AppPalette.background.ignoresSafeArea())
        .navigationTitle(Text(verbatim: "Sudoku"))
        .task(id: localStores.membershipRevision) {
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

    // `@ViewBuilder`를 쓰면 분기가 `_ConditionalContent`가 되어 선언한 `Text` 타입과 어긋난다.
    // 세 분기가 모두 `Text`이므로 명시적 return으로 `Text`를 유지한다(호출부가 Text 전용 수식어를 쓴다).
    private var highestScoreText: Text {
        if viewModel.didFailHighestScore {
            return Text("home.highestScore.loadFailed")
        } else if let score = viewModel.highestScore {
            return Text(verbatim: String(score))
        } else {
            return Text(verbatim: "-")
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
                Text("home.difficulty.title")
                    .font(.title3.weight(.bold))
                Text("home.difficulty.subtitle")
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
                ProgressView("home.preparingNewGame")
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

    private func start() {
        viewModel.start(
            progressStore: localStores.makeProgressStore(),
            recordStore: localStores.makeRecordStore()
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
    .localGameStores(.preview())
}
