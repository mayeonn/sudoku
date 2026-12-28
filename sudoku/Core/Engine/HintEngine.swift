// HintEngine.swift
// sudoku
//
// 힌트 한 번의 "무엇을 보여줄지"를 결정하는 순수 엔진.
// 2단계 Solver를 재활용하며 솔버 자체는 수정하지 않는다.
//
// 실행 경계: Solver.swift의 규약과 같다 — 모든 API는 nonisolated 동기 함수이고,
// MainActor 호출자(GameViewModel)는 Task.detached로 감싸야 한다.
//
// 입력은 values + isGiven + solution뿐이다. **플레이어의 연필 메모는 입력이 아니다.**
// (REQUIREMENTS 05절 미결 항목 결론) 메모를 근거로 삼으면
// - 메모를 하나도 적지 않은 플레이어는 힌트를 못 받고,
// - 잘못 지운 메모 때문에 힌트가 오답을 유도할 수 있다.
// 메모는 힌트의 '적용' 단계에서 쓰기 대상일 뿐이다.

import Foundation

// MARK: - HintPlacement / HintElimination

/// 힌트가 채울 칸. index는 flat index(0..<81, row-major).
/// Solver의 CellPosition을 UI/상태 계층이 쓰는 flat index로 변환해 전달한다.
nonisolated struct HintPlacement: Sendable, Equatable {
    let index: Int
    let value: Int
}

/// 힌트가 지울 후보. values는 오름차순.
nonisolated struct HintElimination: Sendable, Equatable {
    let index: Int
    let values: [Int]
}

// MARK: - HintStep

/// 논리 기법 하나로 설명되는 힌트.
/// placements가 비어 있지 않으면 값을 채우는 기법(Naked/Hidden Single),
/// 비어 있으면 후보만 제거하는 기법(Naked/Hidden Pair, Pointing Pair,
/// Box-Line Reduction, X-Wing, Swordfish)이다.
nonisolated struct HintStep: Sendable, Equatable {
    let technique: SolveTechnique
    /// 기법 성립 근거 셀 (row-major 정렬).
    let evidenceIndices: [Int]
    /// 기법이 다루는 숫자 (오름차순).
    let focusValues: [Int]
    let placements: [HintPlacement]
    let eliminations: [HintElimination]

    /// 값을 채우는 기법인지.
    var isPlacement: Bool { !placements.isEmpty }
}

// MARK: - HintReveal

/// 논리 단계를 제시할 수 없을 때의 fallback — 정답 보드에서 한 칸을 공개한다.
nonisolated struct HintReveal: Sendable, Equatable {
    let index: Int
    let value: Int
}

// MARK: - HintResolution

/// 힌트 한 번의 결정 결과.
/// - logical: 논리 기법으로 설명 가능.
/// - reveal: 논리 단계를 제시할 수 없어 정답 한 칸을 공개한다.
/// - unavailable: 공개할 수 있는 빈 칸이 없다(보드가 가득 찼거나, 남은 빈 칸의 정답 값이
///   오답 peer에 이미 놓여 있어 공개하면 규칙 위반이 되는 경우). 힌트를 소모하지 않는다.
nonisolated enum HintResolution: Sendable, Equatable {
    case logical(HintStep)
    case reveal(HintReveal)
    case unavailable

    /// 노란색으로 강조할 셀 집합.
    /// 근거 셀 + 배치/제거 대상 셀을 모두 포함한다.
    var highlightIndices: Set<Int> {
        switch self {
        case .logical(let step):
            var indices = Set(step.evidenceIndices)
            indices.formUnion(step.placements.map(\.index))
            indices.formUnion(step.eliminations.map(\.index))
            return indices
        case .reveal(let reveal):
            return [reveal.index]
        case .unavailable:
            return []
        }
    }
}

// MARK: - HintEngine

