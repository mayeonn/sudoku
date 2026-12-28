// GameRecord.swift
// sudoku

import Foundation
import SwiftData

/// 완료 시점 점수 계산 공식의 버전.
nonisolated enum ScoreFormulaVersion: Int, Equatable, Sendable, CaseIterable {
    /// `ScoreCalculator`의 현재 공식(6-2단계에서 확정한 기준시간·감점 계수).
    case v1 = 1
}

nonisolated struct CompletedGameRecord: Equatable, Sendable, Identifiable {
    /// 판의 identity(attemptID). 완료 기록의 멱등 키.
    /// 필드명은 `id`로 유지한다 — `Identifiable` 준수와 기존 참조(Records 화면)를 그대로 둔다.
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
    /// 이 판에 실제로 적용된 오답 처리 정책.
    let errorMode: GameErrorMode
    /// 이 판에 실제로 적용된 오답 제한. nil은 제한 OFF다.
    let mistakeLimit: Int?
    /// 완료 시점에 사용한 점수 공식 버전.
    let scoreFormulaVersion: ScoreFormulaVersion

    /// 신규 완료 경로(`FinalizeTerminalGameUseCase`) 전용. errorMode·scoreFormulaVersion을
    /// 반드시 채워 조건 계약을 강제한다. mistakeLimit == nil은 "제한 OFF"로 유효하다.
    @MainActor
    init?(state: GameState, userID: String?, score: Int) {
        guard state.isCompleted, !state.isFailed, let completedAt = state.completedAt else { return nil }
        id = state.attemptID
        puzzleID = state.puzzleID
        difficulty = state.difficulty
        elapsedSeconds = state.elapsedSeconds
        mistakeCount = state.mistakeCount
        hintsUsed = state.hintsUsed
        self.completedAt = completedAt
        requiresGuessing = state.requiresGuessing
        self.userID = userID
        self.score = score
        errorMode = state.errorMode
        mistakeLimit = state.mistakeLimit
        scoreFormulaVersion = .v1
    }

    init(
        id: String, puzzleID: String, difficulty: Difficulty, elapsedSeconds: Int,
        mistakeCount: Int, hintsUsed: Int, completedAt: Date, requiresGuessing: Bool,
        userID: String?, score: Int,
        errorMode: GameErrorMode = .immediate,
        mistakeLimit: Int? = nil,
        scoreFormulaVersion: ScoreFormulaVersion = .v1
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
        self.errorMode = errorMode
        self.mistakeLimit = mistakeLimit
        self.scoreFormulaVersion = scoreFormulaVersion
    }

}

nonisolated enum GameRecordConversionError: Error, Equatable {
    case invalidDifficulty(Int)
    case invalidErrorMode(String)
    case invalidScoreFormulaVersion(Int)
}

@Model
final class GameRecord {
    /// attemptID. `state.attemptID`를 그대로 쓴다.
    @Attribute(.unique) var id: String
    var puzzleID: String
    var difficultyRaw: Int
    var elapsedSeconds: Int
    var mistakeCount: Int
    var hintsUsed: Int
    var completedAt: Date
    var requiresGuessing: Bool
    var userID: String?
    var score: Int
    var errorModeRaw: String
    var mistakeLimit: Int?
    var scoreFormulaVersionRaw: Int

    init(record: CompletedGameRecord) {
        id = record.id
        puzzleID = record.puzzleID
        difficultyRaw = record.difficulty.rawValue
        elapsedSeconds = record.elapsedSeconds
        mistakeCount = record.mistakeCount
        hintsUsed = record.hintsUsed
        completedAt = record.completedAt
        requiresGuessing = record.requiresGuessing
        userID = record.userID
        score = record.score
        errorModeRaw = record.errorMode.rawValue
        mistakeLimit = record.mistakeLimit
        scoreFormulaVersionRaw = record.scoreFormulaVersion.rawValue
    }

    func completedRecord() throws -> CompletedGameRecord {
        guard let difficulty = Difficulty(rawValue: difficultyRaw) else {
            throw GameRecordConversionError.invalidDifficulty(difficultyRaw)
        }
        guard let errorMode = GameErrorMode(rawValue: errorModeRaw) else {
            throw GameRecordConversionError.invalidErrorMode(errorModeRaw)
        }
        guard let scoreFormulaVersion = ScoreFormulaVersion(rawValue: scoreFormulaVersionRaw) else {
            throw GameRecordConversionError.invalidScoreFormulaVersion(scoreFormulaVersionRaw)
        }
        return CompletedGameRecord(
            id: id,
            puzzleID: puzzleID,
            difficulty: difficulty,
            elapsedSeconds: elapsedSeconds,
            mistakeCount: mistakeCount,
            hintsUsed: hintsUsed,
            completedAt: completedAt,
            requiresGuessing: requiresGuessing,
            userID: userID,
            score: score,
            errorMode: errorMode,
            mistakeLimit: mistakeLimit,
            scoreFormulaVersion: scoreFormulaVersion
        )
    }
}
