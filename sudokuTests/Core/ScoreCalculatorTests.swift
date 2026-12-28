// ScoreCalculatorTests.swift
// sudokuTests
//
// 칸 단위 즉시 가산 점수(v3). 설계는 `.ai/requirements/6-5-cell-score.md`.
//
// 이 파일이 고정하는 것:
// 1. 칸점수 봉인 공식 — 선형 시간 감쇠 + 하한, 상한, 음수 소요시간 클램프.
// 2. 판 점수 = Σ cellScores − 오답감산, 음수 하한.
// 3. 가드 — 음수 소요시간/오답, floor/ceil 경계.
// 상수 값은 밸런싱이라 바뀔 수 있으므로 단정은 성질과 경계 위주로 둔다.

import Foundation
import Testing

@testable import sudoku

struct ScoreCalculatorTests {

    // MARK: - 난이도별 상수

    @Test func ceilingRisesWithDifficulty() {
        #expect(ScoreCalculator.baseCeiling(for: .easy) == 1000)
        #expect(ScoreCalculator.baseCeiling(for: .normal) == 1300)
        #expect(ScoreCalculator.baseCeiling(for: .hard) == 1700)
        #expect(ScoreCalculator.baseCeiling(for: .easy) < ScoreCalculator.baseCeiling(for: .normal))
        #expect(ScoreCalculator.baseCeiling(for: .normal) < ScoreCalculator.baseCeiling(for: .hard))
        // Easy ceiling은 timeFloor보다 충분히 높아야 시간 변별이 floor에 눌리지 않는다.
        #expect(ScoreCalculator.baseCeiling(for: .easy) > ScoreCalculator.timeFloor)
    }

    @Test func mistakePenaltyIsRatioOfCeiling() {
        for difficulty in Difficulty.allCases {
            let expected = Int(
                (Double(ScoreCalculator.baseCeiling(for: difficulty))
                    * ScoreCalculator.mistakePenaltyRatio).rounded())
            #expect(ScoreCalculator.mistakePenalty(for: difficulty) == expected)
            #expect(ScoreCalculator.mistakePenalty(for: difficulty) > 0)
        }
    }

    // MARK: - 칸점수 봉인

    /// t=0에서 칸점수는 상한(C0)이다(techniqueMul 1.0).
    @Test func cellScoreAtZeroTimeIsCeiling() {
        for difficulty in Difficulty.allCases {
            let score = ScoreCalculator.cellScore(elapsedSeconds: 0, difficulty: difficulty)
            #expect(score == ScoreCalculator.baseCeiling(for: difficulty))
        }
    }

    /// 시간이 흐르면 초당 `decayPerSecond`씩 선형 감소한다(하한 전까지).
    @Test func cellScoreDecaysLinearlyBeforeFloor() {
        let ceiling = ScoreCalculator.baseCeiling(for: .easy)
        let at10 = ScoreCalculator.cellScore(elapsedSeconds: 10, difficulty: .easy)
        let at20 = ScoreCalculator.cellScore(elapsedSeconds: 20, difficulty: .easy)
        #expect(at10 == ceiling - ScoreCalculator.decayPerSecond * 10)
        #expect(at20 == ceiling - ScoreCalculator.decayPerSecond * 20)
        #expect(at10 - at20 == ScoreCalculator.decayPerSecond * 10)
    }

    /// 충분히 느리면 하한(floor)에서 멈춘다.
    @Test func cellScoreClampsToFloorWhenSlow() {
        for difficulty in Difficulty.allCases {
            let slow = ScoreCalculator.cellScore(elapsedSeconds: 100_000, difficulty: difficulty)
            #expect(slow == ScoreCalculator.timeFloor)
        }
    }

    /// 음수 소요시간은 t=0으로 클램프되어 상한을 넘지 않는다.
    @Test func negativeElapsedClampsToCeilingNotAbove() {
        let ceiling = ScoreCalculator.baseCeiling(for: .normal)
        let negative = ScoreCalculator.cellScore(elapsedSeconds: -50, difficulty: .normal)
        #expect(negative == ceiling)
    }

