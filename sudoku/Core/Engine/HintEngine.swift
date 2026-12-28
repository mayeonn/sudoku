// HintEngine.swift
// sudoku
//
// 힌트 한 번의 "무엇을 보여줄지"를 결정하는 순수 엔진.
// 2단계 Solver를 재활용하며 솔버 자체는 수정하지 않는다.
//
// 실행 경계: Solver.swift의 규약과 같다 — 모든 API는 nonisolated 동기 함수이고,
// MainActor 호출자(GameViewModel)는 Task.detached로 감싸야 한다.
// resolve(values:isGiven:solution:)는 throwing이다(6-3a) — Solver.nextLogicalStep의
// CancellationError를 변환하지 않고 그대로 전파한다.
//
// 입력은 values + isGiven + solution + 적용한 논리 단계(appliedSteps)다.
// **플레이어의 연필 메모는 입력이 아니다.** 후보 제거는 appliedSteps에서 파생하며
// 근거와 결과를 분리 저장하지 않는다.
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
    /// 이 칸에서 **지워지는** 값(오름차순).
    let values: [Int]
    /// 이 칸의 현재 **유효 후보 전체**(오름차순). 보드 값과 적용한 힌트 제거로 계산한
    /// 객관적 후보이며 플레이어 메모와 무관하다. 5-2 보드 미리보기(메모 없어도 제거
    /// 대상을 보여줌)와 적용 시 "빈 메모 칸을 유효 후보로 채운 뒤 제거"에 쓴다.
    /// `values ⊆ cellCandidates`.
    let cellCandidates: [Int]
}

