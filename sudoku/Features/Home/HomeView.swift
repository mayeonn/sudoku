import Foundation
import SwiftData
import SwiftUI

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings
    @Environment(AppSession.self) private var session
    @Query(sort: \PuzzleProgress.updatedAt, order: .reverse) private var progressItems: [PuzzleProgress]

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()

                if let restorableProgress {
                    NavigationLink {
                        gameView(requestedDifficulty: restorableProgress.requestedDifficulty, restoredState: restorableProgress.state)
                    } label: {
                        Text("계속하기")
                            .font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal, 40)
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
            .task {
                cleanupHiddenTerminalProgress()
            }
        }
    }

    private var restorableProgress: (requestedDifficulty: Difficulty, state: GameState)? {
        for progress in progressItems {
            guard
                let state = try? JSONDecoder().decode(GameStateSnapshot.self, from: progress.snapshotData).restoreState()
            else { continue }
            guard !state.isFailed, !state.isCompleted else { continue }
            return (state.requestedDifficulty, state)
        }
        return nil
    }

    private var repository: SwiftDataGameProgressRepository {
        SwiftDataGameProgressRepository(context: modelContext)
    }

    private func cleanupHiddenTerminalProgress() {
        for progress in progressItems {
            guard
                var state = try? JSONDecoder().decode(GameStateSnapshot.self, from: progress.snapshotData).restoreState(),
                state.isFailed || state.isCompleted
            else { continue }
            do {
                if state.isCompleted, !state.hasRecordedCompletion {
                    try repository.recordCompletion(state, userID: session.userId, score: 0)
                    state.hasRecordedCompletion = true
                }
                try repository.deleteProgress(puzzleID: state.puzzleID)
            } catch {
                if state.isCompleted, state.hasRecordedCompletion {
                    try? repository.saveProgress(state)
                }
            }
        }
    }

    private func gameView(requestedDifficulty: Difficulty, restoredState: GameState?) -> some View {
        GameView(
            requestedDifficulty: requestedDifficulty,
            restoredState: restoredState,
            repository: repository,
            errorMode: settings.errorMode,
            errorLimitEnabled: isUITesting ? false : settings.errorLimitEnabled,
            userID: session.userId,
            puzzleFactory: puzzleFactory
        )
    }

    private var puzzleFactory: @Sendable (Difficulty) throws -> GeneratedPuzzle {
        if isUITesting {
            return Self.uiTestPuzzle(difficulty:)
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
