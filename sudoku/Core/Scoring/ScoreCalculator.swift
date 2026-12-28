// ScoreCalculator.swift
// sudoku
//
// 완료한 판의 점수를 계산하는 순수 함수.
//
// 배치 근거: 점수는 솔버·생성기와 무관한 **게임 규칙**이라 `Core/Engine`에 두지 않는다.
// `Difficulty` 하나만 의존하고 부수효과가 없으므로 단독으로 테스트된다.
// 6-2단계의 기록 집계도 같은 성질(순수 계산)이라 이 폴더가 그 자리가 된다.
//
// 공식과 각 항의 근거는 `REQUIREMENTS.md` 06절에 기록했다. 여기에는 **왜 가드가 필요한지**를
// 남긴다 — 가드를 지우면 조용히 틀린 점수가 나오거나 앱이 죽는다.

import Foundation

nonisolated enum ScoreCalculator {

    /// 난이도별 기본 점수. 소요시간이 기준시간 이하일 때 받는 최대값이다.
    static func baseScore(for difficulty: Difficulty) -> Int {
        switch difficulty {
        case .easy: return 1000
        case .normal: return 2000
        case .hard: return 3000
        }
    }

    /// 난이도별 기준시간(초).
    ///
    /// **의미는 "최속 하한"이다** — 목표 시간이 아니라 사실상 도달하기 어려운 빠른 시간이며,
    /// 이 시간 이하는 모두 기본 점수(만점)로 뭉친다. 목표 시간으로 해석하면 그보다 빠른
    /// 플레이가 흔해져 만점 구간이 넓어지고 상위권 변별력이 사라진다.
    static func referenceSeconds(for difficulty: Difficulty) -> Int {
        switch difficulty {
        case .easy: return 60
        case .normal: return 120
        case .hard: return 240
        }
    }

    /// 오답 하나당 곱해지는 감점 계수.
    ///
    /// 지수형인 이유: 선형(`1 - 0.1 × 오답수`)은 11회에서 음수가 되므로 오답 개수 한도나
    /// 배율 하한 같은 보정이 필요하고, 그 보정을 관대하게 잡으면 **오답 제한을 끈 판에서
    /// 찍어서 빠르게 푸는 쪽이 정직한 플레이를 이긴다.** 지수형은 항상 양수라 보정이
    /// 원리적으로 필요 없다. 오답 제한 ON(최대 3회) 구간에서는 선형과 거의 같아
    /// (0.729 vs 0.700) 기본 설정 플레이어의 체감은 바뀌지 않는다.
    static let mistakePenaltyBase = 0.9

    /// 완료한 판의 점수.
    ///
    /// - Parameters:
    ///   - difficulty: 실제 난이도(`GameState.difficulty`). 요청 난이도가 아니다 —
    ///     `GameRecord`도 실제 난이도를 기록하므로 둘을 일치시킨다.
    ///   - elapsedSeconds: 소요 시간.
    ///   - mistakeCount: 오답 횟수.
    ///
    /// 가드 셋이 각각 막는 것:
    /// 1. `max(elapsedSeconds, 1)` — 0이면 `log2(0)`이 `-infinity`가 된다.
    /// 2. `max(mistakeCount, 0)` — 음수면 감점이 **가점**으로 뒤집힌다.
    /// 3. `max(divisor, 1)` — 이 하한이 없으면 `소요시간 < 기준시간 / 2` 구간에서 공식이
    ///    깨진다. 기준시간의 절반에서 분모가 정확히 0이 되어 0으로 나누고(Double은
    ///    `infinity`를 만들고 `Int` 변환에서 **트랩**한다), 그보다 빠르면 분모가 음수가 되어
    ///    **가장 빨리 푼 사람이 최저점**을 받는다. 기준시간 부근에서는 분모가 0에 가까워
    ///    점수가 수만 점으로 폭발한다. 하한이 이 셋을 한 번에 닫고, 결과적으로 점수 상한을
    ///    기본 점수로 둔다.
    ///
    /// 힌트 사용은 **입력이 아니다.** 점수에 반영하지 않고 기록만 한다
    /// (`REQUIREMENTS.md` 06절). 9단계에서 광고 보상 힌트가 들어오면 "힌트 1개"의 의미가
    /// 달라지므로 지금 감점 정책을 정하면 그때 다시 흔들린다.
    static func score(difficulty: Difficulty, elapsedSeconds: Int, mistakeCount: Int) -> Int {
        let base = Double(baseScore(for: difficulty))
        let reference = Double(referenceSeconds(for: difficulty))
        let seconds = Double(max(elapsedSeconds, 1))
        let divisor = max(1 + log2(seconds / reference), 1)
        let penalty = pow(mistakePenaltyBase, Double(max(mistakeCount, 0)))
        return Int((base / divisor * penalty).rounded())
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
