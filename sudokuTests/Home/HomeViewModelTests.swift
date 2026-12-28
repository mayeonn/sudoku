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

        #expect(
            initial
                == HomePersistenceMembership(
                    progressIDs: ["older", "newer"],
                    recordIDs: ["record-a", "record-b"]
                ))
        #expect(
            initial
                != HomePersistenceMembership(
                    progressIDs: ["newer", "older", "inserted"],
                    recordIDs: ["record-a", "record-b"]
                ))
        #expect(
            initial
                != HomePersistenceMembership(
                    progressIDs: ["newer"],
                    recordIDs: ["record-a", "record-b"]
                ))
        #expect(
            initial
                != HomePersistenceMembership(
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

    @Test func refreshFinalizesCompletedRecordedAndFailedTerminalRows() {
        var completed = Self.state(puzzleID: "completed")
        completed.values[0] = completed.solutionBoard[0]
        completed.isCompleted = true
        completed.completedAt = Date(timeIntervalSince1970: 1_000)

        var alreadyRecorded = completed
        alreadyRecorded.attemptID = "already-recorded"
        alreadyRecorded.puzzleID = "already-recorded"
        alreadyRecorded.hasRecordedCompletion = true

        let failed = Self.state(puzzleID: "failed", isFailed: true)
        let progressRepository = FakeHomeProgressRepository(
            restored: RestoredGameProgresses(
                active: nil,
                terminal: [completed, alreadyRecorded, failed]
            )
        )
        let recordRepository = FakeHomeRecordRepository()
        let viewModel = HomeViewModel()

        viewModel.start(
            progressRepository: progressRepository,
            recordRepository: recordRepository,
            userID: nil
        )

        #expect(recordRepository.records.map(\.id) == [completed.attemptID])
        #expect(progressRepository.deleteCallCount == 3)
        #expect(progressRepository.restored.terminal.isEmpty)
        #expect(viewModel.restorableProgress == nil)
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
        // 문안은 현지화 키로 해석된다(10-4). 특정 언어 리터럴 대신 해석 결과와 비교한다.
        #expect(viewModel.newGameErrorMessage == String(localized: "home.error.newGameSaveFailed"))
    }

    @Test func dismissingSheetCancelsPreparationAndPreservesExistingContinueTarget() async throws {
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
        let started = CrossActorSignal()
        let release = CrossActorSignal()
        let cancellationObserved = CrossActorFlag()

        viewModel.presentDifficultySheet()
        viewModel.startNewGame(
            difficulty: .easy,
            mistakeLimit: 3,
            errorMode: .immediate,
            puzzleFactory: { _ in
                started.signal()
                do {
                    try await release.wait(timeoutSeconds: 5, "factory release timeout")
                    try Task.checkCancellation()
                    return Self.playablePuzzle()
                } catch is CancellationError {
                    cancellationObserved.set(true)
                    throw CancellationError()
                }
            }
        )
        let completion = viewModel.newGameCompletionTask
        try await started.wait(timeoutSeconds: 5, "factory start timeout")
        viewModel.dismissDifficultySheet()
        release.signal()
        await completion?.value

        #expect(cancellationObserved.get())
        #expect(progressRepository.replaceCallCount == 0)
        #expect(viewModel.restorableProgress?.puzzleID == "active")
        #expect(viewModel.preparedGameState == nil)
        #expect(!viewModel.isPreparingNewGame)
        #expect(!viewModel.isDifficultySheetPresented)
    }

    @Test func cancelledPreparationSuppressesPublishWhenFactoryIgnoresCancellation() async throws {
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
        let started = CrossActorSignal()
        let release = CrossActorSignal()

        viewModel.presentDifficultySheet()
        viewModel.startNewGame(
            difficulty: .easy,
            mistakeLimit: 3,
            errorMode: .immediate,
            puzzleFactory: { _ in
                started.signal()
                try await release.wait(timeoutSeconds: 5, "factory release timeout")
                return Self.playablePuzzle()
            }
        )
        let completion = viewModel.newGameCompletionTask
        try await started.wait(timeoutSeconds: 5, "factory start timeout")
        viewModel.dismissDifficultySheet()
        release.signal()
        await completion?.value

        #expect(progressRepository.replaceCallCount == 0)
        #expect(viewModel.restorableProgress?.puzzleID == "active")
        #expect(viewModel.preparedGameState == nil)
        #expect(viewModel.newGameErrorMessage == nil)
    }

    @Test func cancelledPreparationSuppressesLateOrdinaryFailure() async throws {
        let progressRepository = FakeHomeProgressRepository(
            restored: RestoredGameProgresses(active: Self.state(puzzleID: "active"), terminal: [])
        )
        let viewModel = HomeViewModel()
        viewModel.start(
            progressRepository: progressRepository,
            recordRepository: FakeHomeRecordRepository(),
            userID: nil
        )
        let started = CrossActorSignal()
        let release = CrossActorSignal()

        viewModel.presentDifficultySheet()
        viewModel.startNewGame(
            difficulty: .easy,
            mistakeLimit: 3,
            errorMode: .immediate,
            puzzleFactory: { _ in
                started.signal()
                try await release.wait(timeoutSeconds: 5, "factory release timeout")
                throw TestError.forced
            }
        )
        let completion = viewModel.newGameCompletionTask
        try await started.wait(timeoutSeconds: 5, "factory start timeout")
        viewModel.dismissDifficultySheet()
        release.signal()
        await completion?.value

        #expect(progressRepository.replaceCallCount == 0)
        #expect(viewModel.newGameErrorMessage == nil)
        #expect(viewModel.restorableProgress?.puzzleID == "active")
    }

    @Test func cancelledCompletionDoesNotClearNewPreparation() async throws {
        let progressRepository = FakeHomeProgressRepository(
            restored: RestoredGameProgresses(active: Self.state(puzzleID: "active"), terminal: [])
        )
        let viewModel = HomeViewModel()
        viewModel.start(
            progressRepository: progressRepository,
            recordRepository: FakeHomeRecordRepository(),
            userID: nil
        )
        let firstStarted = CrossActorSignal()
        let firstRelease = CrossActorSignal()
        let secondStarted = CrossActorSignal()
        let secondRelease = CrossActorSignal()
        let calls = CrossActorCounter()

        let factory: PuzzleFactory = { _ in
            if calls.incrementAndGet() == 1 {
                firstStarted.signal()
                try await firstRelease.wait(timeoutSeconds: 5, "first factory release timeout")
            } else {
                secondStarted.signal()
                try await secondRelease.wait(timeoutSeconds: 5, "second factory release timeout")
            }
            return Self.playablePuzzle()
        }

        viewModel.presentDifficultySheet()
        viewModel.startNewGame(
            difficulty: .easy,
            mistakeLimit: 3,
            errorMode: .immediate,
            puzzleFactory: factory
        )
        let firstCompletion = viewModel.newGameCompletionTask
        try await firstStarted.wait(timeoutSeconds: 5, "first factory start timeout")
        viewModel.dismissDifficultySheet()

        viewModel.presentDifficultySheet()
        viewModel.startNewGame(
            difficulty: .normal,
            mistakeLimit: nil,
            errorMode: .manual,
            puzzleFactory: factory
        )
        let secondCompletion = viewModel.newGameCompletionTask
        try await secondStarted.wait(timeoutSeconds: 5, "second factory start timeout")

        firstRelease.signal()
        await firstCompletion?.value
        #expect(viewModel.isPreparingNewGame)
        #expect(viewModel.newGameTask != nil)
        #expect(progressRepository.replaceCallCount == 0)

        secondRelease.signal()
        await secondCompletion?.value
        #expect(progressRepository.replaceCallCount == 1)
        #expect(viewModel.preparedGameState?.requestedDifficulty == .normal)
        #expect(viewModel.preparedGameState?.mistakeLimit == nil)
        #expect(viewModel.preparedGameState?.errorMode == .manual)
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

    func discardActiveProgresses() throws {
        restored = RestoredGameProgresses(active: nil, terminal: restored.terminal)
    }

    func deleteProgress(attemptID: String) throws {
        deleteCallCount += 1
        restored = RestoredGameProgresses(
            active: restored.active?.attemptID == attemptID ? nil : restored.active,
            terminal: restored.terminal.filter { $0.attemptID != attemptID }
        )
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

private struct HomeSignalTimeoutError: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

private final class CrossActorSignal: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)

    func signal() {
        semaphore.signal()
    }

    func wait(timeoutSeconds: TimeInterval, _ message: @autoclosure @escaping () -> String) async throws {
        let didSignal = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(
                    returning: self.semaphore.wait(timeout: .now() + timeoutSeconds) == .success
                )
            }
        }
        guard didSignal else { throw HomeSignalTimeoutError(message: message()) }
    }
}

private final class CrossActorCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func incrementAndGet() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}

private final class CrossActorFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func set(_ newValue: Bool) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