/// 플레이어가 Apply한 후보 제거 논리의 영속 도메인 기록.
/// 결과 후보만 저장하지 않고 그 결과를 만든 기법과 근거를 함께 보존한다.
nonisolated struct AppliedHintStep: Sendable, Equatable {
    let technique: SolveTechnique
    let evidence: [HintEvidence]
    let constrainingHouses: [SolveHouse]
    let eliminatingHouses: [SolveHouse]
    let focusValues: [Int]
    let eliminations: [HintElimination]

    init(step: HintStep) {
        technique = step.technique
        evidence = step.evidence
        constrainingHouses = step.constrainingHouses
        eliminatingHouses = step.eliminatingHouses
        focusValues = step.focusValues
        eliminations = step.eliminations.map {
            HintElimination(index: $0.index, values: $0.values, cellCandidates: [])
        }
    }

    init(
        technique: SolveTechnique,
        evidence: [HintEvidence],
        constrainingHouses: [SolveHouse],
        eliminatingHouses: [SolveHouse],
        focusValues: [Int],
        eliminations: [HintElimination]
    ) {
        self.technique = technique
        self.evidence = evidence
        self.constrainingHouses = constrainingHouses
        self.eliminatingHouses = eliminatingHouses
        self.focusValues = focusValues
        self.eliminations = eliminations
    }

    func removingEliminations(at index: Int) -> AppliedHintStep? {
        let remaining = eliminations.filter { $0.index != index }
        guard !remaining.isEmpty else { return nil }
        return AppliedHintStep(
            technique: technique,
            evidence: evidence,
            constrainingHouses: constrainingHouses,
            eliminatingHouses: eliminatingHouses,
            focusValues: focusValues,
            eliminations: remaining
        )
    }

    /// 저장 경계가 호출하는 기법별 구조 검증. 후보 제거 기록은 임의 DTO가 아니라 Solver가
    /// 만들 수 있는 논리 단계의 모양만 허용한다.
    var isStructurallyValid: Bool {
        let patternIndices = evidence.compactMap { item -> Int? in
            guard item.role == .pattern else { return nil }
            return item.index
        }
        guard patternIndices.count == evidence.count,
            evidence == HintEngine.canonicalEvidence(evidence),
            !focusValues.isEmpty,
            focusValues == Array(Set(focusValues)).sorted(),
            focusValues.allSatisfy({ (1...9).contains($0) }),
            !eliminations.isEmpty,
            Set(eliminations.map(\.index)).count == eliminations.count,
            eliminations.allSatisfy({ elimination in
                (0..<81).contains(elimination.index)
                    && !elimination.values.isEmpty
                    && elimination.values == Array(Set(elimination.values)).sorted()
                    && elimination.values.allSatisfy { (1...9).contains($0) }
            })
        else { return false }

        let pattern = Set(patternIndices)
        let targets = Set(eliminations.map(\.index))
        let focus = Set(focusValues)
        let removed = eliminations.flatMap(\.values)

        switch technique {
        case .nakedSingle, .hiddenSingle:
            return false
        case .nakedPair:
            return pattern.count == 2 && focus.count == 2
                && constrainingHouses.count == 1
                && constrainingHouses == eliminatingHouses
                && pattern.isSubset(of: Set(constrainingHouses[0].indices))
                && targets.isSubset(of: Set(constrainingHouses[0].indices))
                && pattern.isDisjoint(with: targets)
                && removed.allSatisfy(focus.contains)
        case .hiddenPair:
            return pattern.count == 2 && focus.count == 2
                && constrainingHouses.count == 1
                && constrainingHouses == eliminatingHouses
                && pattern.isSubset(of: Set(constrainingHouses[0].indices))
                && targets.isSubset(of: pattern)
                && removed.allSatisfy { !focus.contains($0) }
        case .pointingPair:
            return (2...3).contains(pattern.count) && focus.count == 1
                && constrainingHouses.count == 1 && eliminatingHouses.count == 1
                && constrainingHouses[0].isBox && eliminatingHouses[0].isLine
                && pattern.isSubset(of: Set(constrainingHouses[0].indices))
                && pattern.isSubset(of: Set(eliminatingHouses[0].indices))
                && targets.isSubset(of: Set(eliminatingHouses[0].indices))
                && targets.isDisjoint(with: Set(constrainingHouses[0].indices))
                && removed.allSatisfy(focus.contains)
        case .boxLineReduction:
            return (2...3).contains(pattern.count) && focus.count == 1
                && constrainingHouses.count == 1 && eliminatingHouses.count == 1
                && constrainingHouses[0].isLine && eliminatingHouses[0].isBox
                && pattern.isSubset(of: Set(constrainingHouses[0].indices))
                && pattern.isSubset(of: Set(eliminatingHouses[0].indices))
                && targets.isSubset(of: Set(eliminatingHouses[0].indices))
                && targets.isDisjoint(with: Set(constrainingHouses[0].indices))
                && removed.allSatisfy(focus.contains)
        case .xWing:
            return pattern.count == 4 && focus.count == 1
                && constrainingHouses.count == 2 && eliminatingHouses.count == 2
                && Set(constrainingHouses).count == 2 && Set(eliminatingHouses).count == 2
                && SolveHouse.haveOppositeLineAxes(constrainingHouses, eliminatingHouses)
                && pattern.allSatisfy { index in
                    constrainingHouses.contains { house in house.indices.contains(index) }
                        && eliminatingHouses.contains { house in house.indices.contains(index) }
                }
                && constrainingHouses.allSatisfy { house in
                    (2...3).contains(pattern.intersection(house.indices).count)
                }
                && eliminatingHouses.allSatisfy { house in
                    !pattern.isDisjoint(with: house.indices)
                }
                && targets.isSubset(of: Set(eliminatingHouses.flatMap(\.indices)))
                && targets.isDisjoint(with: Set(constrainingHouses.flatMap(\.indices)))
                && removed.allSatisfy(focus.contains)
        case .swordfish:
            return (6...9).contains(pattern.count) && focus.count == 1
                && constrainingHouses.count == 3 && eliminatingHouses.count == 3
                && Set(constrainingHouses).count == 3 && Set(eliminatingHouses).count == 3
                && SolveHouse.haveOppositeLineAxes(constrainingHouses, eliminatingHouses)
                && pattern.allSatisfy { index in
                    constrainingHouses.contains { house in house.indices.contains(index) }
                        && eliminatingHouses.contains { house in house.indices.contains(index) }
                }
                && constrainingHouses.allSatisfy { house in
                    (2...3).contains(pattern.intersection(house.indices).count)
                }
                && eliminatingHouses.allSatisfy { house in
                    !pattern.isDisjoint(with: house.indices)
                }
                && targets.isSubset(of: Set(eliminatingHouses.flatMap(\.indices)))
                && targets.isDisjoint(with: Set(constrainingHouses.flatMap(\.indices)))
                && removed.allSatisfy(focus.contains)
        }
    }
}

