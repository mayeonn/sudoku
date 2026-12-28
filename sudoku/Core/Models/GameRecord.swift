// GameRecord.swift
// sudoku

import Foundation
import SwiftData

/// 완료 시점 점수 계산 공식의 버전.
nonisolated enum ScoreFormulaVersion: Int, Equatable, Sendable, CaseIterable {
    /// 6-1단계 로그 감쇠형 공식(`기본점수 / max(1 + log₂(t/기준시간), 1) × 0.9^오답수`).
    /// 기준시간 이하가 전부 만점으로 뭉치는 D9 변별력 문제가 있었다. 현재 생성 경로는 쓰지 않고,
    /// 과거 개발 기록 구분을 위해 유지한다.
    case v1 = 1
    /// 로그시간 로지스틱 × 지수 오답패널티(전판 1회, 순서 무관). par에서 base, 평탄 구간 없음.
    /// 칸 단위 모델(v3)로 교체됐고, 과거 개발 기록 구분을 위해 유지한다.
    case v2 = 2
    /// 칸 단위 즉시 가산(6-5). 정답 칸마다 확정 순간 경과초로 봉인한 칸점수의 합에서 오답 감산.
    /// 순서 의존. 신규 완료 기록이 쓰는 공식이다.
    case v3 = 3
}

nonisolated struct CompletedGameRecord: Equatable, Sendable, Identifiable {
    /// 판의 identity(attemptID). 완료 기록의 멱등 키.
    /// 필드명은 `id`로 유지한다 — `Identifiable` 준수와 기존 참조(Records 화면)를 그대로 둔다.
    let id: String
    /// 이번 판에 실제로 제공된 변형 보드의 안정 식별자.
    let puzzleID: String
    /// 변형 전 canonical 골격 식별자. fixture처럼 뱅크 밖에서 만든 판은 nil일 수 있다.
    let skeletonID: String?
    let difficulty: Difficulty
    let elapsedSeconds: Int
    let mistakeCount: Int
    let hintsUsed: Int
    let completedAt: Date
    let requiresGuessing: Bool
    let score: Int
    /// 이 판에 실제로 적용된 오답 제한. nil은 제한 OFF다.
    let mistakeLimit: Int?
    /// 완료 시점에 사용한 점수 공식 버전.
    let scoreFormulaVersion: ScoreFormulaVersion

    /// 신규 완료 경로(`FinalizeTerminalGameUseCase`) 전용. scoreFormulaVersion을
    /// 반드시 채워 조건 계약을 강제한다. mistakeLimit == nil은 "제한 OFF"로 유효하다.
    @MainActor
    init?(state: GameState, score: Int) {
        guard state.isCompleted, !state.isFailed, let completedAt = state.completedAt else { return nil }
        id = state.attemptID
        puzzleID = state.puzzleID
        skeletonID = state.skeletonID
        difficulty = state.difficulty
        elapsedSeconds = state.elapsedSeconds
        mistakeCount = state.mistakeCount
        hintsUsed = state.hintsUsed
        self.completedAt = completedAt
        requiresGuessing = state.requiresGuessing
        self.score = score
        mistakeLimit = state.mistakeLimit
        scoreFormulaVersion = .v3
    }

    init(
        id: String, puzzleID: String, skeletonID: String? = nil,
        difficulty: Difficulty, elapsedSeconds: Int,
        mistakeCount: Int, hintsUsed: Int, completedAt: Date, requiresGuessing: Bool,
        score: Int,
        mistakeLimit: Int? = nil,
        scoreFormulaVersion: ScoreFormulaVersion = .v3
    ) {
        self.id = id
        self.puzzleID = puzzleID
        self.skeletonID = skeletonID
        self.difficulty = difficulty
        self.elapsedSeconds = elapsedSeconds
        self.mistakeCount = mistakeCount
        self.hintsUsed = hintsUsed
        self.completedAt = completedAt
        self.requiresGuessing = requiresGuessing
        self.score = score
        self.mistakeLimit = mistakeLimit
        self.scoreFormulaVersion = scoreFormulaVersion
    }

}

