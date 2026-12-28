// GameRecord.swift
// sudoku

import Foundation
import SwiftData

@Model
final class GameRecord {
    @Attribute(.unique) var id: String
    var puzzleID: String
    var difficultyRaw: Int
    var elapsedSeconds: Int
    var mistakeCount: Int
    var hintCount: Int
    var completedAt: Date
    var requiresGuessing: Bool
    var userID: String?
    var score: Int

    init(state: GameState, userID: String?, score: Int) {
        id = Self.recordID(puzzleID: state.puzzleID, userID: userID)
        puzzleID = state.puzzleID
        difficultyRaw = state.difficulty.rawValue
        elapsedSeconds = state.elapsedSeconds
        mistakeCount = state.mistakeCount
        hintCount = state.hintCount
        completedAt = Date()
        requiresGuessing = state.requiresGuessing
        self.userID = userID
        self.score = score
    }

    static func recordID(puzzleID: String, userID: String?) -> String {
        if let userID, !userID.isEmpty {
            return "\(userID):\(puzzleID)"
        }
        return puzzleID
    }
}
