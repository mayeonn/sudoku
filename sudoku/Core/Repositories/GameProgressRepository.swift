// GameProgressRepository.swift
// sudoku

import Foundation
import SwiftData

@MainActor
protocol GameProgressRepository {
    func latestProgress() throws -> GameState?
    func saveProgress(_ state: GameState) throws
    func deleteProgress(puzzleID: String) throws
    func recordCompletion(_ state: GameState, userID: String?, score: Int) throws
}

@MainActor
final class SwiftDataGameProgressRepository: GameProgressRepository {
    private let context: ModelContext
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(context: ModelContext) {
        self.context = context
    }

    func latestProgress() throws -> GameState? {
        let descriptor = FetchDescriptor<PuzzleProgress>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        var didDeleteProgress = false
        for progress in try context.fetch(descriptor) {
            do {
                guard let state = try decoder.decode(GameStateSnapshot.self, from: progress.snapshotData).restoreState() else {
                    context.delete(progress)
                    didDeleteProgress = true
                    continue
                }
                if state.isFailed || (state.isCompleted && state.hasRecordedCompletion) {
                    context.delete(progress)
                    didDeleteProgress = true
                    continue
                }
                if didDeleteProgress {
                    try context.save()
                }
                return state
            } catch {
                context.delete(progress)
                didDeleteProgress = true
            }
        }
        if didDeleteProgress {
            try context.save()
        }
        return nil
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

    func recordCompletion(_ state: GameState, userID: String?, score: Int) throws {
        let recordID = GameRecord.recordID(puzzleID: state.puzzleID, userID: userID)
        let descriptor = FetchDescriptor<GameRecord>(
            predicate: #Predicate { $0.id == recordID }
        )
        guard try context.fetch(descriptor).isEmpty else { return }
        context.insert(GameRecord(state: state, userID: userID, score: score))
        try context.save()
    }
}
