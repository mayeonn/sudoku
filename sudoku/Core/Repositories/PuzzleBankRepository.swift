// PuzzleBankRepository.swift
// sudoku
//
// 뱅크 항목의 영속 조회·갱신(6-3b). 정책(쿨다운·상한·직렬 claim)은 UseCase가 소유하고
// 이 타입은 SwiftData 접근만 담당한다.
//
// 전용 ModelContext를 쓴다(9-2절 합의): claim 실패 rollback이 진행·기록 등 다른 미저장
// 변경을 되돌리지 않게 한다. 같은 컨테이너의 격리된 트랜잭션으로 해석하며 별도 스토어
// 파일은 아니다.

import Foundation
import SwiftData

@MainActor
protocol PuzzleBankRepository {
    /// 지정 난이도의 활성(useCount < 5) 골격 수.
    func activeCount(difficulty: Difficulty) throws -> Int
    /// 지정 난이도의 활성 골격 중 최근 쿨다운 창(`excludingOrdinalsAfter` 기준 최근 N판)에
    /// 서브되지 않은 후보를 useCount 오름차순으로 반환한다(최소 사용 우선, 9-2절).
    func claimableCandidates(difficulty: Difficulty, cooldownFloor: Int) throws -> [PuzzleBankEntry]
    /// 전역 단조 ordinal의 현재 최댓값(tombstone 포함). 없으면 0.
    func currentMaxOrdinal() throws -> Int
    /// 새 골격을 삽입한다(보충 완료 시).
    func insert(_ entry: PuzzleBankEntry) throws
    /// 골격의 useCount·lastServedOrdinal을 갱신하고 저장한다. 실패 시 rollback한다.
    func markServed(skeletonID: String, newOrdinal: Int) throws -> Bool
    /// 이미 존재하는 skeletonID인지(멱등 import 검증용).
    func exists(skeletonID: String) throws -> Bool
}

@MainActor
final class SwiftDataPuzzleBankRepository: PuzzleBankRepository {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func activeCount(difficulty: Difficulty) throws -> Int {
        let difficultyRaw = difficulty.rawValue
        let limit = PuzzleBankEntry.lifetimeReuseLimit
        let descriptor = FetchDescriptor<PuzzleBankEntry>(
            predicate: #Predicate { $0.difficultyRaw == difficultyRaw && $0.useCount < limit }
        )
        return try context.fetchCount(descriptor)
    }

    func claimableCandidates(difficulty: Difficulty, cooldownFloor: Int) throws -> [PuzzleBankEntry] {
        let difficultyRaw = difficulty.rawValue
        let limit = PuzzleBankEntry.lifetimeReuseLimit
        let descriptor = FetchDescriptor<PuzzleBankEntry>(
            predicate: #Predicate { entry in
                entry.difficultyRaw == difficultyRaw
                    && entry.useCount < limit
                    && (entry.lastServedOrdinal == nil || entry.lastServedOrdinal! < cooldownFloor)
            },
            sortBy: [
                SortDescriptor(\.useCount, order: .forward),
                SortDescriptor(\.lastServedOrdinal, order: .forward),
                SortDescriptor(\.skeletonID, order: .forward),
            ]
        )
        return try context.fetch(descriptor)
    }

    func currentMaxOrdinal() throws -> Int {
        var descriptor = FetchDescriptor<PuzzleBankEntry>(
            sortBy: [SortDescriptor(\.lastServedOrdinal, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        let top = try context.fetch(descriptor).first
        return top?.lastServedOrdinal ?? 0
    }

    func insert(_ entry: PuzzleBankEntry) throws {
        context.insert(entry)
        try context.save()
    }

    func markServed(skeletonID: String, newOrdinal: Int) throws -> Bool {
        let descriptor = FetchDescriptor<PuzzleBankEntry>(
            predicate: #Predicate { $0.skeletonID == skeletonID }
        )
        guard let entry = try context.fetch(descriptor).first,
            entry.useCount < PuzzleBankEntry.lifetimeReuseLimit
        else { return false }
        entry.useCount += 1
        entry.lastServedOrdinal = newOrdinal
        do {
            try context.save()
            return true
        } catch {
            context.rollback()
            throw error
        }
    }

    func exists(skeletonID: String) throws -> Bool {
        let descriptor = FetchDescriptor<PuzzleBankEntry>(
            predicate: #Predicate { $0.skeletonID == skeletonID }
        )
        return try context.fetchCount(descriptor) > 0
    }
}
