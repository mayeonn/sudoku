// ScoreCalculatorTests.swift
// sudokuTests
//
// 점수 계산 순수 함수(v2). 공식은 `REQUIREMENTS.md` 06절에 있다.
//
// v2는 로그시간 로지스틱 × 지수 오답패널티다. 이 파일이 고정하려는 것:
// 1. **par에서 점수 = base** (TF(par) = 1.0 대칭 앵커). 밸런싱 직관의 근거.
// 2. **평탄 구간이 없다** (엄격 단조). D9를 해소한 핵심 성질.
// 3. **상·하한이 점근선이라 폭발·0 나눗셈·음수가 불가능하다** (v1의 분모 하한 가드가 더 이상
//    필요 없음을 성질로 고정).
// 4. **찍기가 정직한 플레이를 이기지 못한다** (지수 패널티를 택한 직접적 근거).
// 상수 값 자체는 밸런스 튜닝에서 바뀔 수 있으므로 단정은 성질 위주로 둔다.

import Foundation
import Testing

@testable import sudoku

struct ScoreCalculatorTests {

    // MARK: - 상수

    @Test func baseScoreAndParRiseWithDifficulty() {
        #expect(ScoreCalculator.baseScore(for: .easy) == 1000)
        #expect(ScoreCalculator.baseScore(for: .normal) == 2000)
        #expect(ScoreCalculator.baseScore(for: .hard) == 3600)
        #expect(ScoreCalculator.referenceSeconds(for: .easy) == 180)
        #expect(ScoreCalculator.referenceSeconds(for: .normal) == 360)
        #expect(ScoreCalculator.referenceSeconds(for: .hard) == 720)
        // 난이도별 base가 서로 다르다(홈 "최고 점수"가 base 격차로 자연히 Hard에서 나온다).
        #expect(ScoreCalculator.baseScore(for: .easy) < ScoreCalculator.baseScore(for: .normal))
        #expect(ScoreCalculator.baseScore(for: .normal) < ScoreCalculator.baseScore(for: .hard))
    }

    // MARK: - par = base 앵커

    /// 소요시간 == par, 오답 0이면 timeFactor가 정확히 1.0이므로 점수 = base다.
    /// "보통 플레이 = base"라는 밸런싱 직관의 근거이자 1.0 대칭의 증거다.
    @Test func solvingAtParWithoutMistakesScoresExactlyBase() {
        for difficulty in Difficulty.allCases {
            let score = ScoreCalculator.score(
                difficulty: difficulty,
                elapsedSeconds: ScoreCalculator.referenceSeconds(for: difficulty),
                mistakeCount: 0
            )
            #expect(score == ScoreCalculator.baseScore(for: difficulty))
        }
    }

    /// par보다 빠르면 base를 넘고, 느리면 base 아래로 내려간다(단조성의 par 기준 확인).
    @Test func fasterThanParExceedsBaseAndSlowerFallsBelow() {
        for difficulty in Difficulty.allCases {
            let par = ScoreCalculator.referenceSeconds(for: difficulty)
            let base = ScoreCalculator.baseScore(for: difficulty)
            let faster = ScoreCalculator.score(
                difficulty: difficulty, elapsedSeconds: par / 2, mistakeCount: 0)
            let slower = ScoreCalculator.score(
                difficulty: difficulty, elapsedSeconds: par * 2, mistakeCount: 0)
            #expect(faster > base)
            #expect(slower < base)
        }
    }

    // MARK: - 평탄 구간 없음 (D9 해소)

    /// v1은 par(기준시간) 이하가 전부 만점으로 뭉쳤다(D9). v2는 아주 빠른 구간에서도
    /// 1초 단위로 점수가 **엄격히 감소**해 평탄 구간이 존재하지 않는다.
    @Test func scoreIsStrictlyDecreasingInTimeWithNoFlatRegion() {
        // 극단적으로 빠른 구간(옛 공식이 만점으로 뭉쳤던 영역)에서도 모든 인접 시점이 다르다.
        var previous = Int.max
        for seconds in 1...120 {
            let score = ScoreCalculator.score(
                difficulty: .easy, elapsedSeconds: seconds, mistakeCount: 0)
            #expect(score < previous, "t=\(seconds)에서 점수가 평탄하다(v1 D9 재발)")
            previous = score
        }
    }

    /// 느린 구간까지 포함해 전 구간이 단조 감소다(점근선 사이에서 끊김 없이 하강).
    @Test func scoreDecreasesMonotonicallyAcrossWideTimeRange() {
        var previous = Int.max
        for seconds in stride(from: 1, through: 7200, by: 13) {
            let score = ScoreCalculator.score(
                difficulty: .normal, elapsedSeconds: seconds, mistakeCount: 0)
            #expect(score <= previous)
            previous = score
        }
    }

    // MARK: - 상·하한 점근선 (v1의 분모 하한 가드가 불필요함을 고정)

    /// 아무리 빨라도 점수가 폭발하지 않는다. 상한은 `(1 + timeAmplitude) × base`에 가까운
    /// 유한값이며 절대 넘지 않는다. v1은 기준시간 부근에서 수만 점으로 폭발했다.
    @Test func scoreIsBoundedAboveByUpperAsymptote() {
        for difficulty in Difficulty.allCases {
            let base = Double(ScoreCalculator.baseScore(for: difficulty))
            let ceiling = Int((base * (1 + ScoreCalculator.timeAmplitude)).rounded())
            for seconds in [1, 2, 5, 10] {
                let score = ScoreCalculator.score(
                    difficulty: difficulty, elapsedSeconds: seconds, mistakeCount: 0)
                #expect(score <= ceiling)
            }
        }
    }

