import Foundation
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
    /// 뱅크 import·보충 lifecycle 소유자(6-3b). 전용 ModelContext는 coordinator가 만들고,
    /// Home은 여러 자식(GameView)이 하나의 refill worker 참조를 공유하도록 수명만 보유한다.
    @State private var bankCoordinator: PuzzleBankCoordinator?
    @State private var bankSetupErrorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()

                VStack(spacing: 4) {
                    Text("전체 최고 점수")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(viewModel.didFailHighestScore ? "불러오기 실패" : viewModel.highestScore.map { String($0) } ?? "-")
                        .font(.title2.bold())
                        .accessibilityIdentifier("home_highest_score")
                }

                if let restorableProgress = viewModel.restorableProgress {
                    NavigationLink {
                        gameView(
                            requestedDifficulty: restorableProgress.requestedDifficulty,
                            restoredState: restorableProgress)
                    } label: {
                        Text("계속하기")
                            .font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal, 40)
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

                Text("새 게임")
                    .font(.headline)

                if let bankSetupErrorMessage {
                    HStack(spacing: 8) {
                        Text(bankSetupErrorMessage)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("다시 시도") {
                            Task { await setUpBankIfNeeded() }
                        }
                    }
                    .font(.footnote)
                    .padding(.horizontal, 40)
                }

                ForEach(Difficulty.allCases, id: \.self) { difficulty in
                    NavigationLink {
                        gameView(requestedDifficulty: difficulty, restoredState: nil)
                    } label: {
                        Text(difficulty.displayName)
                            .font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal, 40)
                    .disabled(!isUITesting && bankCoordinator == nil)
                    .accessibilityIdentifier(difficulty == .easy ? "start_game" : "start_game_\(difficulty.rawValue)")
                }

                Spacer()
            }
            .navigationTitle("Sudoku")
            .task(id: persistenceMembership) {
                start()
            }
            .task {
                await setUpBankIfNeeded()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    viewModel.refresh()
                    bankCoordinator?.startRefillIfNeeded()
                } else if phase == .background, let bankCoordinator {
                    Task { await bankCoordinator.cancelRefillAndWait() }
                }
            }
        }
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
            userID: session.userId,
            legacyErrorMode: GameErrorMode.from(settings.errorMode)
        )
    }

    /// 뱅크 번들을 최초 1회 멱등 import하고 보충을 시작한다. UI 테스트 빌드는 뱅크를
    /// 쓰지 않으므로(결정적 fixture puzzleFactory) 건드리지 않는다.
    private func setUpBankIfNeeded() async {
        guard !isUITesting, bankCoordinator == nil else { return }
        let coordinator = PuzzleBankCoordinator(container: modelContext.container)
        guard let bundle = Self.loadBundledPuzzleBank() else {
            bankSetupErrorMessage = "퍼즐 데이터를 불러오지 못했습니다."
            return
        }
        do {
            try coordinator.importBundleIfNeeded(bundle: bundle)
        } catch {
            bankSetupErrorMessage = "퍼즐 데이터를 준비하지 못했습니다."
            return
        }
        bankCoordinator = coordinator
        bankSetupErrorMessage = nil
        coordinator.startRefillIfNeeded()
    }

    private static func loadBundledPuzzleBank() -> PuzzleBankBundleDocument? {
        guard let url = Bundle.main.url(forResource: "PuzzleBank", withExtension: "json"),
            let data = try? Data(contentsOf: url)
        else { return nil }
        return try? JSONDecoder().decode(PuzzleBankBundleDocument.self, from: data)
    }

    private func gameView(requestedDifficulty: Difficulty, restoredState: GameState?) -> some View {
        GameView(
            requestedDifficulty: requestedDifficulty,
            restoredState: restoredState,
            progressRepository: progressRepository,
            recordRepository: recordRepository,
            errorMode: settings.errorMode,
            errorLimitEnabled: isUITesting ? false : settings.errorLimitEnabled,
            userID: session.userId,
            puzzleFactory: puzzleFactory
        )
    }

    /// 뱅크 기반 서브 계약(6-3b). UI 테스트는 결정적 fixture를 유지해야 하므로 뱅크를
    /// 거치지 않는다 — foreground 생성 fallback을 만들지 않는 것(9-2절)과 별개로, 테스트
    /// 결정성 자체가 이 조건이다.
    ///
    /// 클로저 타입 자체는 `@MainActor`가 아니다(`GameViewModel.puzzleFactory` 문서 참조) —
    /// `startIfNeeded()`의 `Task.detached` worker가 이 클로저를 MainActor 밖에서 호출해야 하는
    /// 6-3a 불변식을 지키기 위해서다. SwiftData 접근은 MainActor 격리된 coordinator 메서드를
    /// `await`하는 지점에서만 hop한다.
    private var puzzleFactory: @Sendable (Difficulty) async throws -> GeneratedPuzzle {
        if isUITesting {
            return { difficulty in Self.uiTestPuzzle(difficulty: difficulty) }
        }
        let coordinator = bankCoordinator
        return { difficulty in
            guard let coordinator else {
                throw PuzzleBankUnavailableError.temporarilyUnavailable
            }
            return try await coordinator.serve(difficulty: difficulty)
        }
    }

    private var isUITesting: Bool {
        ProcessInfo.processInfo.environment["SUDOKU_UI_TESTING"] == "1"
    }

    nonisolated private static func uiTestPuzzle(difficulty: Difficulty) -> GeneratedPuzzle {
        let solutionValues = (0..<81).map { index in
            let row = index / 9
            let column = index % 9
            return ((row * 3 + row / 3 + column) % 9) + 1
        }
        // Keep GameInputUITests stable: central cells are editable, 5 has at
        // least three remaining placements, and 7 has at least one.
        let emptyIndices: Set<Int> = [4, 6, 10, 25, 39, 40, 41, 42]
        let puzzleCells = solutionValues.enumerated().map { index, value in
            Cell(value: emptyIndices.contains(index) ? nil : value, isGiven: !emptyIndices.contains(index))
        }
        let solutionCells = solutionValues.map { Cell(value: $0, isGiven: true) }
        return GeneratedPuzzle(
            puzzle: Board(cells: puzzleCells),
            solution: Board(cells: solutionCells),
            difficulty: difficulty,
            analysis: DifficultyAnalysis(
                difficulty: difficulty,
                techniqueCounts: [:],
                totalSteps: 0,
                highestTechnique: nil,
                outcome: .solvedLogically
            )
        )
    }
}

#Preview {
    HomeView()
        .environment(AppSession())
        .environment(AppSettings())
        .modelContainer(for: [PuzzleProgress.self, GameRecord.self, PuzzleBankEntry.self], inMemory: true)
}
