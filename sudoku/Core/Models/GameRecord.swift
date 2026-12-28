// GameRecord.swift
// sudoku

import Foundation
import SwiftData

/// 완료 시점 점수 계산 공식의 버전. 신규 완료 경로만 채운다.
/// legacy 행은 nil이며, 이 nil 자체가 "조건 불명"의 판정 근거 중 하나다(9-3절 합의).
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
    /// 이 판에 실제로 적용된 오답 처리 정책. legacy 행은 nil("조건 불명").
    let errorMode: GameErrorMode?
    /// 이 판에 실제로 적용된 오답 제한. `nil`은 두 가지를 의미할 수 있다 —
    /// legacy 행의 "조건 불명"과 신규 행의 "제한 OFF". `scoreFormulaVersion`의 존재 여부로
    /// 구분한다(`isConditionKnown`).
    let mistakeLimit: Int?
    /// 완료 시점에 사용한 점수 공식 버전. nil이면 legacy(조건 불명) 행이다.
    let scoreFormulaVersion: ScoreFormulaVersion?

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
        errorMode: GameErrorMode? = nil,
        mistakeLimit: Int? = nil,
        scoreFormulaVersion: ScoreFormulaVersion? = nil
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

    /// 완료 조건(오답 정책·제한)이 알려진 행인지. `scoreFormulaVersion`의 존재로 판정한다 —
    /// 신규 완료 경로만 이 필드를 채우므로, nil이면 legacy 행이고 `mistakeLimit == nil`은
    /// "조건 불명"으로 읽어야 한다(9-3절 합의: 단일 helper로 구분).
    var isConditionKnown: Bool { scoreFormulaVersion != nil }
}

nonisolated enum GameRecordConversionError: Error, Equatable {
    case invalidDifficulty(Int)
    case invalidErrorMode(String)
    case invalidScoreFormulaVersion(Int)
}

@Model
final class GameRecord {
    /// attemptID. 신규 행은 `state.attemptID`를 그대로 쓴다. 기존 행의 id·puzzleID는
    /// 보드 정보가 없어 재구성할 수 없으므로 legacy 값 그대로 보존한다(변경하지 않음).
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
    /// 조건 필드(6-3b). 기존 행은 nil로 "조건 불명"을 보존한다. 신규 생성 경로만 채운다.
    var errorModeRaw: String?
    var mistakeLimit: Int?
    var scoreFormulaVersionRaw: Int?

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
        errorModeRaw = record.errorMode?.rawValue
        mistakeLimit = record.mistakeLimit
        scoreFormulaVersionRaw = record.scoreFormulaVersion?.rawValue
    }

    func completedRecord() throws -> CompletedGameRecord {
        guard let difficulty = Difficulty(rawValue: difficultyRaw) else {
            throw GameRecordConversionError.invalidDifficulty(difficultyRaw)
        }
        let errorMode: GameErrorMode?
        if let errorModeRaw {
            guard let resolved = GameErrorMode(rawValue: errorModeRaw) else {
                throw GameRecordConversionError.invalidErrorMode(errorModeRaw)
            }
            errorMode = resolved
        } else {
            errorMode = nil
        }
        let scoreFormulaVersion: ScoreFormulaVersion?
        if let scoreFormulaVersionRaw {
            guard let resolved = ScoreFormulaVersion(rawValue: scoreFormulaVersionRaw) else {
                throw GameRecordConversionError.invalidScoreFormulaVersion(scoreFormulaVersionRaw)
            }
            scoreFormulaVersion = resolved
        } else {
            scoreFormulaVersion = nil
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
            score: score,
            errorMode: errorMode,
            mistakeLimit: mistakeLimit,
            scoreFormulaVersion: scoreFormulaVersion
        )
    }
}
