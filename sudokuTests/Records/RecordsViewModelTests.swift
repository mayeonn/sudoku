// RecordsViewModelTests.swift
// sudokuTests

import Foundation
import Testing

@testable import sudoku

@MainActor
struct RecordsViewModelTests {
    @Test func repositoryFailureThenRetryLoadsPopulatedSummary() throws {
        let repository = FakeRecordsRepository()
        repository.fetchError = TestRecordsError.forced
        let viewModel = RecordsViewModel(notificationCenter: NotificationCenter())

        viewModel.start(repository: repository)
        #expect(viewModel.loadState == .failed("기록을 불러오지 못했습니다."))

        repository.fetchError = nil
        repository.records = [Self.record(id: "completed")]
        viewModel.refresh()

        let summary = try Self.loadedSummary(from: viewModel.loadState)
        #expect(summary.statistics.first { $0.difficulty == .easy }?.completionCount == 1)
        #expect(repository.fetchCallCount == 2)
    }

    @Test func repeatedStartRefreshAndSceneActivationReplacePopulatedAndEmptyStates() throws {
        let repository = FakeRecordsRepository()
        repository.records = [Self.record(id: "first")]
        let viewModel = RecordsViewModel(notificationCenter: NotificationCenter())

        viewModel.start(repository: repository)
        #expect(try Self.loadedSummary(from: viewModel.loadState).statistics[0].completionCount == 1)

        repository.records = []
        viewModel.start(repository: repository)
        let empty = try Self.loadedSummary(from: viewModel.loadState)
        #expect(empty.statistics.allSatisfy { $0.completionCount == 0 })
        #expect(empty.weeklyRecords.isEmpty)

        repository.records = [Self.record(id: "second"), Self.record(id: "third")]
        viewModel.refresh()
        #expect(try Self.loadedSummary(from: viewModel.loadState).statistics[0].completionCount == 2)

        repository.records = []
        viewModel.sceneBecameActive()
        #expect(try Self.loadedSummary(from: viewModel.loadState).statistics[0].completionCount == 0)
        #expect(repository.fetchCallCount == 4)
    }

    @Test func calendarAndTimeZoneNotificationsReloadWithoutDuplicateSubscriptions() async {
        let center = NotificationCenter()
        let repository = FakeRecordsRepository()
        let viewModel = RecordsViewModel(notificationCenter: center)

        viewModel.start(repository: repository)
        viewModel.start(repository: repository)
        #expect(repository.fetchCallCount == 2)

        center.post(name: Notification.Name.NSCalendarDayChanged, object: nil)
        await Self.waitForFetchCount(3, repository: repository)
        #expect(repository.fetchCallCount == 3)

        center.post(name: Notification.Name.NSSystemTimeZoneDidChange, object: nil)
        await Self.waitForFetchCount(4, repository: repository)
        #expect(repository.fetchCallCount == 4)
    }

    private static func loadedSummary(from state: RecordsViewModel.LoadState) throws -> PersonalRecordsSummary {
        guard case .loaded(let summary) = state else { throw TestRecordsError.unexpectedState }
        return summary
    }

    private static func waitForFetchCount(
        _ expected: Int,
        repository: FakeRecordsRepository
    ) async {
        for _ in 0..<20 where repository.fetchCallCount < expected {
            await Task.yield()
        }
    }

    private static func record(id: String) -> CompletedGameRecord {
        CompletedGameRecord(
            id: id,
            puzzleID: id,
            difficulty: .easy,
            elapsedSeconds: 60,
            mistakeCount: 0,
            hintsUsed: 0,
            completedAt: Date(),
            requiresGuessing: false,
            userID: nil,
            score: 100
        )
    }
}

@MainActor
private final class FakeRecordsRepository: GameRecordRepository {
    var records: [CompletedGameRecord] = []
    var fetchError: (any Error)?
    private(set) var fetchCallCount = 0

    func save(_ record: CompletedGameRecord) throws {
        records.append(record)
    }

    func fetchAll() throws -> [CompletedGameRecord] {
        fetchCallCount += 1
        if let fetchError { throw fetchError }
        return records
    }
}

private enum TestRecordsError: Error {
    case forced
    case unexpectedState
}