    /// 칸점수는 항상 [floor, ceil] 사이다(techniqueMul 1.0).
    @Test func cellScoreStaysWithinFloorAndCeiling() {
        for difficulty in Difficulty.allCases {
            let ceiling = ScoreCalculator.baseCeiling(for: difficulty)
            for t in [0, 1, 50, 120, 500, 10_000] {
                let score = ScoreCalculator.cellScore(elapsedSeconds: t, difficulty: difficulty)
                #expect(score >= ScoreCalculator.timeFloor)
                #expect(score <= ceiling)
            }
        }
    }

    // MARK: - 판 점수 (파생)

    /// 봉인된 칸점수들의 합이다.
    @Test func scoreIsSumOfSealedCellScores() {
        var cells = [Int?](repeating: nil, count: 81)
        cells[0] = 1000
        cells[5] = 640
        cells[80] = 360
        let score = ScoreCalculator.score(cellScores: cells, mistakeCount: 0, difficulty: .easy)
        #expect(score == 1000 + 640 + 360)
    }

    /// 오답은 난이도별 고정 감산으로 점수를 깎는다.
    @Test func mistakesSubtractFixedPenalty() {
        var cells = [Int?](repeating: nil, count: 81)
        cells[0] = 2000
        let penalty = ScoreCalculator.mistakePenalty(for: .normal)
        let clean = ScoreCalculator.score(cellScores: cells, mistakeCount: 0, difficulty: .normal)
        let twoMistakes = ScoreCalculator.score(
            cellScores: cells, mistakeCount: 2, difficulty: .normal)
        #expect(clean == 2000)
        #expect(twoMistakes == 2000 - 2 * penalty)
    }

    /// 오답 감산이 합을 넘어도 점수는 음수가 되지 않는다(도메인 하한).
    @Test func scoreNeverGoesNegativeFromPenalty() {
        var cells = [Int?](repeating: nil, count: 81)
        cells[0] = 100
        let score = ScoreCalculator.score(cellScores: cells, mistakeCount: 999, difficulty: .hard)
        #expect(score == 0)
    }

    /// 음수 오답 수는 0으로 클램프되어 감점이 가점으로 뒤집히지 않는다.
    @Test func negativeMistakeCountIsClamped() {
        var cells = [Int?](repeating: nil, count: 81)
        cells[0] = 1000
        let score = ScoreCalculator.score(cellScores: cells, mistakeCount: -5, difficulty: .easy)
        #expect(score == 1000)
    }

    /// 봉인이 없으면(빈 보드) 점수는 0이다.
    @Test func emptyCellScoresGiveZero() {
        let cells = [Int?](repeating: nil, count: 81)
        #expect(ScoreCalculator.score(cellScores: cells, mistakeCount: 0, difficulty: .hard) == 0)
    }

    // MARK: - GameState 오버로드

    @Test func stateOverloadDerivesFromCellScoresAndMistakes() {
        var state = Self.emptyState(difficulty: .normal)
        state.cellScores[0] = 1400
        state.cellScores[1] = 640
        state.mistakeCount = 1
        let expected = 1400 + 640 - ScoreCalculator.mistakePenalty(for: .normal)
        #expect(ScoreCalculator.score(for: state) == expected)
    }

    // MARK: - 픽스처

    private static func emptyState(difficulty: Difficulty) -> GameState {
        let solution = (0..<81).map { index -> Int in
            let (row, column) = (index / 9, index % 9)
            return ((row * 3 + row / 3 + column) % 9) + 1
        }
        return GameState(
            puzzleID: "score-fixture",
            requestedDifficulty: difficulty,
            difficulty: difficulty,
            puzzleBoard: Array(repeating: nil, count: 81),
            solutionBoard: solution,
            isGiven: Array(repeating: false, count: 81),
            requiresGuessing: false
        )
    }
}
