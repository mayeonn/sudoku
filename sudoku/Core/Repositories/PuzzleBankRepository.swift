// PuzzleBankRepository.swift
// sudoku
//
// 뱅크 항목의 영속 조회·갱신(6-3b). 정책(쿨다운·상한·직렬 claim)은 UseCase가 소유하고
// 이 타입은 SwiftData 접근만 담당한다.
//
// `PuzzleBankContainer`의 전용 store·ModelContext를 쓴다(v1 launch scope 6.1): claim 실패
// rollback과 store 손상·폐기가 `UserDataContainer`의 진행·기록에 닿지 않는다.

import Foundation
import SwiftData
import os

@MainActor
protocol PuzzleBankRepository {
    /// 지정 난이도의 활성(useCount < 5) 골격 수.
    func activeCount(difficulty: Difficulty) throws -> Int
    /// 최근 전역 claim에서 사용한 골격 ID(오래된 순서).
    func recentSkeletonIDs() throws -> [String]
    /// 최근 제한을 통과한 후보를 마지막 공급이 오래된 순서로 반환한다.
    func claimableCandidates(difficulty: Difficulty, excludingSkeletonIDs: Set<String>) throws -> [PuzzleBankEntry]
    /// 새 골격을 삽입한다(보충 완료 시).
    func insert(_ entry: PuzzleBankEntry) throws
    /// useCount·전역 이력을 한 저장 경계에서 갱신하고, 5번째 claim이면 행을 삭제한다.
    func claim(skeletonID: String) throws -> Bool
    /// 현재 활성 풀에 같은 skeletonID가 있는지 확인한다.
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

    func recentSkeletonIDs() throws -> [String] {
        try bankState(createIfMissing: false)?.recentSkeletonIDs ?? []
    }

    func claimableCandidates(difficulty: Difficulty, excludingSkeletonIDs: Set<String>) throws -> [PuzzleBankEntry] {
        let difficultyRaw = difficulty.rawValue
        let limit = PuzzleBankEntry.lifetimeReuseLimit
        let descriptor = FetchDescriptor<PuzzleBankEntry>(
            predicate: #Predicate { entry in
                entry.difficultyRaw == difficultyRaw
                    && entry.useCount < limit
            },
            sortBy: [
                SortDescriptor(\.lastServedOrdinal, order: .forward),
                SortDescriptor(\.skeletonID, order: .forward),
            ]
        )
        return try context.fetch(descriptor).filter { !excludingSkeletonIDs.contains($0.skeletonID) }
    }

    func insert(_ entry: PuzzleBankEntry) throws {
        context.insert(entry)
        try context.save()
    }

    func claim(skeletonID: String) throws -> Bool {
        let descriptor = FetchDescriptor<PuzzleBankEntry>(
            predicate: #Predicate { $0.skeletonID == skeletonID }
        )
        guard let entry = try context.fetch(descriptor).first,
            entry.useCount < PuzzleBankEntry.lifetimeReuseLimit
        else { return false }
        let state = try bankState(createIfMissing: true)!
        let newOrdinal = state.lastServedOrdinal + 1
        entry.useCount += 1
        let claimedUseCount = entry.useCount
        let difficultyRaw = entry.difficultyRaw
        let didRetire = claimedUseCount == PuzzleBankEntry.lifetimeReuseLimit
        entry.lastServedOrdinal = newOrdinal
        state.lastServedOrdinal = newOrdinal
        state.recentSkeletonIDs.append(skeletonID)
        if state.recentSkeletonIDs.count > PuzzleBankEntry.cooldownWindow {
            state.recentSkeletonIDs.removeFirst(
                state.recentSkeletonIDs.count - PuzzleBankEntry.cooldownWindow
            )
        }
        if didRetire {
            context.delete(entry)
        }
        do {
            try context.save()
            SudokuPerformanceSignposts.signposter.emitEvent(
                "PuzzleBankClaim",
                "difficulty=\(difficultyRaw) useCount=\(claimedUseCount) retired=\(didRetire)"
            )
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

    private func bankState(createIfMissing: Bool) throws -> PuzzleBankState? {
        let singletonID = PuzzleBankState.singletonID
        let descriptor = FetchDescriptor<PuzzleBankState>(
            predicate: #Predicate { $0.id == singletonID }
        )
        if let state = try context.fetch(descriptor).first { return state }
        guard createIfMissing else { return nil }
        let state = PuzzleBankState()
        context.insert(state)
        return state
    }
}
