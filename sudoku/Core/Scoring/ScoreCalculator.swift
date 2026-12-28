// ScoreCalculator.swift
// sudoku
//
// 칸 단위 즉시 가산 점수(6-5, v3)의 순수 함수 모음.
//
// 배치 근거: 점수는 솔버·생성기와 무관한 **게임 규칙**이라 `Core/Engine`에 두지 않는다.
// `Difficulty`·`SolveTechnique`만 의존하고 부수효과가 없으므로 단독으로 테스트된다.
//
// 현재 규칙은 `docs/requirements.md`와 `docs/architecture.md`에 있다. 설계 논의는 점수 모델 변경 PR에 남긴다.
//
// ## v3 모델 (칸 소유 봉인 점수)
//
// v1(로그 감쇠 전판 1회)·v2(로그시간 로지스틱 전판 1회)는 둘 다 **순서 무관**이고 점수가
// "판 전체의 함수"였다. v3는 사용자 확정 방향에 따라 **칸 단위 즉시 가산**으로 바꾼다:
// 정답 칸을 확정하는 순간의 경과초로 칸점수를 **봉인**하고(이 함수가 그 값을 계산),
// 판 점수는 봉인된 칸점수들의 합에서 오답 감산을 뺀 값이다. 봉인값은 `GameState.cellScores`가
// 소유하므로(이 enum은 계산만 함) undo/erase가 보드와 함께 되돌리면 점수가 저절로 정합을
// 맞춘다 — 파밍이 상태 모델에서 표현 불가능하다.
//
// 순서/경로 의존이다(그 칸을 언제 채웠나가 점수를 가른다). v1에 랭킹이 없고 기록은 난이도별
// 분리 조회라 이 성질이 허용된다(점수 모델 변경 PR 참조).

import Foundation

nonisolated enum ScoreCalculator {

    // MARK: - 난이도별 상수

    /// 칸점수의 t=0 절편이자 상한(`C0`). 난이도 변별의 **유일한 축**이다.
    /// 별도 difficultyMul을 두지 않는다 — 난이도 분기는 이 상수 하나에만 전파한다.
    static func baseCeiling(for difficulty: Difficulty) -> Int {
        switch difficulty {
        case .easy: return 1000
        case .normal: return 1300
        case .hard: return 1700
        }
    }

    /// 오답 1회당 고정 감산. 난이도 base에 비례(`round(C0 × 0.08)`)해 난이도 간 체감을 맞춘다.
    /// 감산을 `GameState.mistakeCount`(undo로 되돌아가지 않는 누적값)에 묶으므로
    /// "틀리고 undo로 패널티 회피"가 구조적으로 불가능하다.
    static func mistakePenalty(for difficulty: Difficulty) -> Int {
        Int((Double(baseCeiling(for: difficulty)) * mistakePenaltyRatio).rounded())
    }

    // MARK: - 공유 상수

    /// 초당 선형 감쇠(영상 레퍼런스 그대로). par 상수처럼 실측으로 재보정 가능.
    static let decayPerSecond = 4
    /// 시간 하한. 아무리 느려도 칸당 최소 이 점수(영상 레퍼런스 그대로).
    static let timeFloor = 640
    /// 오답 감산 비율(C0 대비).
    static let mistakePenaltyRatio = 0.08

    // MARK: - 칸점수 봉인

    /// 정답 칸을 확정하는 순간 봉인하는 칸점수.
    ///
    /// `clamp(C0 − k·t, floor, C0)`. 음수 소요시간은 t=0으로 클램프된다.
    /// 결과는 항상 `[floor, C0]` 사이이며 양수다.
    ///
    /// **"기법 난이도 보너스"는 두지 않는다.** 6-5b에서 칸별 기법 사전계산을 시도했으나, 어려운
    /// 기법(X-Wing·Swordfish)은 **후보를 지우는 보드 전이 사건**이지 특정 칸의 속성이 아니다 —
    /// 칸을 실제로 채우는 건 거의 항상 single이라 "칸의 난이도"가 존재하지 않는 상태로 드러났다
    /// (뱅크 측정: Hard도 칸별 기법이 전부 single). 어려운 칸을 빨리 꿰뚫으면 그 순간 높은
    /// 경과초로 높게 봉인되고 끙끙대면 낮게 봉인되므로, "통찰 보상"은 **시간 축이 이미** 표현한다.
    /// 존재하지 않는 칸 난이도에 배수를 붙이는 대신 그 개념 자체를 버린다(점수 모델 변경 PR 참조).
    ///
    /// - Parameters:
    ///   - elapsedSeconds: 그 칸을 확정한 순간의 경과초.
    ///   - difficulty: 실제 난이도(`GameState.difficulty`).
    static func cellScore(
        elapsedSeconds: Int,
        difficulty: Difficulty
    ) -> Int {
        let ceiling = baseCeiling(for: difficulty)
        let decayed = ceiling - decayPerSecond * max(elapsedSeconds, 0)
        let timed = min(max(decayed, timeFloor), ceiling)
        return timed
    }

    // MARK: - 판 점수 (파생)

    /// 봉인된 칸점수들의 합에서 오답 감산을 뺀 판 점수.
    /// 음수 방지 하한(`max(0, ...)`)은 "점수는 음수가 아니다"라는 도메인 불변식이다.
    ///
    /// - Parameters:
    ///   - cellScores: `GameState.cellScores`. nil이 아닌 칸만 합산된다.
    ///   - mistakeCount: 누적 오답 수.
    ///   - difficulty: 실제 난이도(오답 감산 크기를 결정).
    static func score(cellScores: [Int?], mistakeCount: Int, difficulty: Difficulty) -> Int {
        let gained = cellScores.compactMap { $0 }.reduce(0, +)
        let penalty = max(mistakeCount, 0) * mistakePenalty(for: difficulty)
        return max(0, gained - penalty)
    }

    /// 판 점수. `GameState`에서 입력을 뽑는 편의 오버로드.
    static func score(for state: GameState) -> Int {
        score(
            cellScores: state.cellScores,
            mistakeCount: state.mistakeCount,
            difficulty: state.difficulty
        )
    }
}
