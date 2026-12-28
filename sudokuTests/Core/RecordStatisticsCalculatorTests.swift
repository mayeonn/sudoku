// RecordStatisticsCalculatorTests.swift
// sudokuTests

import Foundation
import SwiftData
import Testing

@testable import sudoku

struct RecordStatisticsCalculatorTests {
    @Test func allTimeStatisticsIncludePreviousWeeksButWeeklyListDoesNot() throws {
        let calendar = calendar(timeZone: "Asia/Seoul")
        let now = date(2026, 9, 23, 12, calendar: calendar)
        let previous = record(
            id: "old", difficulty: .easy, score: 900, elapsed: 100,
            completedAt: date(2026, 9, 14, 12, calendar: calendar))
        let current = record(
            id: "new", difficulty: .easy, score: 700, elapsed: 200,
            completedAt: date(2026, 9, 22, 12, calendar: calendar))

        let summary = RecordStatisticsCalculator.calculate(records: [previous, current], now: now, calendar: calendar)
        let easy = try #require(summary.statistics.first { $0.difficulty == .easy })

        #expect(easy.completionCount == 2)
        #expect(easy.averageScore == 800)
        #expect(easy.averageElapsedSeconds == 150)
        #expect(easy.highestScore == 900)
        #expect(easy.fastestElapsedSeconds == 100)
        #expect(summary.weeklyRecords.map(\.id) == ["new"])
        #expect(RecordStatisticsCalculator.highestScore(records: [previous, current]) == 900)
    }

    @Test func difficultyProjectionKeepsAllTimeStatisticsAndFiltersWeeklyRecords() {
        let calendar = calendar(timeZone: "Asia/Seoul")
        let now = date(2026, 9, 23, 12, calendar: calendar)
        let previousEasy = record(
            id: "previous-easy",
            difficulty: .easy,
            score: 900,
            elapsed: 100,
            completedAt: date(2026, 9, 14, 12, calendar: calendar)
        )
        let currentEasy = record(
            id: "current-easy",
            difficulty: .easy,
            score: 700,
            elapsed: 200,
            completedAt: date(2026, 9, 22, 12, calendar: calendar)
        )
        let currentNormal = record(
            id: "current-normal",
            difficulty: .normal,
            completedAt: date(2026, 9, 21, 12, calendar: calendar)
        )

        let summary = RecordStatisticsCalculator.calculate(
            records: [previousEasy, currentEasy, currentNormal],
            now: now,
            calendar: calendar
        )
        let easy = summary.projection(for: .easy)
        let normal = summary.projection(for: .normal)
        let hard = summary.projection(for: .hard)

        #expect(summary.statistics.count == Difficulty.allCases.count)
        #expect(summary.weeklyRecords.map(\.id) == ["current-easy", "current-normal"])
        #expect(easy.statistics.completionCount == 2)
        #expect(easy.statistics.highestScore == 900)
        #expect(easy.weeklyRecords.map(\.id) == ["current-easy"])
        #expect(normal.statistics.completionCount == 1)
        #expect(normal.weeklyRecords.map(\.id) == ["current-normal"])
        #expect(hard.statistics.completionCount == 0)
        #expect(hard.weeklyRecords.isEmpty)
    }

    @Test func emptyDifficultiesHaveZeroCountAndNilMetrics() throws {
        let summary = RecordStatisticsCalculator.calculate(
            records: [], now: Date(), calendar: calendar(timeZone: "UTC"))
        #expect(summary.statistics.count == 3)
        for statistics in summary.statistics {
            #expect(statistics.completionCount == 0)
            #expect(statistics.averageScore == nil)
            #expect(statistics.averageElapsedSeconds == nil)
            #expect(statistics.highestScore == nil)
            #expect(statistics.fastestElapsedSeconds == nil)
        }
    }

