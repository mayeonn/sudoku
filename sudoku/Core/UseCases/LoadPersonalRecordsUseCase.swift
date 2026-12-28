// LoadPersonalRecordsUseCase.swift
// sudoku

import Foundation

@MainActor
struct LoadPersonalRecordsUseCase {
    let repository: any GameRecordRepository

    func execute(now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) throws -> PersonalRecordsSummary {
        RecordStatisticsCalculator.calculate(
            records: try repository.fetchAll(),
            now: now,
            calendar: calendar
        )
    }
}
