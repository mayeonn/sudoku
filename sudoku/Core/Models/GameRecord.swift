// GameRecord.swift
// sudoku

import Foundation
import SwiftData

nonisolated struct CompletedGameRecord: Equatable, Sendable, Identifiable {
    let id: String
    let puzzleID: String
    let difficulty: Difficulty
    let elapsedSeconds: Int
    let mistakeCount: Int
    let hintsUsed: Int
    let completedAt: Date
    let requiresGuessing: Bool
    let userID: String?
    let score: Int

    @MainActor
    init?(state: GameState, userID: String?, score: Int) {
        guard state.isCompleted, !state.isFailed, let completedAt = state.completedAt else { return nil }
        id = Self.recordID(puzzleID: state.puzzleID, userID: userID)
        puzzleID = state.puzzleID
        difficulty = state.difficulty
        elapsedSeconds = state.elapsedSeconds
        mistakeCount = state.mistakeCount
        hintsUsed = state.hintsUsed
        self.completedAt = completedAt
        requiresGuessing = state.requiresGuessing
        self.userID = userID
        self.score = score
    }

    init(
        id: String, puzzleID: String, difficulty: Difficulty, elapsedSeconds: Int,
        mistakeCount: Int, hintsUsed: Int, completedAt: Date, requiresGuessing: Bool,
        userID: String?, score: Int
    ) {
        self.id = id
        self.puzzleID = puzzleID
        self.difficulty = difficulty
        self.elapsedSeconds = elapsedSeconds
        self.mistakeCount = mistakeCount
        self.hintsUsed = hintsUsed
        self.completedAt = completedAt
        self.requiresGuessing = requiresGuessing
        self.userID = userID
        self.score = score
    }

    static func recordID(puzzleID: String, userID: String?) -> String {
        if let userID, !userID.isEmpty { return "\(userID):\(puzzleID)" }
        return puzzleID
    }
}

nonisolated enum GameRecordConversionError: Error, Equatable {
    case invalidDifficulty(Int)
}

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

    init(record: CompletedGameRecord) {
        id = record.id
        puzzleID = record.puzzleID
        difficultyRaw = record.difficulty.rawValue
        elapsedSeconds = record.elapsedSeconds
        mistakeCount = record.mistakeCount
        // SwiftData 프로퍼티명은 유지한다(스키마 마이그레이션 회피). 의미는 "사용한 힌트 수"로
        // 기존과 동일하며, GameState 쪽 필드명만 hintsUsed로 정규화됐다.
        hintCount = record.hintsUsed
        completedAt = record.completedAt
        requiresGuessing = record.requiresGuessing
        userID = record.userID
        score = record.score
    }

    func completedRecord() throws -> CompletedGameRecord {
        guard let difficulty = Difficulty(rawValue: difficultyRaw) else {
            throw GameRecordConversionError.invalidDifficulty(difficultyRaw)
        }
        return CompletedGameRecord(
            id: id,
            puzzleID: puzzleID,
            difficulty: difficulty,
            elapsedSeconds: elapsedSeconds,
            mistakeCount: mistakeCount,
            hintsUsed: hintCount,
            completedAt: completedAt,
            requiresGuessing: requiresGuessing,
            userID: userID,
            score: score
        )
    }
}
