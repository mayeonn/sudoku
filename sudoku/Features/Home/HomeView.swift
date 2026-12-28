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
                    .accessibilityIdentifier(difficulty == .easy ? "start_game" : "start_game_\(difficulty.rawValue)")
                }

                Spacer()
            }
            .navigationTitle("Sudoku")
            .task(id: persistenceMembership) {
                start()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { viewModel.refresh() }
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
            userID: session.userId
        )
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

    private var puzzleFactory: @Sendable (Difficulty) throws -> GeneratedPuzzle {
        if isUITesting {
            return { difficulty in Self.uiTestPuzzle(difficulty: difficulty) }
        }
        return { try PuzzleGenerator.generate(difficulty: $0) }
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
        .modelContainer(for: [PuzzleProgress.self, GameRecord.self], inMemory: true)
}