private nonisolated extension SolveHouse {
    var isBox: Bool {
        if case .box = self { return true }
        return false
    }

    var isLine: Bool { !isBox }

    static func haveOppositeLineAxes(_ lhs: [SolveHouse], _ rhs: [SolveHouse]) -> Bool {
        let lhsRows = lhs.allSatisfy { if case .row = $0 { return true }; return false }
        let lhsColumns = lhs.allSatisfy { if case .column = $0 { return true }; return false }
        let rhsRows = rhs.allSatisfy { if case .row = $0 { return true }; return false }
        let rhsColumns = rhs.allSatisfy { if case .column = $0 { return true }; return false }
        return (lhsRows && rhsColumns) || (lhsColumns && rhsRows)
    }
}

// MARK: - HintEvidence

/// 근거 칸 하나와 **그 칸이 근거인 이유**.
///
/// 역할을 항목마다 붙이는 이유(5-1단계 합의): `.blockers([...])` / `.pattern([...])` 처럼
/// 배타 enum으로 나누면 **Hidden Single을 표현할 수 없다.** Hidden Single의 근거는
/// "house의 어느 빈 칸들을 확인했는가"(패턴)와 "그 칸들에서 무엇이 이 값을 막았는가"(blocker)
/// 두 조각이 **동시에** 필요하다. 앞을 빼면 나머지 칸을 다 확인했다는 근거가 사라지고,
/// 뒤를 빼면 Naked Single에서 지적된 결함("무엇이 지웠는지 말하지 않는다")이 그대로 재현된다.
/// 즉 "single 계열에 패턴 칸이 없다"는 명제가 애초에 참이 아니므로 배타 enum이 강제해 줄
/// 것이 없다.
nonisolated struct HintEvidence: Sendable, Equatable, Hashable {
    /// 근거 칸의 flat index (0..<81).
    let index: Int
    let role: Role

    nonisolated enum Role: Sendable, Equatable, Hashable {
        /// 이 칸이 기법의 패턴을 이룬다(pair 2칸, X-Wing 4칸, Hidden Single의 house 빈 칸 …).
        case pattern
        /// 이 칸에 놓인 `value`가 `blockedIndex` 칸에서 그 값을 후보에서 지웠다.
        /// nakedSingle은 `blockedIndex`가 항상 대상 칸이고 `value`가 8종,
        /// hiddenSingle은 `value`가 고정이고 `blockedIndex`가 house의 다른 빈 칸들이다.
        ///
        /// `value`는 `focusValues`의 원소가 **아니다** — 지워진 값이다.
        /// 별 배열 둘로 병렬 관리하면 길이 불일치가 표현 가능해지므로 한 타입에 묶는다.
        case blocks(value: Int, blockedIndex: Int)
    }

    /// 결정적 정렬 키. `value`까지 포함해 **단사**로 만든다.
    /// "한 칸은 한 값을 갖는다"는 외부 사실에 전순서를 의존시키지 않기 위한 것이다.
    /// pattern이 blocks보다 앞, 그 다음 index → blockedIndex → value 오름차순.
    var sortKey: (Int, Int, Int, Int) {
        switch role {
        case .pattern:
            return (0, index, -1, 0)
        case .blocks(let value, let blockedIndex):
            return (1, index, blockedIndex, value)
        }
    }
}

// MARK: - HintStep

