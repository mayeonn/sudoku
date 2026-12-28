// PuzzleProgress.swift
// sudoku

import Foundation
import SwiftData

extension UserDataSchemaV1 {
    /// 공개 v1 진행 행의 저장 형태. 저장 속성과 primitive designated init만 둔다. 도메인 변환은
    /// 아래 현재 모델 alias의 extension이 소유하므로, 다음 공개 schema가 생겨도 이 선언은
    /// 도메인 타입 변화와 무관하게 그대로 보존할 수 있다.
    @Model
    final class PuzzleProgress {
        /// 판의 identity인 attemptID.
        @Attribute(.unique) var id: String
        /// 변형된 실제 보드의 안정 해시(`GameState.puzzleID`). 골격 재사용으로 여러 attemptID가
        /// 같은 puzzleID를 가질 수 있으므로 unique가 아니다.
        var puzzleID: String
        var createdAt: Date
        var updatedAt: Date
        var difficultyRaw: Int
        var actualDifficultyRaw: Int
        var requiresGuessing: Bool
        /// `GameStateSnapshot` JSON. 포맷 버전은 payload 안의 `version`이 소유한다.
        var snapshotData: Data

        init(
            id: String,
            puzzleID: String,
            createdAt: Date,
            updatedAt: Date,
            difficultyRaw: Int,
            actualDifficultyRaw: Int,
            requiresGuessing: Bool,
            snapshotData: Data
        ) {
            self.id = id
            self.puzzleID = puzzleID
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.difficultyRaw = difficultyRaw
            self.actualDifficultyRaw = actualDifficultyRaw
            self.requiresGuessing = requiresGuessing
            self.snapshotData = snapshotData
        }
    }
}

/// 앱의 현재 UserData 모델 이름. 공개 v1 모델 타입을 직접 가리켜 repository와 feature가
/// schema 버전 namespace를 알 필요가 없게 한다. 새 공개 schema가 생기면 alias와 아래 도메인
/// 변환을 최신 타입으로 옮긴다.
typealias PuzzleProgress = UserDataSchemaV1.PuzzleProgress

extension PuzzleProgress {
    convenience init(state: GameState, snapshotData: Data) {
        let now = Date()
        self.init(
            id: state.attemptID,
            puzzleID: state.puzzleID,
            createdAt: now,
            updatedAt: now,
            difficultyRaw: state.requestedDifficulty.rawValue,
            actualDifficultyRaw: state.difficulty.rawValue,
            requiresGuessing: state.requiresGuessing,
            snapshotData: snapshotData
        )
    }

    func update(from state: GameState, snapshotData: Data) {
        puzzleID = state.puzzleID
        updatedAt = Date()
        difficultyRaw = state.requestedDifficulty.rawValue
        actualDifficultyRaw = state.difficulty.rawValue
        requiresGuessing = state.requiresGuessing
        self.snapshotData = snapshotData
    }
}
