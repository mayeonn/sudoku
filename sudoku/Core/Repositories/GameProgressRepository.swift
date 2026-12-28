// GameProgressRepository.swift
// sudoku

import Foundation
import SwiftData

@MainActor
protocol GameProgressRepository {
    func loadProgresses() throws -> RestoredGameProgresses
    func saveProgress(_ state: GameState) throws
    func deleteProgress(attemptID: String) throws
}

struct RestoredGameProgresses: Equatable {
    let active: GameState?
    let terminal: [GameState]
}

@MainActor
final class SwiftDataGameProgressRepository: GameProgressRepository {
    private let context: ModelContext
    private let encoder = JSONEncoder()

    init(context: ModelContext) {
        self.context = context
    }

    /// 현재 포맷의 진행 행만 복원한다. decode 또는 구조 검증에 실패한 개발 데이터는 삭제한다.
    func loadProgresses() throws -> RestoredGameProgresses {
        let descriptor = FetchDescriptor<PuzzleProgress>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        var active: GameState?
        var terminal: [GameState] = []
        var corrupted: [PuzzleProgress] = []

        for progress in try context.fetch(descriptor) {
            let state: GameState?
            do {
                state = try GameStateSnapshot.restoreState(from: progress.snapshotData)
            } catch {
                corrupted.append(progress)
                continue
            }
            guard let state else {
                corrupted.append(progress)
                continue
            }
            if state.isFailed || state.isCompleted {
                terminal.append(state)
            } else if active == nil {
                active = state
            }
        }

        guard !corrupted.isEmpty else {
            return RestoredGameProgresses(active: active, terminal: terminal)
        }

        for progress in corrupted {
            context.delete(progress)
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }

        return RestoredGameProgresses(active: active, terminal: terminal)
    }

    func saveProgress(_ state: GameState) throws {
        let data = try encoder.encode(GameStateSnapshot(state: state))
        let attemptID = state.attemptID
        let descriptor = FetchDescriptor<PuzzleProgress>(
            predicate: #Predicate { $0.id == attemptID }
        )
        if let progress = try context.fetch(descriptor).first {
            progress.update(from: state, snapshotData: data)
        } else {
            context.insert(PuzzleProgress(state: state, snapshotData: data))
        }
        try context.save()
    }

    func deleteProgress(attemptID: String) throws {
        let descriptor = FetchDescriptor<PuzzleProgress>(
            predicate: #Predicate { $0.id == attemptID }
        )
        for progress in try context.fetch(descriptor) {
            context.delete(progress)
        }
        try context.save()
    }
}
