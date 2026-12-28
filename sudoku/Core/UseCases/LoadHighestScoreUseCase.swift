// LoadHighestScoreUseCase.swift
// sudoku

@MainActor
struct LoadHighestScoreUseCase {
    let repository: any GameRecordRepository

    func execute() throws -> Int? {
        RecordStatisticsCalculator.highestScore(records: try repository.fetchAll())
    }
}