/// 논리 기법 하나로 설명되는 힌트.
/// placements가 비어 있지 않으면 값을 채우는 기법(Naked/Hidden Single),
/// 비어 있으면 후보만 제거하는 기법(Naked/Hidden Pair, Pointing Pair,
/// Box-Line Reduction, X-Wing, Swordfish)이다.
nonisolated struct HintStep: Sendable, Equatable {
    let technique: SolveTechnique
    /// 기법이 이 보드에서 성립하는 근거. `HintEngine.canonicalEvidence`가 정규화한 순서다.
    let evidence: [HintEvidence]
    /// 기법이 성립한 house. 문안이 이름으로 부른다.
    ///
    /// `SolveHouse`를 그대로 쓰는 이유: 이 타입은 좌표가 아니라 unit 번호만 담으므로
    /// flat index 변환이 필요하지 않다. `HintPlacement`/`HintElimination`이 별도 타입인 것은
    /// `CellPosition` → flat index 변환 때문이고, 변환이 없는 곳에 거울 타입을 만들면
    /// 정보가 늘지 않는 계층만 늘어난다.
    let constrainingHouses: [SolveHouse]
    /// 제거가 적용되는 house.
    let eliminatingHouses: [SolveHouse]
    /// 기법이 다루는 숫자 (오름차순).
    let focusValues: [Int]
    let placements: [HintPlacement]
    let eliminations: [HintElimination]
    /// 현재 패턴이 관찰하는 후보 사실과 교차하는, 앞서 Apply한 논리 단계.
    let prerequisites: [AppliedHintStep]

    init(
        technique: SolveTechnique,
        evidence: [HintEvidence],
        constrainingHouses: [SolveHouse] = [],
        eliminatingHouses: [SolveHouse] = [],
        focusValues: [Int],
        placements: [HintPlacement],
        eliminations: [HintElimination],
        prerequisites: [AppliedHintStep] = []
    ) {
        self.technique = technique
        self.evidence = evidence
        self.constrainingHouses = constrainingHouses
        self.eliminatingHouses = eliminatingHouses
        self.focusValues = focusValues
        self.placements = placements
        self.eliminations = eliminations
        self.prerequisites = prerequisites
    }

    /// 값을 채우는 기법인지.
    var isPlacement: Bool { !placements.isEmpty }

    /// 근거 칸의 flat index만. 역할이 필요 없는 호출자(강조 계산)를 위한 파생값이다.
    var evidenceIndices: [Int] {
        evidence.map(\.index) + prerequisites.flatMap {
            $0.evidence.map(\.index) + $0.eliminations.map(\.index)
        }
    }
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

    /// 역할별로 나뉜 강조 집합.
    ///
    /// 옛 `highlightIndices`(근거 ∪ 대상 합집합)를 대체한다. 합집합은 한 색으로만 칠할 수
    /// 있었고, single 계열에서는 근거가 대상 칸 자신이라 노란 칸이 하나로 붕괴했다.
    var hintHighlight: HintHighlight {
        switch self {
        case .logical(let step):
            let targets = Set(step.placements.map(\.index))
                .union(step.eliminations.map(\.index))
            return HintHighlight(
                targetIndices: targets,
                // 대상 칸을 근거에서 뺀다. hiddenPair는 제거 대상이 패턴 칸 자신이므로
                // 이 결과가 빈 집합이다(8기법 중 유일). 답인 칸이 옅은 근거색에 묻히면
                // "어디가 답인지"가 사라지므로 렌더 관점에서는 이쪽이 맞다.
                // **`hasEvidence`를 이 값에서 파생하지 않는 이유가 여기 있다.**
                evidenceIndices: Set(step.evidenceIndices).subtracting(targets)
            )
        case .reveal(let reveal):
            return HintHighlight(targetIndices: [reveal.index])
        case .unavailable:
            return HintHighlight()
        }
    }

    /// 후보 제거 기법일 때 제거 대상 각 칸의 "미리보기"(유효 후보 전체 + 그중 지워지는 값).
    /// 메모 유무와 무관하게 보드에 "어느 칸에서 무엇이 지워지는지"를 보여주기 위한 값이다(5-2).
    /// placement/reveal/unavailable에는 빈 맵을 반환한다 — 값을 채우는 힌트는 미리보기가 아니라
    /// 대상 강조(`hintHighlight`)로 충분하다.
    var candidatePreview: [Int: HintCandidatePreview] {
        guard case .logical(let step) = self, !step.isPlacement else { return [:] }
        var preview: [Int: HintCandidatePreview] = [:]
        for elimination in step.eliminations {
            preview[elimination.index] = HintCandidatePreview(
                candidates: Set(elimination.cellCandidates),
                removed: Set(elimination.values)
            )
        }
        return preview
    }

    /// 근거 페이지에 **할 말이 있는지**. `HintPage` 전이가 이 값으로 갈린다.
    ///
    /// **`hintHighlight`에서 파생하지 않는다(의도적 비대칭).**
    /// `hintHighlight`는 "이 칸을 어떤 색으로 칠할지"를 답하므로 대상과 겹치는 근거를 지운다.
    /// 이 프로퍼티는 "설명할 것이 있는지"를 답한다. 두 질문이 다르므로 한쪽에서 다른 쪽을
    /// 유도하면 hiddenPair가 근거 페이지를 잃는다 — 그 기법에는 할 말이 분명히 있다
    /// ("이 줄에서 3과 5가 들어갈 수 있는 칸은 이 두 칸뿐입니다").
    ///
    /// `constrainingHouses` 항이 필요한 이유: 보드 값만으로 만든 후보 그리드에서는
    /// "후보 부재 ⟺ peer에 그 값이 있다"가 성립해 blocker가 항상 배정된다. 적용한 후보
    /// 제거를 누적하면(`analyzeDifficulty`와 같은 이유) 그 동치가 깨지고 hiddenSingle의
    /// `evidence`가 빌 수 있다. 그때도 house 이름만으로 문안이 성립한다.
    var hasEvidence: Bool {
        guard case .logical(let step) = self else { return false }
        return !step.evidence.isEmpty || !step.constrainingHouses.isEmpty
            || !step.prerequisites.isEmpty
    }
}