nonisolated enum GameRecordConversionError: Error, Equatable {
    case invalidDifficulty(Int)
    case invalidScoreFormulaVersion(Int)
}

extension UserDataSchemaV1 {
    /// 공개 v1 완료 기록 행의 저장 형태. 저장 속성과 primitive designated init만 둔다. 도메인
    /// 변환은 현재 모델 alias의 extension이 소유하므로 다음 공개 schema가 생겨도 이 선언을
    /// 그대로 보존할 수 있다.
    @Model
    final class GameRecord {
        /// attemptID. 완료 기록의 멱등 키.
        @Attribute(.unique) var id: String
        var puzzleID: String
        /// canonical 골격은 여러 attempt가 공유할 수 있으므로 unique가 아니다.
        var skeletonID: String?
        var difficultyRaw: Int
        var elapsedSeconds: Int
        var mistakeCount: Int
        var hintsUsed: Int
        var completedAt: Date
        var requiresGuessing: Bool
        var score: Int
        var mistakeLimit: Int?
        var scoreFormulaVersionRaw: Int

        init(
            id: String,
            puzzleID: String,
            skeletonID: String?,
            difficultyRaw: Int,
            elapsedSeconds: Int,
            mistakeCount: Int,
            hintsUsed: Int,
            completedAt: Date,
            requiresGuessing: Bool,
            score: Int,
            mistakeLimit: Int?,
            scoreFormulaVersionRaw: Int
        ) {
            self.id = id
            self.puzzleID = puzzleID
            self.skeletonID = skeletonID
            self.difficultyRaw = difficultyRaw
            self.elapsedSeconds = elapsedSeconds
            self.mistakeCount = mistakeCount
            self.hintsUsed = hintsUsed
            self.completedAt = completedAt
            self.requiresGuessing = requiresGuessing
            self.score = score
            self.mistakeLimit = mistakeLimit
            self.scoreFormulaVersionRaw = scoreFormulaVersionRaw
        }
    }
}

/// 앱의 현재 UserData 모델 이름. 새 공개 schema가 추가될 때 alias와 아래 도메인 변환을 최신
/// 타입으로 옮기고, 이전 버전 타입은 migration 전용으로 그대로 보존한다.
typealias GameRecord = UserDataSchemaV1.GameRecord

extension GameRecord {
    convenience init(record: CompletedGameRecord) {
        self.init(
            id: record.id,
            puzzleID: record.puzzleID,
            skeletonID: record.skeletonID,
            difficultyRaw: record.difficulty.rawValue,
            elapsedSeconds: record.elapsedSeconds,
            mistakeCount: record.mistakeCount,
            hintsUsed: record.hintsUsed,
            completedAt: record.completedAt,
            requiresGuessing: record.requiresGuessing,
            score: record.score,
            mistakeLimit: record.mistakeLimit,
            scoreFormulaVersionRaw: record.scoreFormulaVersion.rawValue
        )
    }

    func completedRecord() throws -> CompletedGameRecord {
        guard let difficulty = Difficulty(rawValue: difficultyRaw) else {
            throw GameRecordConversionError.invalidDifficulty(difficultyRaw)
        }
        guard let scoreFormulaVersion = ScoreFormulaVersion(rawValue: scoreFormulaVersionRaw) else {
            throw GameRecordConversionError.invalidScoreFormulaVersion(scoreFormulaVersionRaw)
        }
        return CompletedGameRecord(
            id: id,
            puzzleID: puzzleID,
            skeletonID: skeletonID,
            difficulty: difficulty,
            elapsedSeconds: elapsedSeconds,
            mistakeCount: mistakeCount,
            hintsUsed: hintsUsed,
            completedAt: completedAt,
            requiresGuessing: requiresGuessing,
            score: score,
            mistakeLimit: mistakeLimit,
            scoreFormulaVersion: scoreFormulaVersion
        )
    }
}
