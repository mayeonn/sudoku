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
            userID: nil,
            legacyErrorMode: .immediate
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
            userID: nil,
            legacyErrorMode: .immediate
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
}

@MainActor
private final class FakeHomeProgressRepository: GameProgressRepository {
    var restored: RestoredGameProgresses
    var loadError: (any Error)?
    var saveError: (any Error)?
    private(set) var loadCallCount = 0
    private(set) var saveCallCount = 0
    private(set) var deleteCallCount = 0

    init(restored: RestoredGameProgresses) {
        self.restored = restored
    }

    func loadProgresses(legacyErrorMode: GameErrorMode) throws -> RestoredGameProgresses {
        loadCallCount += 1
        if let loadError { throw loadError }
        return restored
    }

    func saveProgress(_ state: GameState) throws {
        saveCallCount += 1
        if let saveError { throw saveError }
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