// MARK: - HintHighlight

/// 힌트 강조의 두 역할.
///
/// **영속화 대상이 아니다.** 5단계 결론("힌트 강조는 시트 세션에 딸린 표시 상태")을
/// 정규화 함수의 약속이 아니라 타입 경계로 만든다 — `GameStateSnapshot`에 대응 필드가
/// 없으므로 "세션 없는 강조가 디스크에 남는다"는 상태가 표현 불가능하다.
nonisolated struct HintHighlight: Sendable, Equatable {
    /// 답이 놓이거나 후보가 지워지는 칸. 강한 강조.
    var targetIndices: Set<Int> = []
    /// 그 판정을 정당화하는 칸. 옅은 강조.
    var evidenceIndices: Set<Int> = []

    static let empty = HintHighlight()

    var isEmpty: Bool { targetIndices.isEmpty && evidenceIndices.isEmpty }
}

// MARK: - HintCandidatePreview

/// 후보 제거 힌트가 한 칸에서 보여줄 미리보기(5-2).
/// `candidates`는 그 칸의 **유효 후보 전체**(보드 값 + 적용한 힌트 제거, 메모 무관),
/// `removed`는 그중 이 힌트가 지우는 값이다. `removed ⊆ candidates`. 보드는 candidates를
/// 옅게 그리고 removed를 지워질 것으로 강조한다. **영속 메모가 아니다** — 세션 표시
/// 상태이며 저장되지 않는다.
nonisolated struct HintCandidatePreview: Sendable, Equatable {
    var candidates: Set<Int> = []
    var removed: Set<Int> = []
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
    ///   - appliedSteps: 이미 Apply한 후보 제거 논리. 플레이어 연필 메모가 아니다.
    ///     비어 있으면 보드 값만으로 후보를 계산한다.
    ///
    /// 결정 순서:
    /// 1. 보드에 정답과 다른 값이 있으면 → reveal.
    ///    틀린 값이 남은 보드의 논리 추론은 잘못된 결론으로 이어지므로 제시하지 않는다.
    ///    다만 **오답 위치를 지목하지 않는다** — 오답 표시는 게임 입력 계층이 소유하고,
    ///    힌트는 현재 보드에서 다음 진행을 제공하는 책임만 갖는다.
    /// 2. Solver.nextLogicalStep이 단계를 주면 → logical.
    /// 3. 논리 단계가 없으면(추측 필요 퍼즐 등) → reveal.
    /// 4. 공개할 수 있는 빈 칸이 없으면 → unavailable (미소모).
    ///    "공개할 수 있는"의 정의는 revealResolution 주석 참조 — 정답 값이 오답 peer에
    ///    이미 놓인 칸은 공개하면 중복 숫자를 만들므로 대상이 아니다.
    ///
    /// 동일 입력에 대해 항상 동일한 결과를 반환한다(Solver.nextLogicalStep의 결정성 + 최소 index 타이브레이크).
    ///
    /// 취소(6-3a): `Solver.nextLogicalStep`이 throwing으로 전환됐으므로 그 경로의
    /// `CancellationError`를 그대로 전파한다. "단발 호출이라 보류"는 채택하지 않는다 —
    /// `HintEngine.resolve` → `Solver.nextLogicalStep` → 8개 기법 탐색까지 전체가 하나의
    /// bounded 작업이고, 그 안의 기법 탐색 경계 probe가 이 함수의 취소 응답성을 제공한다.
    nonisolated static func resolve(
        values: [Int?],
        isGiven: [Bool],
        solution: [Int],
        appliedSteps: [AppliedHintStep] = []
    ) throws -> HintResolution {
        try Task.checkCancellation()
        guard values.count == 81, isGiven.count == 81, solution.count == 81 else {
            return .unavailable
        }

        let extraEliminations = eliminationGrid(from: appliedSteps)
        let board = Board(cells: (0..<81).map { Cell(value: values[$0], isGiven: isGiven[$0]) })
        var candidates = CandidateGrid(board: board)
        candidates.applyExtraEliminations(extraEliminations)

        // 1) 틀린 값이 남아 있으면 논리 추론을 신뢰할 수 없다.
        let hasWrongValue = (0..<81).contains { index in
            guard let value = values[index] else { return false }
            return value != solution[index]
        }
        if hasWrongValue {
            return revealResolution(values: values, solution: solution, candidates: candidates)
        }

        // 2) 논리 단계 탐색. 이 시점의 보드는 정답의 부분집합이므로 솔버의 결론도 정답과 일치한다.
        // 이미 적용한 후보 제거를 넘기면 같은 Naked Pair 등이 반복되지 않고 다음 기법을 찾는다.
        if let step = try Solver.nextLogicalStep(board: board, extraEliminations: extraEliminations) {
            let hintStep = Self.hintStep(
                from: step,
                board: board,
                candidates: candidates,
                appliedSteps: appliedSteps
            )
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
            return revealResolution(values: values, solution: solution, candidates: candidates)
        }

        // 3) 논리 단계 없음 → fallback
        return revealResolution(values: values, solution: solution, candidates: candidates)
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
    /// - 공개한 정답이 기존 오답과 같은 행/열/박스에서 중복되어 규칙을 위반한 보드가 남고,
    ///   그것이 판당 한정된 무료 힌트를 소모한 결과가 된다.
    /// - `unavailable`은 미소모다. 플레이어가 오답을 지우면 힌트가 그대로 다시 동작한다.
    ///   즉 회복 가능한 결과이고, 공개+소모는 회복 불가능한 결과다.
    /// 이로써 "힌트는 규칙 위반을 만들지 않는다"가 조건 없는 불변식이 된다.
    /// (`revealIsUnavailableWhenEverySolutionCandidateWasErasedByAWrongValue` 테스트가 고정한다.)
    private nonisolated static func revealResolution(
        values: [Int?],
        solution: [Int],
        candidates: CandidateGrid
    ) -> HintResolution {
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

    /// SolveStep(CellPosition 기반)을 flat index 기반 HintStep으로 변환하고,
    /// 솔버가 싣지 않은 근거(single 계열 blocker)를 보드에서 재구성한다.
    ///
    /// 근거를 두 계층으로 나눈 기준: **솔버는 자기 탐색이 만든 사실만 싣고(성립 house,
    /// 패턴 칸), 보드만 있으면 결정적으로 재구성되는 사실은 여기서 만든다.**
    /// 보드 값만으로 만든 `CandidateGrid`에서는 꺼진 비트마다 그 값을 가진 peer가 있다.
    /// 이미 적용한 후보 제거를 누적하면 그 동치가 깨질 수 있다. 그때도 `hasEvidence`의
    /// house 항이 근거 페이지를 지킨다. `cellCandidates`는 누적 그리드를 써서, 이미 지운
    /// 후보를 미리보기·적용이 다시 깔지 않게 한다.
    private nonisolated static func hintStep(
        from step: SolveStep,
        board: Board,
        candidates: CandidateGrid,
        appliedSteps: [AppliedHintStep]
    ) -> HintStep {
        return HintStep(
            technique: step.technique,
            evidence: canonicalEvidence(evidence(for: step, board: board)),
            constrainingHouses: step.constrainingHouses,
            eliminatingHouses: step.eliminatingHouses,
            focusValues: step.focusValues,
            placements: step.placements.map { HintPlacement(index: $0.position.index, value: $0.value) },
            eliminations: step.eliminations.map {
                HintElimination(
                    index: $0.position.index,
                    values: $0.values,
                    cellCandidates: CandidateGrid.candidates(from: candidates[$0.position.index])
                )
            },
            prerequisites: prerequisites(
                for: step,
                board: board,
                appliedSteps: appliedSteps
            )
        )
    }

    /// 현재 기법의 탐지기가 읽는 후보 사실 중, 앞서 적용한 단계가 **현재 보드에서도 실제로
    /// 제거한 후보**만 선행 근거로 돌려준다. 단순 `(칸, 값)` 교차는 이후 배치 숫자가 같은
    /// 후보를 기계적으로 지운 경우에도 거짓 인과를 만들므로 사용하지 않는다.
    nonisolated static func prerequisites(
        for step: SolveStep,
        board: Board,
        appliedSteps: [AppliedHintStep]
    ) -> [AppliedHintStep] {
        let observedIndices: Set<Int>
        let observedValues: Set<Int>?
        switch step.technique {
        case .nakedSingle:
            observedIndices = Set(step.placements.map(\.position.index))
            observedValues = nil
        case .hiddenSingle, .hiddenPair, .pointingPair, .boxLineReduction, .xWing, .swordfish:
            observedIndices = Set(step.constrainingHouses.flatMap(\.indices))
            observedValues = Set(step.focusValues)
        case .nakedPair:
            observedIndices = Set(step.patternCells.map(\.index))
            observedValues = nil
        }

        var priorGrid = CandidateGrid(board: board)
        var result: [AppliedHintStep] = []
        for applied in appliedSteps {
            var relevantEliminations: [HintElimination] = []
            for elimination in applied.eliminations where observedIndices.contains(elimination.index) {
                let values = elimination.values.filter { value in
                    let wasCandidate = priorGrid[elimination.index] & CandidateGrid.bit(for: value) != 0
                    let isObserved = observedValues?.contains(value) ?? true
                    return wasCandidate && isObserved
                }
                if !values.isEmpty {
                    relevantEliminations.append(
                        HintElimination(index: elimination.index, values: values, cellCandidates: [])
                    )
                }
            }
            if !relevantEliminations.isEmpty {
                result.append(
                    AppliedHintStep(
                        technique: applied.technique,
                        evidence: applied.evidence,
                        constrainingHouses: applied.constrainingHouses,
                        eliminatingHouses: applied.eliminatingHouses,
                        focusValues: applied.focusValues,
                        eliminations: relevantEliminations
                    )
                )
            }
            priorGrid.applyExtraEliminations(eliminationGrid(from: [applied]))
        }
        return result
    }

    nonisolated static func eliminationGrid(from appliedSteps: [AppliedHintStep]) -> [Set<Int>] {
        var result = Array(repeating: Set<Int>(), count: 81)
        for step in appliedSteps {
            for elimination in step.eliminations where (0..<81).contains(elimination.index) {
                result[elimination.index].formUnion(elimination.values)
            }
        }
        return result
    }

    /// 결정적 순서 + 완전 중복 제거. `SolveStep.init`의 `patternCells.sorted()` 선례를 잇는다.
    /// 중복 제거는 `(role, index, blockedIndex, value)` **완전 일치**에만 적용한다 —
    /// 같은 칸이 서로 다른 칸을 막는 것은 중복이 아니라 별개 사실이다.
    nonisolated static func canonicalEvidence(_ evidence: [HintEvidence]) -> [HintEvidence] {
        var seen = Set<HintEvidence>()
        return
            evidence
            .filter { seen.insert($0).inserted }
            .sorted { $0.sortKey < $1.sortKey }
    }

    /// 기법별 근거 생산. 분기는 3개(nakedSingle / hiddenSingle / 나머지)이고 기법 수만큼
    /// 늘어나지 않는다. 하류(문안·렌더)에는 기법 분기가 없다.
    private nonisolated static func evidence(for step: SolveStep, board: Board) -> [HintEvidence] {
        switch step.technique {
        case .nakedSingle:
            guard let placement = step.placements.first else { return [] }
            return blockersForNakedSingle(
                target: placement.position,
                survivor: placement.value,
                board: board
            )
        case .hiddenSingle:
            guard let placement = step.placements.first,
                let house = step.constrainingHouses.first,
                let value = step.focusValues.first
            else { return [] }
            return evidenceForHiddenSingle(
                house: house,
                value: value,
                target: placement.position.index,
                board: board
            )
        case .nakedPair, .hiddenPair, .pointingPair, .boxLineReduction, .xWing, .swordfish:
            return step.patternCells.map { HintEvidence(index: $0.index, role: .pattern) }
        }
    }

    /// Naked Single의 근거: 지워진 값 8개마다 그 값을 가진 peer **한 칸**.
    ///
    /// 선택 규칙은 `Board.peers(row:column:)` 순서의 **first-match**다. 그 순서는
    /// 같은 행 오름차순 → 같은 열 오름차순 → 박스 잔여 오름차순이므로(Board.swift)
    /// 새 정렬 어휘를 만들지 않고 결과가 자연히 unit별로 뭉쳐 문안 조립에 유리하다.
    /// peer 20칸을 모두 칠하면 시각적 소음이고, 값마다 한 칸이면 논리적으로 충분하다.
    private nonisolated static func blockersForNakedSingle(
        target: CellPosition,
        survivor: Int,
        board: Board
    ) -> [HintEvidence] {
        let peers = Board.peers(row: target.row, column: target.column)
        var found: [Int: Int] = [:]  // 지워진 값 → blocker flat index
        for peer in peers {
            guard let value = board.cells[peer].value, value != survivor else { continue }
            if found[value] == nil { found[value] = peer }
        }
        return
            found
            .sorted { $0.key < $1.key }
            .map { HintEvidence(index: $0.value, role: .blocks(value: $0.key, blockedIndex: target.index)) }
    }

    /// Hidden Single의 근거: house의 **다른 빈 칸**들(패턴)과 그 칸에서 focus 값을 막은 peer들.
    ///
    /// 두 종류가 함께 필요한 이유: 패턴만 주면 "왜 나머지 칸을 다 확인했다고 볼 수 있는가"가
    /// 없고, blocker만 주면 "어느 범위를 본 것인가"가 없다.
    /// 이미 값이 채워진 house 칸은 근거를 만들지 않는다 — 플레이어가 눈으로 본다.
    private nonisolated static func evidenceForHiddenSingle(
        house: SolveHouse,
        value: Int,
        target: Int,
        board: Board
    ) -> [HintEvidence] {
        var result: [HintEvidence] = []
        for index in house.indices where index != target {
            guard board.cells[index].value == nil else { continue }
            result.append(HintEvidence(index: index, role: .pattern))
            let (row, column) = Board.position(from: index)
            for peer in Board.peers(row: row, column: column) {
                guard board.cells[peer].value == value else { continue }
                result.append(HintEvidence(index: peer, role: .blocks(value: value, blockedIndex: index)))
                break  // first-match: 한 칸이면 그 칸이 값을 받을 수 없음이 증명된다
            }
        }
        return result
    }
}
