// PuzzleProgress.swift
// sudoku

import Foundation
import SwiftData

@Model
final class PuzzleProgress {
    @Attribute(.unique) var id: String
    var puzzleID: String
    var createdAt: Date
    var updatedAt: Date
    var difficultyRaw: Int
    var actualDifficultyRaw: Int
    var requiresGuessing: Bool
    var snapshotData: Data

    init(state: GameState, snapshotData: Data) {
        id = state.puzzleID
        puzzleID = state.puzzleID
        createdAt = Date()
        updatedAt = Date()
        difficultyRaw = state.requestedDifficulty.rawValue
        actualDifficultyRaw = state.difficulty.rawValue
        requiresGuessing = state.requiresGuessing
        self.snapshotData = snapshotData
    }

    func update(from state: GameState, snapshotData: Data) {
        updatedAt = Date()
        difficultyRaw = state.requestedDifficulty.rawValue
        actualDifficultyRaw = state.difficulty.rawValue
        requiresGuessing = state.requiresGuessing
        self.snapshotData = snapshotData
    }
}