    /// 아무리 느려도 점수가 하점근(`(1 - timeAmplitude) × base`) 아래로 떨어지지 않고,
    /// 음수도 되지 않는다.
    @Test func scoreIsBoundedBelowByLowerAsymptote() {
        for difficulty in Difficulty.allCases {
            let base = Double(ScoreCalculator.baseScore(for: difficulty))
            let floor = Int((base * (1 - ScoreCalculator.timeAmplitude)).rounded()) - 1
            for seconds in [3600, 86400, 1_000_000] {
                let score = ScoreCalculator.score(
                    difficulty: difficulty, elapsedSeconds: seconds, mistakeCount: 0)
                #expect(score >= floor)
                #expect(score >= 0)
            }
        }
    }

    // MARK: - 가드 1: 소요시간 0/음수

    /// `log(0)`은 `-infinity`다. `max(elapsedSeconds, 1)` 클램프가 없으면 timeFactor가 깨진다.
    /// 클램프 뒤에는 t=1과 동일한(상한에 가까운) 유한 점수가 나온다.
    @Test func zeroAndNegativeElapsedSecondsAreClampedToOne() {
        for difficulty in Difficulty.allCases {
            let atOne = ScoreCalculator.score(
                difficulty: difficulty, elapsedSeconds: 1, mistakeCount: 0)
            let zero = ScoreCalculator.score(
                difficulty: difficulty, elapsedSeconds: 0, mistakeCount: 0)
            let negative = ScoreCalculator.score(
                difficulty: difficulty, elapsedSeconds: -10, mistakeCount: 0)
            #expect(zero == atOne)
            #expect(negative == atOne)
        }
    }

    // MARK: - 가드 2: 음수 오답

    /// 음수 오답이면 `pow(0.80, 음수)`가 1보다 커져 **감점이 가점으로 뒤집힌다.**
    /// `max(mistakeCount, 0)` 클램프가 이를 막아 오답 0과 같은 점수를 준다.
    @Test func negativeMistakeCountIsClampedAndNeverIncreasesScore() {
        let par = ScoreCalculator.referenceSeconds(for: .normal)
        let zero = ScoreCalculator.score(
            difficulty: .normal, elapsedSeconds: par, mistakeCount: 0)
        let negative = ScoreCalculator.score(
            difficulty: .normal, elapsedSeconds: par, mistakeCount: -5)
        #expect(negative == zero)
    }

    /// 어떤 입력에서도 점수가 음수가 아니다.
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

    /// 오답이 늘면 점수가 단조 감소하고, 선형과 달리 음수 구간이 없다.
    @Test func penaltyIsMonotonicAndStaysPositiveBeyondLinearZero() {
        let par = ScoreCalculator.referenceSeconds(for: .hard)
        var previous = Int.max
        for mistakes in 0...60 {
            let score = ScoreCalculator.score(
                difficulty: .hard, elapsedSeconds: par, mistakeCount: mistakes)
            #expect(score <= previous)
            previous = score
        }
        // 선형(1 - 0.1m) 패널티라면 11회에서 0, 이상은 음수였다. 지수형은 양수를 유지한다.
        #expect(
            ScoreCalculator.score(difficulty: .hard, elapsedSeconds: par, mistakeCount: 11) > 0)
    }

    /// 오답 1회가 정확히 `mistakePenaltyBase`배다(패널티 형태 자체를 고정).
    @Test func oneMistakeMultipliesByPenaltyBase() {
        let par = ScoreCalculator.referenceSeconds(for: .normal)
        let clean = Double(
            ScoreCalculator.score(difficulty: .normal, elapsedSeconds: par, mistakeCount: 0))
        let oneMistake = Double(
            ScoreCalculator.score(difficulty: .normal, elapsedSeconds: par, mistakeCount: 1))
        // par에서 clean == base이므로 oneMistake == round(base × 0.80).
        #expect(oneMistake == (clean * ScoreCalculator.mistakePenaltyBase).rounded())
    }

    // MARK: - 공정성: OFF 찍기 방어

    /// **OFF에서 찍어 빠르게 푼 판이 정직한 par 플레이를 이기지 못한다.**
    /// 지수 패널티(0.80)와 상점근(1.5)을 택한 직접적 근거이므로 고정한다.
    /// 수학적 조건: 상점근 × 0.80³ = 1.5 × 0.512 = 0.768 < 1.0(par 중점).
    @Test func bruteForcingFastWithManyMistakesDoesNotOutscoreHonestParPlay() {
        let honestPar = ScoreCalculator.score(
            difficulty: .normal,
            elapsedSeconds: ScoreCalculator.referenceSeconds(for: .normal),
            mistakeCount: 0)

        // 극단적으로 빠른(par의 1/3) 찍기 + 오답 3회.
        let bruteForce3 = ScoreCalculator.score(
            difficulty: .normal, elapsedSeconds: 120, mistakeCount: 3)
        // 더 많은 오답.
        let bruteForce6 = ScoreCalculator.score(
            difficulty: .normal, elapsedSeconds: 60, mistakeCount: 6)

        #expect(bruteForce3 < honestPar)
        #expect(bruteForce6 < honestPar)
    }

    /// v1에서 역전이 있던 고전 시나리오(느린 정직 vs 빠른 찍기)도 v2에서 역전이 없다.
    @Test func slowHonestPlayStillBeatsFastBruteForce() {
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
