// GameRecordRepository.swift
// sudoku

import Foundation
import SwiftData

@MainActor
protocol GameRecordRepository {
    func save(_ record: CompletedGameRecord) throws
    func fetchAll() throws -> [CompletedGameRecord]
}

@MainActor
final class SwiftDataGameRecordRepository: GameRecordRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func save(_ record: CompletedGameRecord) throws {
        let id = record.id
        let descriptor = FetchDescriptor<GameRecord>(predicate: #Predicate { $0.id == id })
        guard try context.fetch(descriptor).isEmpty else { return }
        context.insert(GameRecord(record: record))
        try context.save()
    }

    func fetchAll() throws -> [CompletedGameRecord] {
        try context.fetch(FetchDescriptor<GameRecord>()).map { try $0.completedRecord() }
    }
}
