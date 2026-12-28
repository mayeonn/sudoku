// ScoreCalculatorTests.swift
// sudokuTests
//
// 점수 계산 순수 함수. 공식은 `REQUIREMENTS.md` 06절에 있다.
//
// 이 파일이 고정하려는 것은 "어떤 숫자가 나오는가"보다 **가드가 없으면 무엇이 깨지는가**다.
// 원래 공식(`기본점수 / (1 + log₂(t/T)) × 오답패널티`)은 세 구간에서 깨졌고, 그 구간을
// 각각 테스트로 못박는다. 값 자체는 밸런스 튜닝에서 바뀔 수 있으므로 단정은 성질 위주로 둔다.

import Foundation
import Testing

@testable import sudoku

struct ScoreCalculatorTests {

    // MARK: - 상수

    @Test func baseScoreAndReferenceRiseWithDifficulty() {
        #expect(ScoreCalculator.baseScore(for: .easy) == 1000)
        #expect(ScoreCalculator.baseScore(for: .normal) == 2000)
        #expect(ScoreCalculator.baseScore(for: .hard) == 3000)
        #expect(ScoreCalculator.referenceSeconds(for: .easy) == 60)
        #expect(ScoreCalculator.referenceSeconds(for: .normal) == 120)
        #expect(ScoreCalculator.referenceSeconds(for: .hard) == 240)
    }

    // MARK: - 기준선

    /// 소요시간 == 기준시간, 오답 0이면 분모 1 · 패널티 1이므로 정확히 기본 점수다.
    @Test func solvingAtReferenceTimeWithoutMistakesScoresBase() {
        for difficulty in Difficulty.allCases {
            let score = ScoreCalculator.score(
                difficulty: difficulty,
                elapsedSeconds: ScoreCalculator.referenceSeconds(for: difficulty),
                mistakeCount: 0
            )
            #expect(score == ScoreCalculator.baseScore(for: difficulty))
        }
    }

    /// 기준시간의 2배·4배에서 분모가 2·3이 된다(로그 감쇠 형태 자체를 고정).
    @Test func scoreDecaysLogarithmicallyWithTime() {
        let reference = ScoreCalculator.referenceSeconds(for: .hard)
        let base = ScoreCalculator.baseScore(for: .hard)
        let double = ScoreCalculator.score(
            difficulty: .hard, elapsedSeconds: reference * 2, mistakeCount: 0)
        let quadruple = ScoreCalculator.score(
            difficulty: .hard, elapsedSeconds: reference * 4, mistakeCount: 0)
        #expect(double == Int((Double(base) / 2).rounded()))
        #expect(quadruple == Int((Double(base) / 3).rounded()))
    }

    // MARK: - 가드 1: 소요시간 0

    /// `log2(0)`은 `-infinity`다. 클램프가 없으면 분모가 `-infinity`가 되어 점수가 0 또는
    /// NaN이 되고, `Int` 변환에서 트랩할 수 있다.
    @Test func zeroElapsedSecondsIsClampedAndScoresBase() {
        let score = ScoreCalculator.score(difficulty: .easy, elapsedSeconds: 0, mistakeCount: 0)
        #expect(score == ScoreCalculator.baseScore(for: .easy))
        // 음수 소요시간도 같은 클램프에 걸린다(도달 불가 입력이지만 트랩을 만들지 않는다).
        let negative = ScoreCalculator.score(
            difficulty: .easy, elapsedSeconds: -10, mistakeCount: 0)
        #expect(negative == ScoreCalculator.baseScore(for: .easy))
    }

    // MARK: - 가드 2: 음수 오답

    /// 음수 오답이면 `pow(0.9, 음수)`가 1보다 커져 **감점이 가점으로 뒤집힌다.**
    @Test func negativeMistakeCountIsClampedAndNeverIncreasesScore() {
        let reference = ScoreCalculator.referenceSeconds(for: .normal)
        let base = ScoreCalculator.score(
            difficulty: .normal, elapsedSeconds: reference, mistakeCount: 0)
        let negative = ScoreCalculator.score(
            difficulty: .normal, elapsedSeconds: reference, mistakeCount: -5)
        #expect(negative == base)
        #expect(negative <= ScoreCalculator.baseScore(for: .normal))
    }

    // MARK: - 가드 3: 분모 하한 (옛 공식이 깨졌던 구간)

    /// **기준시간의 절반은 옛 공식의 0 나눗셈 지점이다**(`1 + log₂(0.5) = 0`).
    /// 하한이 있으면 그냥 만점이 된다.
    @Test func halfOfReferenceTimeWasTheOldDivideByZeroPoint() {
        for difficulty in Difficulty.allCases {
            let half = ScoreCalculator.referenceSeconds(for: difficulty) / 2
            let score = ScoreCalculator.score(
                difficulty: difficulty, elapsedSeconds: half, mistakeCount: 0)
            #expect(score == ScoreCalculator.baseScore(for: difficulty))
        }
    }

