// RecordStatisticsCalculator.swift
// sudoku

import Foundation

nonisolated struct DifficultyStatistics: Equatable, Sendable, Identifiable {
    let difficulty: Difficulty
    let completionCount: Int
    let averageScore: Double?
    let averageElapsedSeconds: Double?
    let highestScore: Int?
    let fastestElapsedSeconds: Int?

    var id: Difficulty { difficulty }
}

nonisolated struct DifficultyRecordsProjection: Equatable, Sendable {
    let statistics: DifficultyStatistics
    let weeklyRecords: [CompletedGameRecord]
}

nonisolated struct PersonalRecordsSummary: Equatable, Sendable {
    let statistics: [DifficultyStatistics]
    let weeklyRecords: [CompletedGameRecord]

    fileprivate init(statistics: [DifficultyStatistics], weeklyRecords: [CompletedGameRecord]) {
        precondition(
            statistics.count == Difficulty.allCases.count
                && Difficulty.allCases.allSatisfy { difficulty in
                    statistics.filter { $0.difficulty == difficulty }.count == 1
                }
        )
        self.statistics = statistics
        self.weeklyRecords = weeklyRecords
    }

    func projection(for difficulty: Difficulty) -> DifficultyRecordsProjection {
        guard let statistics = statistics.first(where: { $0.difficulty == difficulty }) else {
            preconditionFailure("Missing statistics for \(difficulty)")
        }
        return DifficultyRecordsProjection(
            statistics: statistics,
            weeklyRecords: weeklyRecords.filter { $0.difficulty == difficulty }
        )
    }
}

nonisolated enum RecordStatisticsCalculator {
    static func calculate(
        records: [CompletedGameRecord],
        now: Date,
        calendar: Calendar
    ) -> PersonalRecordsSummary {
        let statistics = Difficulty.allCases.map { difficulty in
            let matching = records.filter { $0.difficulty == difficulty }
            guard !matching.isEmpty else {
                return DifficultyStatistics(
                    difficulty: difficulty,
                    completionCount: 0,
                    averageScore: nil,
                    averageElapsedSeconds: nil,
                    highestScore: nil,
                    fastestElapsedSeconds: nil
                )
            }
            return DifficultyStatistics(
                difficulty: difficulty,
                completionCount: matching.count,
                averageScore: matching.reduce(0.0) { $0 + Double($1.score) } / Double(matching.count),
                averageElapsedSeconds: matching.reduce(0.0) { $0 + Double($1.elapsedSeconds) } / Double(matching.count),
                highestScore: matching.map(\.score).max(),
                fastestElapsedSeconds: matching.map(\.elapsedSeconds).min()
            )
        }

        var localCalendar = calendar
        localCalendar.firstWeekday = 2
        let weeklyRecords: [CompletedGameRecord]
        if let start = localCalendar.dateInterval(of: .weekOfYear, for: now)?.start,
            let end = localCalendar.date(byAdding: .weekOfYear, value: 1, to: start)
        {
            weeklyRecords =
                records
                .filter { $0.completedAt >= start && $0.completedAt < end }
                .sorted {
                    if $0.completedAt != $1.completedAt { return $0.completedAt > $1.completedAt }
                    return $0.id < $1.id
                }
        } else {
            weeklyRecords = []
        }
        return PersonalRecordsSummary(statistics: statistics, weeklyRecords: weeklyRecords)
    }

    static func highestScore(records: [CompletedGameRecord]) -> Int? {
        records.map(\.score).max()
    }
}
