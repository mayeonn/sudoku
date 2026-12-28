// HomeViewModelTests.swift
// sudokuTests

import Foundation
import Testing
@testable import sudoku

@MainActor
struct HomeViewModelTests {
    @Test func membershipIgnoresUpdatesAndOrderingButDetectsInsertAndDelete() {
        let initial = HomePersistenceMembership(
            progressIDs: ["newer", "older"],
            recordIDs: ["record-b", "record-a"]
        )

        #expect(initial == HomePersistenceMembership(
            progressIDs: ["older", "newer"],
            recordIDs: ["record-a", "record-b"]
        ))
        #expect(initial != HomePersistenceMembership(
            progressIDs: ["newer", "older", "inserted"],
            recordIDs: ["record-a", "record-b"]
        ))
        #expect(initial != HomePersistenceMembership(
            progressIDs: ["newer"],
            recordIDs: ["record-a", "record-b"]
        ))
        #expect(initial != HomePersistenceMembership(
            progressIDs: ["newer", "older"],
            recordIDs: ["record-a", "record-b", "record-c"]
        ))
    }

    @Test func persistentTerminalSaveFailureIsAttemptedOncePerRefresh() {
        let terminal = Self.state(puzzleID: "terminal", isFailed: true)
        let progressRepository = FakeHomeProgressRepository(
            restored: RestoredGameProgresses(active: nil, terminal: [terminal])
        )
        progressRepository.saveError = TestError.forced
        let recordRepository = FakeHomeRecordRepository()
        let viewModel = HomeViewModel()

        viewModel.start(
            progressRepository: progressRepository,
            recordRepository: recordRepository,
            userID: nil
        )

        #expect(progressRepository.loadCallCount == 2)
        #expect(progressRepository.saveCallCount == 1)
        #expect(progressRepository.deleteCallCount == 0)
        #expect(viewModel.progressLoadErrorMessage == nil)
    }

    @Test func progressFailurePreservesContinueAndExplicitRetryRecovers() {
        let active = Self.state(puzzleID: "active")
        let progressRepository = FakeHomeProgressRepository(
            restored: RestoredGameProgresses(active: active, terminal: [])
        )
        let recordRepository = FakeHomeRecordRepository()
        let viewModel = HomeViewModel()
        viewModel.start(
            progressRepository: progressRepository,
            recordRepository: recordRepository,
            userID: nil
        )
        #expect(viewModel.restorableProgress?.puzzleID == "active")

        progressRepository.loadError = TestError.forced
        viewModel.refresh()

        #expect(viewModel.restorableProgress?.puzzleID == "active")
        #expect(viewModel.progressLoadErrorMessage != nil)

        progressRepository.loadError = nil
        progressRepository.restored = RestoredGameProgresses(active: nil, terminal: [])
        viewModel.refresh()

        #expect(viewModel.restorableProgress == nil)
        #expect(viewModel.progressLoadErrorMessage == nil)
    }

    @Test func newGameClaimsOnceReplacesProgressAndPublishesDestination() async {
        let active = Self.state(puzzleID: "active")
        let progressRepository = FakeHomeProgressRepository(
            restored: RestoredGameProgresses(active: active, terminal: [])
        )
        let viewModel = HomeViewModel()
        viewModel.start(
            progressRepository: progressRepository,
            recordRepository: FakeHomeRecordRepository(),
            userID: nil
        )
        let probe = PuzzleFactoryProbe(puzzle: Self.playablePuzzle())

        viewModel.presentDifficultySheet()
        viewModel.startNewGame(
            difficulty: .normal,
            mistakeLimit: nil,
            errorMode: .manual,
            puzzleFactory: { difficulty in await probe.make(difficulty: difficulty) }
        )
        // 준비 중 두 번째 선택은 무시되어야 한다.
        viewModel.startNewGame(
            difficulty: .hard,
            mistakeLimit: 3,
            errorMode: .immediate,
            puzzleFactory: { difficulty in await probe.make(difficulty: difficulty) }
        )
        await viewModel.waitForNewGamePreparation()

        #expect(await probe.callCount == 1)
        #expect(progressRepository.replaceCallCount == 1)
        #expect(viewModel.preparedGameState?.requestedDifficulty == .normal)
        #expect(viewModel.preparedGameState?.mistakeLimit == nil)
        #expect(viewModel.preparedGameState?.errorMode == .manual)
        #expect(viewModel.restorableProgress?.attemptID == viewModel.preparedGameState?.attemptID)
        #expect(!viewModel.isDifficultySheetPresented)
    }

    @Test func newGameFailurePreservesExistingContinueTarget() async {
        let active = Self.state(puzzleID: "active")
        let progressRepository = FakeHomeProgressRepository(
            restored: RestoredGameProgresses(active: active, terminal: [])
        )
        let viewModel = HomeViewModel()
        viewModel.start(
            progressRepository: progressRepository,
            recordRepository: FakeHomeRecordRepository(),
            userID: nil
        )

        viewModel.presentDifficultySheet()
        viewModel.startNewGame(
            difficulty: .easy,
            mistakeLimit: 3,
            errorMode: .immediate,
            puzzleFactory: { _ in throw TestError.forced }
        )
        await viewModel.waitForNewGamePreparation()

        #expect(progressRepository.replaceCallCount == 0)
        #expect(viewModel.restorableProgress?.puzzleID == "active")
        #expect(viewModel.preparedGameState == nil)
        #expect(viewModel.newGameErrorMessage != nil)
        #expect(viewModel.isDifficultySheetPresented)
    }

    @Test func replacementFailurePreservesExistingContinueTarget() async {
        let active = Self.state(puzzleID: "active")
        let progressRepository = FakeHomeProgressRepository(
            restored: RestoredGameProgresses(active: active, terminal: [])
        )
        progressRepository.replaceError = TestError.forced
        let viewModel = HomeViewModel()
        viewModel.start(
            progressRepository: progressRepository,
            recordRepository: FakeHomeRecordRepository(),
            userID: nil
        )

        viewModel.presentDifficultySheet()
        viewModel.startNewGame(
            difficulty: .easy,
            mistakeLimit: 3,
            errorMode: .immediate,
            puzzleFactory: { _ in Self.playablePuzzle() }
        )
        await viewModel.waitForNewGamePreparation()

        #expect(progressRepository.replaceCallCount == 1)
        #expect(viewModel.restorableProgress?.puzzleID == "active")
        #expect(viewModel.preparedGameState == nil)
        #expect(viewModel.newGameErrorMessage == "새 게임을 저장하지 못했습니다.")
    }

    @Test func dismissingSheetCancelsPreparationAndPreservesExistingContinueTarget() async {
        let active = Self.state(puzzleID: "active")
        let progressRepository = FakeHomeProgressRepository(
            restored: RestoredGameProgresses(active: active, terminal: [])
        )
        let viewModel = HomeViewModel()
        viewModel.start(
            progressRepository: progressRepository,
            recordRepository: FakeHomeRecordRepository(),
            userID: nil
        )

        viewModel.presentDifficultySheet()
        viewModel.startNewGame(
            difficulty: .easy,
            mistakeLimit: 3,
            errorMode: .immediate,
            puzzleFactory: { _ in
                try await Task.sleep(for: .seconds(60))
                return Self.playablePuzzle()
            }
        )
        let task = viewModel.newGameTask
        viewModel.dismissDifficultySheet()
        _ = await task?.value

        #expect(progressRepository.replaceCallCount == 0)
        #expect(viewModel.restorableProgress?.puzzleID == "active")
        #expect(viewModel.preparedGameState == nil)
        #expect(!viewModel.isPreparingNewGame)
        #expect(!viewModel.isDifficultySheetPresented)
    }

    @Test func continuingRestoredGameNeverCallsPuzzleFactory() async {
        let active = Self.state(puzzleID: "active")
        let progressRepository = FakeHomeProgressRepository(
            restored: RestoredGameProgresses(active: active, terminal: [])
        )
        let probe = PuzzleFactoryProbe(puzzle: Self.playablePuzzle())
        let model = GameViewModel(
            requestedDifficulty: active.requestedDifficulty,
            restoredState: active,
            progressRepository: progressRepository,
            recordRepository: FakeHomeRecordRepository(),
            puzzleFactory: { difficulty in await probe.make(difficulty: difficulty) }
        )

        model.startIfNeeded()

        #expect(await probe.callCount == 0)
        #expect(model.generationTask == nil)
        #expect(model.state?.attemptID == active.attemptID)
    }

    private static func state(puzzleID: String, isFailed: Bool = false) -> GameState {
        let solution = (0..<81).map { index in
            let row = index / 9
            let column = index % 9
            return ((row * 3 + row / 3 + column) % 9) + 1
        }
        var puzzle = solution.map(Optional.some)
        puzzle[0] = nil
        return GameState(
            puzzleID: puzzleID,
            requestedDifficulty: .easy,
            difficulty: .easy,
            puzzleBoard: puzzle,
            solutionBoard: solution,
            isGiven: puzzle.map { $0 != nil },
            requiresGuessing: false,
            isFailed: isFailed
        )
    }

    nonisolated private static func playablePuzzle() -> PlayablePuzzle {
        let solution = (0..<81).map { index in
            let row = index / 9
            let column = index % 9
            return ((row * 3 + row / 3 + column) % 9) + 1
        }
        let puzzle = solution.enumerated().map { index, value in
            Cell(value: index == 0 ? nil : value, isGiven: index != 0)
        }
        return PlayablePuzzle(
            puzzle: Board(cells: puzzle),
            solution: Board(cells: solution.map { Cell(value: $0, isGiven: true) }),
            difficulty: .easy,
            requiresGuessing: false,
            skeletonID: "fixture-skeleton"
        )
    }
}

