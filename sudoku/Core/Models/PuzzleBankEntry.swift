// PuzzleBankEntry.swift
// sudoku
//
// 사전 생성 뱅크의 SwiftData 모델(6-3b). 골격(canonical skeleton) 단위로 저장하고,
// 서브할 때마다 `SudokuTransformation.random(rng:)`를 적용해 겉모습을 바꾼다.
//
// 9-2절 합의:
// - skeletonID(unique) · difficulty · puzzle · solution · useCount · lastServedOrdinal.
// - useCount == 5인 행은 lifetime 상한 tombstone으로 **유지**한다(삭제하지 않음) — canonical
//   골격 재유입을 막고, 전역 ordinal이 이 행들을 포함한 최대값에서 증가해야 한다.
// - 활성 골격은 useCount < 5인 항목. 난이도별 활성 골격이 20개 미만이면 보충을 시작해
//   25개에서 멈춘다.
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
    /// 이 골격이 서브된 횟수. 5에 도달하면 tombstone(비활성)이 되고 더 서브되지 않는다.
    var useCount: Int
    /// 이 골격이 마지막으로 서브된 전역 단조 ordinal. 쿨다운(최근 15판) 판정에 쓴다.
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

    /// 활성(서브 가능) 골격인지. lifetime 상한(5회)에 도달하면 tombstone이 되어 더 서브되지 않는다.
    var isActive: Bool { useCount < PuzzleBankEntry.lifetimeReuseLimit }

    /// 골격당 최대 재사용 횟수(사용자 확정, 상위 브리프 3절).
    static let lifetimeReuseLimit = 5

    /// 전역 쿨다운 창(최근 N판). 사용자 확정.
    static let cooldownWindow = 15

    /// 난이도별 목표 활성 골격 수. 사용자 확정.
    static let targetActiveCount = 25

    /// 난이도별 활성 골격이 이 값 미달이면 보충을 시작한다(6절 D17 제안, 9-2절 그대로 적용).
    static let refillTriggerThreshold = 20

    func puzzleBoard() -> Board {
        Board(cells: puzzleValues.map { Cell(value: $0, isGiven: $0 != nil) })
    }

    func solutionBoard() -> Board {
        Board(cells: solutionValues.map { Cell(value: $0, isGiven: true) })
    }
}