    @Test func weeklyBoundsAreHalfOpenAndTiesSortByID() {
        let calendar = calendar(timeZone: "Asia/Seoul")
        let start = date(2026, 9, 21, 0, calendar: calendar)
        let end = date(2026, 9, 28, 0, calendar: calendar)
        let tie = date(2026, 9, 22, 12, calendar: calendar)
        let records = [
            record(id: "end", completedAt: end),
            record(id: "b", completedAt: tie),
            record(id: "start", completedAt: start),
            record(id: "a", completedAt: tie),
            record(id: "before", completedAt: start.addingTimeInterval(-0.001)),
        ]

        let summary = RecordStatisticsCalculator.calculate(records: records, now: tie, calendar: calendar)

        #expect(summary.weeklyRecords.map(\.id) == ["a", "b", "start"])
    }

    @Test func calendarWeekUsesDSTLengthInsteadOfFixedSevenDays() throws {
        var calendar = calendar(timeZone: "America/Los_Angeles")
        calendar.firstWeekday = 2

        let springNow = date(2026, 3, 2, 12, calendar: calendar)
        let springStart = try #require(calendar.dateInterval(of: .weekOfYear, for: springNow)?.start)
        let springEnd = try #require(calendar.date(byAdding: .weekOfYear, value: 1, to: springStart))
        #expect(springEnd.timeIntervalSince(springStart) == 167 * 60 * 60)

        let fallNow = date(2026, 10, 26, 12, calendar: calendar)
        let fallStart = try #require(calendar.dateInterval(of: .weekOfYear, for: fallNow)?.start)
        let fallEnd = try #require(calendar.date(byAdding: .weekOfYear, value: 1, to: fallStart))
        #expect(fallEnd.timeIntervalSince(fallStart) == 169 * 60 * 60)

        let summary = RecordStatisticsCalculator.calculate(
            records: [record(id: "spring-last", completedAt: springEnd.addingTimeInterval(-1))],
            now: springNow,
            calendar: calendar
        )
        #expect(summary.weeklyRecords.map(\.id) == ["spring-last"])
    }

    @Test func timeZoneChangeReassignsRecordUsingSameInstant() {
        let instant = ISO8601DateFormatter().date(from: "2026-09-20T15:30:00Z")!
        let now = ISO8601DateFormatter().date(from: "2026-09-21T12:00:00Z")!
        let stored = record(id: "boundary", completedAt: instant)

        let seoul = RecordStatisticsCalculator.calculate(
            records: [stored], now: now, calendar: calendar(timeZone: "Asia/Seoul"))
        let utc = RecordStatisticsCalculator.calculate(records: [stored], now: now, calendar: calendar(timeZone: "UTC"))

        #expect(seoul.weeklyRecords.map(\.id) == ["boundary"])
        #expect(utc.weeklyRecords.isEmpty)
    }

    @MainActor
    @Test func invalidStoredDifficultyIsReportedAsFetchError() throws {
        let container = try ModelContainer(
            for: GameRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let row = GameRecord(record: record(id: "invalid"))
        row.difficultyRaw = 999
        container.mainContext.insert(row)
        try container.mainContext.save()

        let repository = SwiftDataGameRecordRepository(context: container.mainContext)
        #expect(throws: GameRecordConversionError.invalidDifficulty(999)) {
            _ = try repository.fetchAll()
        }
    }

    private func record(
        id: String,
        difficulty: Difficulty = .easy,
        score: Int = 100,
        elapsed: Int = 60,
        completedAt: Date = Date(timeIntervalSince1970: 0)
    ) -> CompletedGameRecord {
        CompletedGameRecord(
            id: id,
            puzzleID: id,
            difficulty: difficulty,
            elapsedSeconds: elapsed,
            mistakeCount: 0,
            hintsUsed: 0,
            completedAt: completedAt,
            requiresGuessing: false,
            userID: nil,
            score: score
        )
    }

    private func calendar(timeZone identifier: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = TimeZone(identifier: identifier)!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }
}
