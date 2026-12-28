// ScoreCalculator.swift
// sudoku
//
// 완료한 판의 점수를 계산하는 순수 함수.
//
// 배치 근거: 점수는 솔버·생성기와 무관한 **게임 규칙**이라 `Core/Engine`에 두지 않는다.
// `Difficulty` 하나만 의존하고 부수효과가 없으므로 단독으로 테스트된다.
//
// 공식과 각 항의 근거는 `REQUIREMENTS.md` 06절에 기록했다. 여기에는 **왜 이 구조인지**와
// **왜 가드가 필요한지**를 남긴다.
//
// ## v2 공식 (로그시간 로지스틱 × 지수 오답패널티)
//
// v1(`기본점수 / max(1 + log₂(t/기준시간), 1) × 0.9^오답수`)은 "분모 하한" 클램프 때문에
// 기준시간 이하가 전부 만점으로 뭉쳤다(D9: Easy·Normal이 반복해서 딱 1000·2000점). 클램프는
// 그 지점부터 모두를 한 값으로 묶으므로 **평탄 구간**이 생긴다. v2는 클램프를 쓰지 않고 상·하한을
// **점근선**으로 만든다. 로지스틱은 전 구간에서 엄격히 단조라 평탄 구간이 수학적으로 존재할 수
// 없고(t=5초와 15초도 다른 점수), 상한이 점근선이라 0 나눗셈·점수 폭발·음수 점수가 구조적으로
// 불가능하다. 따라서 가드는 `log`의 정의역(t≥1)과 감점 뒤집힘(m≥0)만 막는다.

import Foundation

nonisolated enum ScoreCalculator {

    // MARK: - 난이도별 파라미터

    /// 난이도별 기본 점수. **par(기준시간)에 도달했을 때 받는 점수**다.
    /// par보다 빠르면 base를 넘고(최대 `maxTimeFactor`배), 느리면 base 아래로 내려간다.
    static func baseScore(for difficulty: Difficulty) -> Int {
        switch difficulty {
        case .easy: return 1000
        case .normal: return 2000
        case .hard: return 3600
        }
    }

    /// 난이도별 기준시간(초, `par`).
    ///
    /// **의미는 "보통 플레이 시간"이다** — 이 시간에 완료하면 정확히 `baseScore`를 받는다.
    /// v1의 referenceSeconds("최속 하한")와 의미가 반대다. par는 밸런싱의 유일한 민감 상수이며,
    /// 실측 플레이 분포가 모이면 이 값만 중앙값으로 재보정하면 곡선 모양은 그대로 평행 이동한다.
    static func referenceSeconds(for difficulty: Difficulty) -> Int {
        switch difficulty {
        case .easy: return 180
        case .normal: return 360
        case .hard: return 720
        }
    }

    // MARK: - 공유 상수 (전 난이도 동일)

    /// 로그-시간 로지스틱의 기울기. 클수록 par 부근에서 점수가 가파르게 변한다.
    static let timeSlope = 1.0

    /// 시간 계수의 진폭. `timeFactor ∈ (1 - timeAmplitude, 1 + timeAmplitude)`.
    /// `0.5`면 par에서 1.0(= base), 상한 1.5×base, 하한 0.5×base로 1.0 대칭이다.
    /// 이 대칭이 "par = base" 직관을 만든다.
    static let timeAmplitude = 0.5

    /// 오답 하나당 곱해지는 감점 계수.
    ///
    /// 지수형인 이유: 선형(`1 - 0.1 × 오답수`)은 11회에서 음수가 되므로 오답 개수 한도나
    /// 배율 하한 같은 보정이 필요하고, 그 보정을 관대하게 잡으면 **오답 제한을 끈 판에서
    /// 찍어서 빠르게 푸는 쪽이 정직한 플레이를 이긴다.** 지수형은 항상 양수라 보정이
    /// 원리적으로 필요 없다.
    ///
    /// 값이 `0.80`인 이유: OFF 찍기 방어의 수학적 조건은 `상점근 × β³ < 중점(1.0)`이다.
    /// `1.5 × 0.80³ = 0.768 < 1.0`이 성립하므로 "속도로 번 이득을 오답 3회가 반드시 상쇄"한다.
    /// v1의 0.90(0.90³ = 0.729)은 상점근 1.5를 곱하면 1.09로 중점을 넘어 찍기가 par 플레이를
    /// 이겼다. ON(최대 3회) 플레이어 체감은 오답 1회 ×0.80 vs ×0.90으로 2%p 차이뿐이다.
    static let mistakePenaltyBase = 0.80

    // MARK: - 시간 계수

    /// 소요 시간을 (하점근, 상점근) 사이의 단조감소 계수로 매핑한다.
    ///
    /// `timeFactor(par) == 1.0` (σ(0) = 0.5, 1.0 대칭). par보다 빠르면 1을 넘고 느리면 1 아래다.
    /// 평탄 구간이 없고(엄격 단조), 상·하한이 점근선이라 폭발·0 나눗셈이 불가능하다.
    static func timeFactor(elapsedSeconds: Int, par: Int) -> Double {
        let t = Double(max(elapsedSeconds, 1))
        let reference = Double(max(par, 1))
        let z = -timeSlope * (log(t) - log(reference))
        let sigmoid = 1 / (1 + exp(-z))
        return (1 - timeAmplitude) + 2 * timeAmplitude * sigmoid
    }

    // MARK: - 점수

    /// 완료한 판의 점수.
    ///
    /// - Parameters:
    ///   - difficulty: 실제 난이도(`GameState.difficulty`). 요청 난이도가 아니다 —
    ///     `GameRecord`도 실제 난이도를 기록하므로 둘을 일치시킨다.
    ///   - elapsedSeconds: 소요 시간.
    ///   - mistakeCount: 오답 횟수.
    ///
    /// 가드가 각각 막는 것:
    /// 1. `max(elapsedSeconds, 1)`(timeFactor 내부) — 0이면 `log(0)`이 `-infinity`가 된다.
    /// 2. `max(mistakeCount, 0)` — 음수면 감점이 **가점**으로 뒤집힌다.
    ///
    /// v1에 있던 "분모 하한" 가드는 로지스틱 구조에서 원리적으로 필요 없다. 상한이 점근선
    /// (`maxTimeFactor × base`)이라 아무리 빨라도 유한하고, 0 나눗셈 지점이 존재하지 않는다.
    ///
    /// 힌트 사용은 **입력이 아니다.** 점수에 반영하지 않고 기록만 한다
    /// (`REQUIREMENTS.md` 06절). 9단계에서 광고 보상 힌트가 들어오면 "힌트 1개"의 의미가
    /// 달라지므로 지금 감점 정책을 정하면 그때 다시 흔들린다.
    static func score(difficulty: Difficulty, elapsedSeconds: Int, mistakeCount: Int) -> Int {
        let base = Double(baseScore(for: difficulty))
        let factor = timeFactor(elapsedSeconds: elapsedSeconds, par: referenceSeconds(for: difficulty))
        let penalty = pow(mistakePenaltyBase, Double(max(mistakeCount, 0)))
        return Int((base * factor * penalty).rounded())
    }

    /// 완료한 판의 점수. `GameState`에서 입력을 뽑는 편의 오버로드.
    /// 호출부가 어느 필드를 넘길지 고르지 않게 해 실제/요청 난이도 혼동을 막는다.
    static func score(for state: GameState) -> Int {
        score(
            difficulty: state.difficulty,
            elapsedSeconds: state.elapsedSeconds,
            mistakeCount: state.mistakeCount
        )
    }
}
