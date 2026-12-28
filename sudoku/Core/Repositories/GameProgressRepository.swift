// GameProgressRepository.swift
// sudoku

import Foundation
import SwiftData

@MainActor
protocol GameProgressRepository {
    func loadProgresses() throws -> RestoredGameProgresses
    func saveProgress(_ state: GameState) throws
    func deleteProgress(puzzleID: String) throws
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

    func loadProgresses() throws -> RestoredGameProgresses {
        let descriptor = FetchDescriptor<PuzzleProgress>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        var didDeleteProgress = false
        var active: GameState?
        var terminal: [GameState] = []
        for progress in try context.fetch(descriptor) {
            do {
                guard let state = try GameStateSnapshot.restoreState(
                    from: progress.snapshotData,
                    legacyUpdatedAt: progress.updatedAt
                ) else {
                    context.delete(progress)
                    didDeleteProgress = true
                    continue
                }
                if state.isFailed || state.isCompleted {
                    terminal.append(state)
                } else if active == nil {
                    active = state
                }
            } catch {
                context.delete(progress)
                didDeleteProgress = true
            }
        }
        if didDeleteProgress {
            try context.save()
        }
        return RestoredGameProgresses(active: active, terminal: terminal)
    }

    func saveProgress(_ state: GameState) throws {
        let data = try encoder.encode(GameStateSnapshot(state: state))
        let puzzleID = state.puzzleID
        let descriptor = FetchDescriptor<PuzzleProgress>(
            predicate: #Predicate { $0.puzzleID == puzzleID }
        )
        if let progress = try context.fetch(descriptor).first {
            progress.update(from: state, snapshotData: data)
        } else {
            context.insert(PuzzleProgress(state: state, snapshotData: data))
        }
        try context.save()
    }

    func deleteProgress(puzzleID: String) throws {
        let descriptor = FetchDescriptor<PuzzleProgress>(
            predicate: #Predicate { $0.puzzleID == puzzleID }
        )
        for progress in try context.fetch(descriptor) {
            context.delete(progress)
        }
        try context.save()
    }
}