    /// 기준시간보다 빠른 구간 전체에서 점수가 기본 점수를 **넘지 않는다.**
    /// 하한이 없으면 기준시간 부근에서 수만 점으로 폭발하고, 절반보다 빠르면 음수가 된다.
    @Test func fasterThanReferenceNeverExceedsBaseAndNeverGoesNegative() {
        let base = ScoreCalculator.baseScore(for: .hard)
        let reference = ScoreCalculator.referenceSeconds(for: .hard)
        for seconds in 1...reference {
            let score = ScoreCalculator.score(
                difficulty: .hard, elapsedSeconds: seconds, mistakeCount: 0)
            #expect(score == base, "기준시간 이하는 모두 만점이어야 한다(t=\(seconds))")
        }
    }

    /// 점수는 어떤 입력에서도 음수가 되지 않는다.
    @Test func scoreIsNeverNegative() {
        for difficulty in Difficulty.allCases {
            for seconds in [0, 1, 30, 240, 3600, 86400] {
                for mistakes in [0, 1, 3, 11, 50, 500] {
                    let score = ScoreCalculator.score(
                        difficulty: difficulty, elapsedSeconds: seconds, mistakeCount: mistakes)
                    #expect(score >= 0)
                }
            }
        }
    }

    // MARK: - 오답 패널티

    /// 오답 제한 ON 구간(최대 3회)에서 지수형이 선형과 거의 같다.
    /// 비선형으로 바꾼 것이 기본 설정 플레이어의 체감을 바꾸지 않는다는 근거다.
    @Test func exponentialPenaltyMatchesLinearWithinMistakeLimit() {
        for mistakes in 0...3 {
            let exponential = pow(0.9, Double(mistakes))
            let linear = 1 - 0.1 * Double(mistakes)
            #expect(abs(exponential - linear) <= 0.03)
        }
    }

    /// 오답이 늘면 점수가 단조 감소한다. 선형과 달리 음수 구간이 없다.
    @Test func penaltyIsMonotonicAndStaysPositiveBeyondLinearZero() {
        let reference = ScoreCalculator.referenceSeconds(for: .hard)
        var previous = Int.max
        for mistakes in 0...60 {
            let score = ScoreCalculator.score(
                difficulty: .hard, elapsedSeconds: reference, mistakeCount: mistakes)
            #expect(score <= previous)
            previous = score
        }
        // 선형 패널티라면 11회에서 0, 그 이상은 음수였다. 지수형은 양수를 유지한다.
        #expect(
            ScoreCalculator.score(difficulty: .hard, elapsedSeconds: reference, mistakeCount: 11)
                > 0)
    }

    /// **찍기가 정직한 플레이를 이기지 못한다.** 지수형을 택한 직접적 근거이므로 고정한다.
    /// 선형 + 배율 하한 0.5였다면 찍기 1135점 vs 정직 929점으로 역전됐다.
    @Test func bruteForcingWithManyMistakesDoesNotOutscoreHonestPlay() {
        let honest = ScoreCalculator.score(
            difficulty: .hard, elapsedSeconds: 900, mistakeCount: 1)
        let bruteForce = ScoreCalculator.score(
            difficulty: .hard, elapsedSeconds: 300, mistakeCount: 30)
        #expect(bruteForce < honest)
    }

    // MARK: - GameState 오버로드

    /// 편의 오버로드가 **실제 난이도**를 쓴다(요청 난이도가 아니다).
    /// `GameRecord`도 실제 난이도를 기록하므로 둘이 어긋나면 기록과 점수가 불일치한다.
    @Test func stateOverloadUsesActualDifficultyNotRequested() {
        var state = Self.completedState(difficulty: .easy, requested: .hard)
        state.elapsedSeconds = ScoreCalculator.referenceSeconds(for: .easy)
        state.mistakeCount = 0

        #expect(ScoreCalculator.score(for: state) == ScoreCalculator.baseScore(for: .easy))
        #expect(ScoreCalculator.score(for: state) != ScoreCalculator.baseScore(for: .hard))
    }

    @Test func stateOverloadMatchesExplicitInputs() {
        var state = Self.completedState(difficulty: .normal, requested: .normal)
        state.elapsedSeconds = 777
        state.mistakeCount = 2

        #expect(
            ScoreCalculator.score(for: state)
                == ScoreCalculator.score(
                    difficulty: .normal, elapsedSeconds: 777, mistakeCount: 2))
    }

    // MARK: - 픽스처

    private static func completedState(
        difficulty: Difficulty,
        requested: Difficulty
    ) -> GameState {
        let solution = (0..<81).map { index -> Int in
            let (row, column) = (index / 9, index % 9)
            return ((row * 3 + row / 3 + column) % 9) + 1
        }
        return GameState(
            puzzleID: "score-fixture",
            requestedDifficulty: requested,
            difficulty: difficulty,
            puzzleBoard: solution.map { Optional($0) },
            solutionBoard: solution,
            requiresGuessing: false
        )
    }
}
