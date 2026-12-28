// PuzzleProgress.swift
// sudoku

import Foundation
import SwiftData

@Model
final class PuzzleProgress {
    /// attemptID. 값은 그대로 두고 의미만 재해석한다(6-3b) — 이전에는 판 단위 puzzleID를
    /// 저장했지만, 뱅크 도입 후 같은 골격이 최대 5회 재사용되므로 판의 identity는
    /// attemptID가 맡는다. 컬럼명은 마이그레이션 회피를 위해 유지한다.
    @Attribute(.unique) var id: String
    /// 변형된 실제 보드의 안정 해시(`GameState.puzzleID`). 골격 재사용으로 여러 attemptID가
    /// 같은 puzzleID를 가질 수 있으므로 더는 unique가 아니다.
    var puzzleID: String
    var createdAt: Date
    var updatedAt: Date
    var difficultyRaw: Int
    var actualDifficultyRaw: Int
    var requiresGuessing: Bool
    var snapshotData: Data

    init(state: GameState, snapshotData: Data) {
        id = state.attemptID
        puzzleID = state.puzzleID
        createdAt = Date()
        updatedAt = Date()
        difficultyRaw = state.requestedDifficulty.rawValue
        actualDifficultyRaw = state.difficulty.rawValue
        requiresGuessing = state.requiresGuessing
        self.snapshotData = snapshotData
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
