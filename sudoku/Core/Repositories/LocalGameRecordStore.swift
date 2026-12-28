// LocalGameRecordStore.swift
// sudoku
//
// 기기 안의 개인 완료 기록 port(v1 launch scope 6.3). 동기·`@MainActor`이며 로컬 저장만 소유한다.
// 네트워크 구현을 이 protocol 뒤에 두지 않는다. 향후 업로드는 별도 async `RecordSyncService`가
// outbox로 소유하고, 로컬 완료 확정은 네트워크 성공 여부에 의존하지 않는다.

import Foundation
import SwiftData

@MainActor
protocol LocalGameRecordStore {
    func save(_ record: CompletedGameRecord) throws
    func fetchAll() throws -> [CompletedGameRecord]
}

@MainActor
final class SwiftDataGameRecordStore: LocalGameRecordStore {
    private let context: ModelContext
    private let onMembershipChange: @MainActor () -> Void

    init(
        context: ModelContext,
        onMembershipChange: @escaping @MainActor () -> Void = {}
    ) {
        self.context = context
        self.onMembershipChange = onMembershipChange
    }

    func save(_ record: CompletedGameRecord) throws {
        let id = record.id
        let descriptor = FetchDescriptor<GameRecord>(predicate: #Predicate { $0.id == id })
        guard try context.fetch(descriptor).isEmpty else { return }
        context.insert(GameRecord(record: record))
        try context.save()
        onMembershipChange()
    }

    func fetchAll() throws -> [CompletedGameRecord] {
        try context.fetch(FetchDescriptor<GameRecord>()).map { try $0.completedRecord() }
    }
}
