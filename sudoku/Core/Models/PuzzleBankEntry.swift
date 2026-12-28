// PuzzleBankEntry.swift
// sudoku
//
// 사전 생성 뱅크의 SwiftData 모델(6-3b). 골격(canonical skeleton) 단위로 저장하고,
// 서브할 때마다 `SudokuTransformation.random(rng:)`를 적용해 겉모습을 바꾼다.
//
// 6-3c 순환 풀 정책:
// - skeletonID(unique) · difficulty · puzzle · solution · useCount · lastServedOrdinal.
// - useCount가 5에 도달한 claim에서 공급 값을 확보한 뒤 행을 삭제한다.
// - 난이도별 활성 골격은 정상 상태에서 10개이며, 하나라도 부족하면 보충한다.
// - puzzle·solution은 81바이트 표현(빈 칸 0, 값 1...9)을 그대로 저장한다 — 변환은
//   서브 시점에 `SudokuTransformation.apply(to:)`로 계산하고 저장하지 않는다(저장은 골격만).

import Foundation
import SwiftData

@Model
final class PuzzleBankEntry {
    /// canonical 골격의 SHA-256. `SudokuCanonicalizer.skeletonID(of:)`가 계산한 값과 같다.
    @Attribute(.unique) var skeletonID: String
    var difficultyRaw: Int
    /// 골격의 puzzle 보드(81바이트, 빈 칸은 nil). 서브 시점에 변환을 적용해 겉모습을 바꾼다.
    var puzzleValues: [Int?]
    /// 골격의 solution 보드(81바이트, 항상 값 있음).
    var solutionValues: [Int]
    /// 이 골격이 서브된 횟수. 5번째 claim 저장 경계에서 행 자체가 삭제된다.
    var useCount: Int
    /// 이 골격이 마지막으로 서브된 전역 단조 ordinal. 오래된 후보 우선순위에 쓴다.
    /// 아직 한 번도 서브되지 않았으면 nil.
    var lastServedOrdinal: Int?
    var createdAt: Date

    init(
        skeletonID: String,
        difficulty: Difficulty,
        puzzleValues: [Int?],
        solutionValues: [Int],
        useCount: Int = 0,
        lastServedOrdinal: Int? = nil,
        createdAt: Date = Date()
    ) {
        precondition(puzzleValues.count == 81, "puzzleValues는 정확히 81개여야 합니다.")
        precondition(solutionValues.count == 81, "solutionValues는 정확히 81개여야 합니다.")
        self.skeletonID = skeletonID
        self.difficultyRaw = difficulty.rawValue
        self.puzzleValues = puzzleValues
        self.solutionValues = solutionValues
        self.useCount = useCount
        self.lastServedOrdinal = lastServedOrdinal
        self.createdAt = createdAt
    }

    /// 저장된 행은 모두 활성 상태다. 5회 도달 행은 같은 저장 경계에서 삭제된다.
    var isActive: Bool { useCount < PuzzleBankEntry.lifetimeReuseLimit }

    /// 골격당 최대 재사용 횟수(사용자 확정, 상위 브리프 3절).
    static let lifetimeReuseLimit = 5

    /// 전역 최근 사용 제외 창.
    static let cooldownWindow = 7

    /// 난이도별 목표 활성 골격 수. 사용자 확정.
    static let targetActiveCount = 10

    /// 순환 풀은 한 자리가 비는 즉시 한 건을 보충한다.
    static let refillTriggerThreshold = targetActiveCount

    /// 최근 제한을 통과한 가장 오래된 항목 중 무작위 선택에 참여할 최대 개수.
    static let oldestCandidateWindow = 3

    func puzzleBoard() -> Board {
        Board(cells: puzzleValues.map { Cell(value: $0, isGiven: $0 != nil) })
    }

    func solutionBoard() -> Board {
        Board(cells: solutionValues.map { Cell(value: $0, isGiven: true) })
    }
}