@MainActor
private final class FakeHomeProgressRepository: GameProgressRepository {
    var restored: RestoredGameProgresses
    var loadError: (any Error)?
    var saveError: (any Error)?
    var replaceError: (any Error)?
    private(set) var loadCallCount = 0
    private(set) var saveCallCount = 0
    private(set) var deleteCallCount = 0
    private(set) var replaceCallCount = 0

    init(restored: RestoredGameProgresses) {
        self.restored = restored
    }

    func loadProgresses() throws -> RestoredGameProgresses {
        loadCallCount += 1
        if let loadError { throw loadError }
        return restored
    }

    func saveProgress(_ state: GameState) throws {
        saveCallCount += 1
        if let saveError { throw saveError }
    }

    func replaceActiveProgress(with state: GameState) throws {
        replaceCallCount += 1
        if let replaceError { throw replaceError }
        restored = RestoredGameProgresses(active: state, terminal: restored.terminal)
    }

    func deleteProgress(attemptID: String) throws {
        deleteCallCount += 1
    }
}

@MainActor
private final class FakeHomeRecordRepository: GameRecordRepository {
    var records: [CompletedGameRecord] = []

    func save(_ record: CompletedGameRecord) throws {
        records.append(record)
    }

    func fetchAll() throws -> [CompletedGameRecord] {
        records
    }
}

private enum TestError: Error {
    case forced
}

private actor PuzzleFactoryProbe {
    private(set) var callCount = 0
    let puzzle: PlayablePuzzle

    init(puzzle: PlayablePuzzle) {
        self.puzzle = puzzle
    }

    func make(difficulty: Difficulty) -> PlayablePuzzle {
        callCount += 1
        return puzzle
    }
}