/// 힌트 결정 엔진. 상태를 갖지 않는 순수 함수 모음이다.
nonisolated enum HintEngine {

    /// 현재 보드에서 보여줄 힌트를 결정한다.
    ///
    /// - Parameters:
    ///   - values: 현재 보드에 보이는 값 81개(빈 칸은 nil).
    ///   - isGiven: 퍼즐이 준 칸 여부 81개.
    ///   - solution: 정답 보드 81개.
    ///
    /// 결정 순서:
    /// 1. 보드에 정답과 다른 값이 있으면 → reveal.
    ///    틀린 값이 남은 보드의 논리 추론은 잘못된 결론으로 이어지므로 제시하지 않는다.
    ///    다만 **오답 위치를 지목하지 않는다** — 그건 오답 검사 기능이지 힌트가 아니고,
    ///    즉시 오답 모드가 꺼져 있을 때 오답을 간접 노출하게 된다.
    /// 2. Solver.nextLogicalStep이 단계를 주면 → logical.
    /// 3. 논리 단계가 없으면(추측 필요 퍼즐 등) → reveal.
    /// 4. 공개할 수 있는 빈 칸이 없으면 → unavailable (미소모).
    ///    "공개할 수 있는"의 정의는 revealResolution 주석 참조 — 정답 값이 오답 peer에
    ///    이미 놓인 칸은 공개하면 중복 숫자를 만들므로 대상이 아니다.
    ///
    /// 동일 입력에 대해 항상 동일한 결과를 반환한다(Solver.nextLogicalStep의 결정성 + 최소 index 타이브레이크).
    nonisolated static func resolve(
        values: [Int?],
        isGiven: [Bool],
        solution: [Int]
    ) -> HintResolution {
        guard values.count == 81, isGiven.count == 81, solution.count == 81 else {
            return .unavailable
        }

        let board = Board(cells: (0..<81).map { Cell(value: values[$0], isGiven: isGiven[$0]) })

        // 1) 틀린 값이 남아 있으면 논리 추론을 신뢰할 수 없다.
        let hasWrongValue = (0..<81).contains { index in
            guard let value = values[index] else { return false }
            return value != solution[index]
        }
        if hasWrongValue {
            return revealResolution(values: values, solution: solution, board: board)
        }

        // 2) 논리 단계 탐색. 이 시점의 보드는 정답의 부분집합이므로 솔버의 결론도 정답과 일치한다.
        if let step = Solver.nextLogicalStep(board: board) {
            let hintStep = Self.hintStep(from: step)
            // 불변식 가드: 솔버 결론이 정답과 어긋나면 논리로 제시하지 않고 reveal로 강등한다.
            // 위 부분집합 논증이 깨지는 경우(솔버 결함 등)에 플레이어를 오답으로 유도하지 않기 위한 안전망이다.
            //
            // placement와 elimination **둘 다** 검사한다(Agent B 리뷰 반영). 두 경로가 같은
            // 논증에 기대므로 안전망도 대칭이어야 한다. elimination만 빠지면 잘못된 후보 제거가
            // '적용'을 통해 플레이어 메모에서 **정답 후보를 지운다**. 값은 그대로여서 오답 표시도
            // 뜨지 않고, 플레이어는 지워진 정답 후보를 근거로 추론을 이어가므로 placement 오유도보다
            // 발견이 더 늦다. 비용은 최대 81회 비교다.
            let placementsMatchSolution = hintStep.placements.allSatisfy { solution[$0.index] == $0.value }
            let eliminationsKeepSolution = hintStep.eliminations.allSatisfy {
                !$0.values.contains(solution[$0.index])
            }
            if placementsMatchSolution, eliminationsKeepSolution {
                return .logical(hintStep)
            }
            return revealResolution(values: values, solution: solution, board: board)
        }

        // 3) 논리 단계 없음 → fallback
        return revealResolution(values: values, solution: solution, board: board)
    }

    // MARK: - Fallback

    /// 정답 보드에서 빈 칸 하나를 골라 공개한다.
    /// 선택 기준: 후보 수가 가장 적은 빈 칸(플레이어가 가장 쉽게 납득할 칸),
    /// 동수면 가장 작은 flat index.
    ///
    /// 대상은 **정답 값이 아직 후보로 살아 있는** 빈 칸뿐이다.
    /// 보드에 오답이 있으면 그 오답이 peer의 정답 후보 비트를 지워 후보 수 0인 빈 칸이
    /// 생기고, 그 칸은 "후보 수 최소"에서 항상 1등이 된다. 그 칸을 공개해 적용하면
    /// 정답 값이 들어가지만 같은 행/열/박스에 같은 숫자가 두 개 보이게 된다
    /// (오답 칸은 그대로 남으므로).
    ///
    /// **그런 칸이 하나도 없으면 아무것도 공개하지 않고 `unavailable`을 반환한다.**
    /// 폴백으로 공개하는 쪽을 택하지 않은 이유:
    /// - 즉시 오답 모드가 꺼진 판(`errorMode == .manual`)에서는 오답 칸이 표시되지 않으므로
    ///   플레이어에게는 아무 표시 없이 규칙을 위반한 보드만 남고, 그것이 판당 하나뿐인
    ///   무료 힌트를 소모한 결과가 된다.
    /// - `unavailable`은 미소모다. 플레이어가 오답을 지우면 힌트가 그대로 다시 동작한다.
    ///   즉 회복 가능한 결과이고, 공개+소모는 회복 불가능한 결과다.
    /// 이로써 "힌트는 규칙 위반을 만들지 않는다"가 조건 없는 불변식이 된다.
    /// (`revealIsUnavailableWhenEverySolutionCandidateWasErasedByAWrongValue` 테스트가 고정한다.)
    private nonisolated static func revealResolution(
        values: [Int?],
        solution: [Int],
        board: Board
    ) -> HintResolution {
        let candidates = CandidateGrid(board: board)
        var bestIndex: Int?
        var bestCount = Int.max
        for index in 0..<81 where values[index] == nil {
            // 정답 값이 이미 후보에서 지워진 칸(오답 peer가 그 숫자를 점유)은 공개 대상이 아니다.
            guard candidates[index] & CandidateGrid.bit(for: solution[index]) != 0 else { continue }
            let count = CandidateGrid.count(of: candidates[index])
            if count < bestCount {
                bestCount = count
                bestIndex = index
            }
        }
        guard let bestIndex else { return .unavailable }
        return .reveal(HintReveal(index: bestIndex, value: solution[bestIndex]))
    }

    // MARK: - 변환

    /// SolveStep(CellPosition 기반)을 flat index 기반 HintStep으로 변환한다.
    private nonisolated static func hintStep(from step: SolveStep) -> HintStep {
        HintStep(
            technique: step.technique,
            evidenceIndices: step.evidenceCells.map(\.index),
            focusValues: step.focusValues,
            placements: step.placements.map { HintPlacement(index: $0.position.index, value: $0.value) },
            eliminations: step.eliminations.map { HintElimination(index: $0.position.index, values: $0.values) }
        )
    }
}
