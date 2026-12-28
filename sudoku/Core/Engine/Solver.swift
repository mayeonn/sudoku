// Solver.swift
// sudoku
//
// 스도쿠 논리 풀이 엔진.
// 8개 기법(Naked Single~Swordfish)을 순서대로 탐지하여 SolveStep을 생성하고,
// private SolvingState가 유일한 변경 통로(원자적 apply)를 통해 보드와 후보를 누적 갱신한다.
// 내부 backtracking은 solve와 countSolutions에서 재사용하되,
// nodeLimit으로 bounded되어 무한 실행을 방지한다.
//
// 공개 API (모두 throwing, 6-3a):
// - nextLogicalStep(board:extraEliminations:) throws → SolveStep?  (힌트용. extraEliminations가
//   없으면 동일 board 재호출 시 동일 결과. 적용한 후보 제거를 넘기면 다음 기법을 찾는다.)
// - solve(board:nodeLimit:) throws → (SolveResult, Board?)
// - countSolutions(board:upTo:nodeLimit:) throws → SolutionCount
// - analyzeDifficulty(board:nodeLimit:) throws → DifficultyAnalysis
//
// 취소: 각 API는 진입 즉시(사전 유효성 검사보다 먼저) Task.checkCancellation()을 호출하고,
// bounded loop·재귀 노드 경계에도 RNG를 소비하지 않는 probe를 둔다. CancellationError는
// searchExhausted나 nil 등 다른 결과로 변환하지 않고 그대로 전파한다.
//
// 실행 경계: 모든 API는 nonisolated 동기 함수. MainActor 호출자는 Task.detached로 감싸야 한다.

// MARK: - SolveTechnique

/// 솔버가 지원하는 8개 논리 기법. 탐색 우선순위 순서.
/// Easy: nakedSingle, hiddenSingle
/// Normal: nakedPair, hiddenPair, pointingPair, boxLineReduction
/// Hard: xWing, swordfish
///
/// Comparable rawValue 서열이 곧 난이도 사다리다.
/// swordfish는 X-Wing의 3행/3열 일반화로, X-Wing 바로 다음 순위에 위치한다.
nonisolated enum SolveTechnique: Int, Sendable, Comparable, CaseIterable {
    case nakedSingle = 0
    case hiddenSingle = 1
    case nakedPair = 2
    case hiddenPair = 3
    case pointingPair = 4
    case boxLineReduction = 5
    case xWing = 6
    case swordfish = 7

    nonisolated static func < (lhs: SolveTechnique, rhs: SolveTechnique) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

// MARK: - CellPosition

/// 보드 위 셀 좌표. row-major 정렬을 위해 Comparable 채택.
nonisolated struct CellPosition: Sendable, Equatable, Hashable, Comparable {
    let row: Int
    let column: Int

    var index: Int { row * 9 + column }

    nonisolated static func < (lhs: CellPosition, rhs: CellPosition) -> Bool {
        if lhs.row != rhs.row { return lhs.row < rhs.row }
        return lhs.column < rhs.column
    }
}

// MARK: - ValuePlacement

/// 솔버가 결정한 값 배치.
nonisolated struct ValuePlacement: Sendable, Equatable {
    let position: CellPosition
    let value: Int
}

// MARK: - CandidateElimination

/// 솔버가 결정한 후보 제거.
/// values는 오름차순 중복 제거.
nonisolated struct CandidateElimination: Sendable, Equatable {
    let position: CellPosition
    let values: [Int]
}

// MARK: - SolveHouse

/// 기법이 기대는 unit(행/열/박스) 하나.
///
/// 이 타입이 필요한 이유(5-1단계 합의): `allHouses()`가 `[[Int]]`를 반환해 **house 태그를
/// 지우고 있었다.** `findHiddenSingleInHouse`·`findNakedPairInHouse`·`findHiddenPairInHouse`가
/// 태그 없는 인덱스 배열만 받으므로 어느 종류의 house에서 성립했는지가 호출 지점에서
/// 소멸했고, 그 정보는 **밖에서 복원할 수 없다** — 패턴 칸이 행과 박스를 동시에 공유하고
/// 제거 대상이 그 교집합 안에만 있으면 두 해석이 모두 성립하기 때문이다.
/// 힌트 근거 문안이 "어느 줄에서 성립했는가"를 이름으로 부르므로 솔버가 태그를 실어 보낸다.
nonisolated enum SolveHouse: Sendable, Equatable, Hashable {
    case row(Int)  // 0..<9
    case column(Int)  // 0..<9
    case box(Int)  // 0..<9, boxRow * 3 + boxColumn

    /// 27개 house를 솔버 탐색 순서(행 → 열 → 박스)로 나열한다.
    ///
    /// 옛 `SolvingState.allHouses() -> [[Int]]`를 대체한다. 그 함수는 인덱스 배열만 돌려주어
    /// **어느 종류의 house인지를 지웠고**, 그래서 pair·hidden single이 "어디에서 성립했는가"를
    /// step에 실을 수 없었다. 힌트 근거 문안이 그 이름을 부르므로 태그를 유지한다.
    ///
    /// `static let`인 이유: 값이 보드에 의존하지 않는 순수 기하다. 옛 구현은 호출마다 27개
    /// 배열을 새로 할당했고 `findNakedPair`·`findHiddenPair`가 각각 호출해 `findNextStep`
    /// 1회당 54개를 만들었다. 한 번만 만든다.
    ///
    /// 이 순서가 결과의 일부다 — 같은 기법이 여러 house에서 동시에 성립하면 **먼저 걸린
    /// house가 채택된다.** 그래서 밖에서 복원할 수 없고 step에 실어 보내야 한다.
    nonisolated static let ordered: [SolveHouse] =
        (0..<9).map { SolveHouse.row($0) }
        + (0..<9).map { SolveHouse.column($0) }
        + (0..<9).map { SolveHouse.box($0) }

    /// 이 house에 속한 flat index 9개(오름차순). 순수 기하이므로 탐색도 이 값을 쓴다.
    var indices: [Int] {
        switch self {
        case .row(let r):
            return (0..<9).map { r * 9 + $0 }
        case .column(let c):
            return (0..<9).map { $0 * 9 + c }
        case .box(let b):
            let boxRowStart = (b / 3) * 3
            let boxColumnStart = (b % 3) * 3
            return (0..<3).flatMap { r in
                (0..<3).map { c in (boxRowStart + r) * 9 + boxColumnStart + c }
            }
        }
    }
}

// MARK: - SolveStep

/// 한 논리 기법 적용의 결과. 기법 이름, 근거, 대상 숫자, 배치/제거를 포함한다.
/// placements 또는 eliminations 중 최소 하나는 비어있지 않아야 한다(init precondition).
/// focusValues: 기법이 다루는 숫자 (오름차순 중복 제거).
/// placement로 인한 peer 비트 제거는 기계적 전파이므로 eliminations에 포함하지 않는다.
///
/// **`evidenceCells` → `patternCells` 개명(5-1단계)**: 옛 필드는 두 종류를 한 이름으로 담았다.
/// (1) 패턴을 이루는 칸(pair 2칸, X-Wing 4칸)과 (2) 대상 칸 자신. single 계열은 (1)이 없어
/// 빈자리에 **대상 칸을 넣었고**, 그 결과 `HintResolution`의 강조가 대상 칸 하나로 붕괴해
/// "왜 그 값인가"를 어디에서도 말할 수 없었다. 이제 이 필드에는 (1)만 남고 single 계열은
/// 빈 배열이며, "무엇이 후보를 지웠는가"는 `HintEngine`이 보드에서 재구성한다.
/// 근거를 두 계층으로 나눈 기준: **솔버는 자기 탐색이 만든 사실만 싣고, 보드만 있으면
/// 결정적으로 재구성되는 사실은 싣지 않는다.**
nonisolated struct SolveStep: Sendable, Equatable {
    let technique: SolveTechnique
    /// 기법의 패턴을 이루는 셀 좌표 (row-major 정렬).
    /// single 계열(nakedSingle, hiddenSingle)은 패턴 칸이 없으므로 **빈 배열**이다.
    let patternCells: [CellPosition]
    /// 기법이 성립한 house. nakedSingle은 빈 배열(제약이 peer 집합이고 특정 unit이 아니다),
    /// hiddenSingle·pair·pointing·box-line은 1개, X-Wing은 base 2줄, Swordfish는 base 3줄.
    let constrainingHouses: [SolveHouse]
    /// 제거가 적용되는 house. 문안이 이름으로 부르는 대상이다.
    /// `constrainingHouses`와 같은 값이어도 비우지 않는다 — 빈 배열의 의미를
    /// "해당 없음" 하나로 유지해야 문안이 `isEmpty` 분기 하나로 8기법을 덮는다.
    /// placement 기법(single 2종)은 빈 배열이다.
    let eliminatingHouses: [SolveHouse]
    let focusValues: [Int]
    let placements: [ValuePlacement]
    let eliminations: [CandidateElimination]

    nonisolated init(
        technique: SolveTechnique,
        patternCells: [CellPosition],
        constrainingHouses: [SolveHouse] = [],
        eliminatingHouses: [SolveHouse] = [],
        focusValues: [Int],
        placements: [ValuePlacement],
        eliminations: [CandidateElimination]
    ) {
        // 불변식: 최소 하나의 배치 또는 제거가 있어야 한다
        precondition(
            !placements.isEmpty || !eliminations.isEmpty,
            "SolveStep은 최소 하나의 placement 또는 elimination이 필요합니다.")
        self.technique = technique
        self.patternCells = patternCells.sorted()
        self.constrainingHouses = constrainingHouses
        self.eliminatingHouses = eliminatingHouses
        self.focusValues = focusValues.sorted()
        self.placements = placements
        self.eliminations = eliminations
    }
}

// MARK: - SolveResult

/// solve(board:) 호출 결과.
/// solved: 완전한 해를 찾음.
/// unsolvable: 모순 발생으로 해 없음.
/// searchExhausted: nodeLimit 도달로 탐색 중단. 해 존재 여부 미확정.
nonisolated enum SolveResult: Sendable, Equatable {
    case solved
    case unsolvable
    case searchExhausted
}

// MARK: - SolutionCount

/// countSolutions(board:upTo:) 호출 결과.
/// zero: 해 없음.
/// one: 유일해 확인.
/// multiple: 2개 이상의 해 존재 (upTo에 도달).
/// exhausted: nodeLimit 도달로 정확한 수를 확인할 수 없음.
///            → exhausted는 유일해로 간주하지 않으며, 생성기는 이를 실패로 처리한다.
nonisolated enum SolutionCount: Sendable, Equatable {
    case zero
    case one
    case multiple
    case exhausted
}

// MARK: - Difficulty

/// 퍼즐 난이도 등급.
/// 기법 경계: Easy=singles only, Normal=pairs·pointing·box-line, Hard=X-Wing·Swordfish.
/// Comparable: easy < normal < hard. 생성기의 목표 초과 판정(> difficulty)에 사용한다.
nonisolated enum Difficulty: Int, Sendable, Equatable, CaseIterable, Comparable, Identifiable {
    case easy = 0
    case normal = 1
    case hard = 2

    nonisolated static func < (lhs: Difficulty, rhs: Difficulty) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var id: Self { self }
}

// MARK: - DifficultyAnalysisOutcome

/// 난이도 분석 과정의 완료 상태.
/// solvedLogically: 8개 기법만으로 완전히 풀림.
/// solvedUsingBacktracking: 8개 기법 후 미완성이지만 backtracking으로 해를 찾음.
/// unsolvable: 논리+backtracking 모두 해 없음.
/// searchExhausted: nodeLimit 도달로 분석 불완전.
///
/// requiresGuessing은 solvedUsingBacktracking일 때만 true.
/// 이는 "이 엔진의 8개 기법으로는 논리적 완성 불가"라는 뜻이지,
/// XY-Wing 등 상위 기법으로도 불가능하다는 증명이 아님을 문서화한다.
nonisolated enum DifficultyAnalysisOutcome: Sendable, Equatable {
    case solvedLogically
    case solvedUsingBacktracking
    case unsolvable
    case searchExhausted

    /// 8개 기법으로 완전 풀이가 불가능해 backtracking이 필요했는지.
    var requiresGuessing: Bool {
        self == .solvedUsingBacktracking
    }
}

// MARK: - DifficultyAnalysis

/// 난이도 분석 결과. 원시 데이터를 보존하여 향후 보정에 활용한다.
/// difficulty: 기법 경계 기준 등급.
/// techniqueCounts: 각 기법 사용 횟수.
/// totalSteps: 총 논리 풀이 단계 수.
/// highestTechnique: 사용된 최고 난이도 기법.
/// outcome: 분석 완료 상태.
nonisolated struct DifficultyAnalysis: Sendable, Equatable {
    let difficulty: Difficulty
    let techniqueCounts: [SolveTechnique: Int]
    let totalSteps: Int
    let highestTechnique: SolveTechnique?
    let outcome: DifficultyAnalysisOutcome
    /// 한 번의 분석에서 실제로 적용된 논리 단계. 후보 제거 누적과 기법 순서를
    /// 외부 구현 상태를 노출하지 않고 검증·설명할 수 있도록 결정적 순서로 보존한다.
    let steps: [SolveStep]

    nonisolated init(
        difficulty: Difficulty,
        techniqueCounts: [SolveTechnique: Int],
        totalSteps: Int,
        highestTechnique: SolveTechnique?,
        outcome: DifficultyAnalysisOutcome,
        steps: [SolveStep] = []
    ) {
        self.difficulty = difficulty
        self.techniqueCounts = techniqueCounts
        self.totalSteps = totalSteps
        self.highestTechnique = highestTechnique
        self.outcome = outcome
        self.steps = steps
    }

    /// requiresGuessing computed property — outcome에서 파생
    var requiresGuessing: Bool { outcome.requiresGuessing }
}

// MARK: - Solver

/// 스도쿠 논리 솔버. nonisolated 동기 API만 제공한다.
/// MainActor 호출자는 반드시 Task.detached { ... } 내에서 호출해야 한다.
nonisolated enum Solver {

    // MARK: - 공개 API

    /// 현재 보드에서 적용 가능한 가장 쉬운 논리 단계 하나를 반환한다.
    /// 5단계 힌트 시스템의 편의 API.
    ///
    /// `extraEliminations`가 비어 있으면 동일 board를 재호출할 때 동일한 step이 반환된다.
    /// 이미 적용한 후보 제거를 넘기면 그 제거를 후보 그리드에 반영한 뒤 다음 기법을 찾는다.
    /// 전체 분석(난이도)에는 이 API를 반복 호출하지 않고 `analyzeDifficulty`를 사용한다.
    /// 충돌(같은 행/열/박스 중복)이 있는 보드는 논리 단계를 산출하지 않고 nil을 반환한다.
    /// solve/countSolutions/analyzeDifficulty와 동일한 사전 유효성 정책을 공유해
    /// "모순 보드를 풀 수 있다"고 오보하지 않는다.
    ///
    /// 취소(6-3a): 진입 즉시 취소를 확인한다(이미 취소된 Task라면 사전 유효성 검사보다 먼저
    /// CancellationError를 던진다). 기법 탐색 경계에도 probe가 있다(SolvingState.findNextStep).
    nonisolated static func nextLogicalStep(
        board: Board,
        extraEliminations: [Set<Int>] = []
    ) throws -> SolveStep? {
        try Task.checkCancellation()
        // 사전 유효성 검사: 이미 배치된 값의 충돌이 있으면 논리 단계 없음
        if !isConsistent(board: board) { return nil }
        var state = SolvingState(board: board, extraEliminations: extraEliminations)
        return try state.findNextStep()
    }

    /// Backtracking으로 해를 찾는다.
    /// nodeLimit 내에서 완료되지 않으면 .searchExhausted를 반환한다.
    ///
    /// 취소(6-3a): 진입 즉시 확인하고, backtracking 재귀 노드 경계에서도 확인한다.
    nonisolated static func solve(board: Board, nodeLimit: Int = 100_000) throws -> (SolveResult, Board?) {
        try Task.checkCancellation()
        // 사전 유효성 검사: 이미 배치된 값의 충돌 탐지
        if !isConsistent(board: board) { return (.unsolvable, nil) }

        var nodeCount = 0
        var solution: Board? = nil
        let result = try backtrack(board: board, nodeCount: &nodeCount, nodeLimit: nodeLimit, solution: &solution)
        switch result {
        case .found:
            return (.solved, solution)
        case .noSolution:
            return (.unsolvable, nil)
        case .exhausted:
            return (.searchExhausted, nil)
        }
    }

    /// 해의 개수를 upTo까지 센다.
    /// exhausted: nodeLimit 도달 시 반환. 유일해로 간주하지 않는다.
    ///
    /// 취소(6-3a): 진입 즉시 확인하고, 카운팅 재귀 노드 경계에서도 확인한다.
    nonisolated static func countSolutions(board: Board, upTo: Int = 2, nodeLimit: Int = 100_000) throws
        -> SolutionCount
    {
        try Task.checkCancellation()
        // 사전 유효성 검사: 이미 배치된 값의 충돌 탐지
        if !isConsistent(board: board) { return .zero }

        var nodeCount = 0
        var solutionCount = 0
        try countBacktrack(
            board: board, upTo: upTo, found: &solutionCount,
            nodeCount: &nodeCount, nodeLimit: nodeLimit)
        if nodeCount >= nodeLimit && solutionCount < upTo {
            return .exhausted
        }
        switch solutionCount {
        case 0: return .zero
        case 1: return .one
        default: return .multiple
        }
    }

    // MARK: - 사전 유효성 검사

    /// 보드에 이미 배치된 값 사이에 충돌(같은 행/열/박스 중복)이 없는지 검사한다.
    private static func isConsistent(board: Board) -> Bool {
        // 행 검사
        for row in 0..<9 {
            var seen: UInt16 = 0
            for col in 0..<9 {
                guard let v = board.cells[row * 9 + col].value else { continue }
                let bit = CandidateGrid.bit(for: v)
                if seen & bit != 0 { return false }
                seen |= bit
            }
        }
        // 열 검사
        for col in 0..<9 {
            var seen: UInt16 = 0
            for row in 0..<9 {
                guard let v = board.cells[row * 9 + col].value else { continue }
                let bit = CandidateGrid.bit(for: v)
                if seen & bit != 0 { return false }
                seen |= bit
            }
        }
        // 박스 검사
        for boxRow in 0..<3 {
            for boxCol in 0..<3 {
                var seen: UInt16 = 0
                for r in 0..<3 {
                    for c in 0..<3 {
                        let idx = (boxRow * 3 + r) * 9 + (boxCol * 3 + c)
                        guard let v = board.cells[idx].value else { continue }
                        let bit = CandidateGrid.bit(for: v)
                        if seen & bit != 0 { return false }
                        seen |= bit
                    }
                }
            }
        }
        return true
    }

    /// 논리 기법을 반복 적용하여 난이도를 분석한다.
    /// 8개 기법으로 완성하지 못하면 backtracking을 시도해 outcome을 결정한다.
    ///
    /// 취소(6-3a): 진입 즉시 확인한다(사전 유효성 검사보다 먼저). while 루프는
    /// findNextStep 호출 **전에** 매 반복 취소를 확인한다.
    nonisolated static func analyzeDifficulty(board: Board, nodeLimit: Int = 100_000) throws -> DifficultyAnalysis {
        try Task.checkCancellation()
        // 사전 유효성 검사
        if !isConsistent(board: board) {
            return DifficultyAnalysis(
                difficulty: .easy,
                techniqueCounts: [:],
                totalSteps: 0,
                highestTechnique: nil,
                outcome: .unsolvable
            )
        }

        var state = SolvingState(board: board)

        // 논리 기법 반복 적용 (SolvingState 내부에서 후보 누적)
        while true {
            try Task.checkCancellation()
            guard let step = try state.findNextStep() else { break }
            // apply가 실패(contradiction)하면 unsolvable로 판단
            if !state.apply(step: step) {
                return DifficultyAnalysis(
                    difficulty: classifyDifficulty(highest: state.highestTechnique),
                    techniqueCounts: state.techniqueCounts,
                    totalSteps: state.steps.count,
                    highestTechnique: state.highestTechnique,
                    outcome: .unsolvable,
                    steps: state.steps
                )
            }
        }

        // 논리 기법으로 완성된 경우
        if state.board.isFilled {
            return DifficultyAnalysis(
                difficulty: classifyDifficulty(highest: state.highestTechnique),
                techniqueCounts: state.techniqueCounts,
                totalSteps: state.steps.count,
                highestTechnique: state.highestTechnique,
                outcome: .solvedLogically,
                steps: state.steps
            )
        }

        // 미완성: backtracking으로 해 존재 여부 확인
        let (solveResult, _) = try solve(board: state.board, nodeLimit: nodeLimit)
        let outcome: DifficultyAnalysisOutcome
        switch solveResult {
        case .solved:
            outcome = .solvedUsingBacktracking
        case .unsolvable:
            outcome = .unsolvable
        case .searchExhausted:
            outcome = .searchExhausted
        }

        return DifficultyAnalysis(
            difficulty: classifyDifficulty(highest: state.highestTechnique),
            techniqueCounts: state.techniqueCounts,
            totalSteps: state.steps.count,
            highestTechnique: state.highestTechnique,
            outcome: outcome,
            steps: state.steps
        )
    }

    // MARK: - 난이도 등급 분류

    /// highestTechnique 기반으로 난이도 등급을 결정한다.
    /// Easy: singles만 사용 (nakedSingle, hiddenSingle)
    /// Normal: pairs/pointing/box-line 사용 (nakedPair~boxLineReduction)
    /// Hard: X-Wing 또는 Swordfish 사용
    private static func classifyDifficulty(highest: SolveTechnique?) -> Difficulty {
        guard let highest = highest else { return .easy }
        switch highest {
        case .nakedSingle, .hiddenSingle:
            return .easy
        case .nakedPair, .hiddenPair, .pointingPair, .boxLineReduction:
            return .normal
        case .xWing, .swordfish:
            return .hard
        }
    }

    // MARK: - Backtracking Core

    /// 내부 backtracking 결과
    private enum BacktrackResult {
        case found
        case noSolution
        case exhausted
    }

    /// 단일 해를 찾는 backtracking.
    /// MRV(Minimum Remaining Values) 휴리스틱으로 빈 셀을 선택한다.
    ///
    /// 취소(6-3a): 재귀 노드 경계마다 확인한다. RNG를 소비하지 않으므로 결정성에 영향이 없다.
    private static func backtrack(
        board: Board,
        nodeCount: inout Int,
        nodeLimit: Int,
        solution: inout Board?
    ) throws -> BacktrackResult {
        try Task.checkCancellation()
        nodeCount += 1
        if nodeCount > nodeLimit { return .exhausted }

        // MRV: 후보가 가장 적은 빈 셀을 선택
        var bestIdx = -1
        var bestCount = 10
        let grid = CandidateGrid(board: board)

        for i in 0..<81 {
            guard board.cells[i].value == nil else { continue }
            let count = CandidateGrid.count(of: grid.masks[i])
            if count == 0 { return .noSolution }  // 후보 없는 빈 셀 = 모순
            if count < bestCount {
                bestCount = count
                bestIdx = i
            }
        }

        // 빈 셀 없음 = 완성
        if bestIdx == -1 {
            solution = board
            return .found
        }

        let (row, col) = Board.position(from: bestIdx)
        let candidates = CandidateGrid.candidates(from: grid.masks[bestIdx])

        for value in candidates {
            var nextBoard = board
            nextBoard[row, col] = Cell(value: value, isGiven: false)
            let result = try backtrack(
                board: nextBoard, nodeCount: &nodeCount,
                nodeLimit: nodeLimit, solution: &solution)
            switch result {
            case .found: return .found
            case .exhausted: return .exhausted
            case .noSolution: continue
            }
        }
        return .noSolution
    }

    /// 해 개수를 세는 backtracking. upTo에 도달하면 조기 종료.
    ///
    /// 취소(6-3a): 재귀 노드 경계마다 확인한다.
    private static func countBacktrack(
        board: Board,
        upTo: Int,
        found: inout Int,
        nodeCount: inout Int,
        nodeLimit: Int
    ) throws {
        try Task.checkCancellation()
        nodeCount += 1
        if nodeCount > nodeLimit { return }
        if found >= upTo { return }

        let grid = CandidateGrid(board: board)

        // MRV
        var bestIdx = -1
        var bestCount = 10

        for i in 0..<81 {
            guard board.cells[i].value == nil else { continue }
            let count = CandidateGrid.count(of: grid.masks[i])
            if count == 0 { return }  // 모순
            if count < bestCount {
                bestCount = count
                bestIdx = i
            }
        }

        if bestIdx == -1 {
            // 완성 보드 발견
            found += 1
            return
        }

        let (row, col) = Board.position(from: bestIdx)
        let candidates = CandidateGrid.candidates(from: grid.masks[bestIdx])

        for value in candidates {
            if found >= upTo { return }
            if nodeCount > nodeLimit { return }
            var nextBoard = board
            nextBoard[row, col] = Cell(value: value, isGiven: false)
            try countBacktrack(
                board: nextBoard, upTo: upTo, found: &found,
                nodeCount: &nodeCount, nodeLimit: nodeLimit)
        }
    }
}

// MARK: - Private SolvingState

/// Solver 내부에서 한 번의 분석/풀이 동안 Board + CandidateGrid 상태를 유지하는 구조체.
/// 기법 탐지 함수는 읽기 전용 snapshot으로 step만 생성하고,
/// apply(step:)이 유일한 변경 통로로서 원자적으로 적용한다.
/// placement 적용 시 해당 값의 peer 후보 비트를 자동 제거(기계적 전파)한다.
/// 제거 후 단일 후보가 생겨도 자동 배치하지 않으며, 다음 findNextStep이 Naked Single로 기록한다.
///
/// 이 타입은 Solver의 구현 세부사항이다. 분석 결과의 `steps`가 필요한 상태 전이 기록을
/// 제공하므로 테스트를 위해 접근 수준을 넓히지 않고 private로 유지한다.
private nonisolated struct SolvingState {
    var board: Board
    var candidates: CandidateGrid
    var steps: [SolveStep] = []
    var techniqueCounts: [SolveTechnique: Int] = [:]
    var highestTechnique: SolveTechnique? = nil

    init(board: Board, extraEliminations: [Set<Int>] = []) {
        self.board = board
        var grid = CandidateGrid(board: board)
        grid.applyExtraEliminations(extraEliminations)
        self.candidates = grid
    }

    // MARK: - Step 적용

    /// step을 원자적으로 적용한다.
    /// copy-on-write: 먼저 복사본에 적용, 검증 후 commit.
    /// 실패(빈 셀 mask=0 또는 충돌) 시 변경을 롤백하고 false를 반환한다.
    /// 성공 시 steps 배열과 techniqueCounts에 기록한다.
    mutating func apply(step: SolveStep) -> Bool {
        // 복사본에서 먼저 적용 시도
        var newBoard = board
        var newCandidates = candidates

        // 1) Placements 적용
        for placement in step.placements {
            let row = placement.position.row
            let col = placement.position.column
            let idx = placement.position.index
            let value = placement.value

            // 검증: 빈 셀이어야 하고 해당 후보가 존재해야 함
            guard newBoard[row, col].value == nil else { return false }
            guard newCandidates[idx] & CandidateGrid.bit(for: value) != 0 else { return false }

            // 보드에 값 배치
            newBoard[row, col] = Cell(value: value, isGiven: false)
            // 해당 셀 mask = 0
            newCandidates[idx] = 0
            // Peer에서 해당 비트 제거 (기계적 전파)
            let bit = CandidateGrid.bit(for: value)
            for peerIdx in Board.peers(row: row, column: col) {
                newCandidates[peerIdx] &= ~bit
            }
        }

        // 2) Eliminations 적용
        for elimination in step.eliminations {
            let idx = elimination.position.index
            for value in elimination.values {
                newCandidates[idx] &= ~CandidateGrid.bit(for: value)
            }
        }

        // 3) 무결성 검증: 빈 셀의 mask가 0이면 모순 → 롤백
        for i in 0..<81 {
            if newBoard.cells[i].value == nil && newCandidates[i] == 0 {
                return false  // contradiction — 전체 롤백
            }
        }

        // Commit
        board = newBoard
        candidates = newCandidates
        steps.append(step)
        techniqueCounts[step.technique, default: 0] += 1
        if let current = highestTechnique {
            if step.technique > current {
                highestTechnique = step.technique
            }
        } else {
            highestTechnique = step.technique
        }
        return true
    }

    // MARK: - 기법 탐색

    /// 우선순위 순서대로 8개 기법을 시도하여 첫 번째 유효한 step을 반환한다.
    ///
    /// 취소(6-3a): 각 기법 탐색 전에 확인한다. 8개 기법 모두 board.cells를 순회하는
    /// bounded 루프이므로, 이 경계면 하나로 findNextStep 1회 호출의 취소 응답성이 충분하다.
    mutating func findNextStep() throws -> SolveStep? {
        // 기법 우선순위: 가장 쉬운 것부터
        try Task.checkCancellation()
        if let step = findNakedSingle() { return step }
        try Task.checkCancellation()
        if let step = findHiddenSingle() { return step }
        try Task.checkCancellation()
        if let step = findNakedPair() { return step }
        try Task.checkCancellation()
        if let step = findHiddenPair() { return step }
        try Task.checkCancellation()
        if let step = findPointingPair() { return step }
        try Task.checkCancellation()
        if let step = findBoxLineReduction() { return step }
        try Task.checkCancellation()
        if let step = findXWing() { return step }
        try Task.checkCancellation()
        if let step = findSwordfish() { return step }
        return nil
    }

    // MARK: - 1. Naked Single (벌거벗은 단일 후보)

    /// 후보가 정확히 1개인 빈 셀을 찾는다.
    /// 해당 셀에 그 숫자를 배치하는 step을 반환한다.
    private func findNakedSingle() -> SolveStep? {
        for i in 0..<81 {
            guard board.cells[i].value == nil else { continue }
            let mask = candidates[i]
            // 후보가 정확히 1개: mask가 2의 거듭제곱
            guard mask != 0 && (mask & (mask - 1)) == 0 else { continue }
            let value = mask.trailingZeroBitCount
            let pos = CellPosition(row: i / 9, column: i % 9)
            // patternCells는 비어 있다. naked single에는 패턴이 없고, 대상 칸은 근거가 아니다.
            // "무엇이 나머지 8개 후보를 지웠는가"는 HintEngine이 peer에서 재구성한다.
            // constrainingHouses도 비어 있다 — 제약이 peer 집합 전체이고 특정 unit이 아니므로,
            // 문안은 house를 부르지 않고 지운 칸을 열거한다.
            return SolveStep(
                technique: .nakedSingle,
                patternCells: [],
                focusValues: [value],
                placements: [ValuePlacement(position: pos, value: value)],
                eliminations: []
            )
        }
        return nil
    }

    // MARK: - 2. Hidden Single (숨은 단일 후보)

    /// 특정 행/열/박스에서 어떤 숫자가 한 셀에만 후보로 남아있는 경우.
    /// 해당 셀에 그 숫자를 배치한다.
    /// 탐색 순서는 행 → 열 → 박스이고, **먼저 걸린 house가 채택된다.**
    /// 같은 hidden single이 여러 house에서 동시에 성립할 수 있으므로 이 순서가 결과의 일부다.
    /// 그래서 house를 step에 실어 보낸다 — 밖에서 이 순서를 복제하지 않게 하려는 것이다.
    private func findHiddenSingle() -> SolveStep? {
        for house in SolveHouse.ordered {
            if let step = findHiddenSingleInHouse(house) {
                return step
            }
        }
        return nil
    }

    /// house(행/열/박스) 내에서 hidden single을 찾는 헬퍼.
    private func findHiddenSingleInHouse(_ house: SolveHouse) -> SolveStep? {
        let indices = house.indices
        for value in 1...9 {
            let bit = CandidateGrid.bit(for: value)
            var positions: [Int] = []
            for idx in indices {
                guard board.cells[idx].value == nil else { continue }
                if candidates[idx] & bit != 0 {
                    positions.append(idx)
                }
            }
            // 정확히 1개의 셀에만 이 값이 후보로 존재
            if positions.count == 1 {
                let idx = positions[0]
                // 이미 naked single이면 건너뜀 (naked single 기법이 우선)
                let mask = candidates[idx]
                if mask != 0 && (mask & (mask - 1)) == 0 { continue }
                let pos = CellPosition(row: idx / 9, column: idx % 9)
                // patternCells는 비어 있다(대상 칸은 근거가 아니다). 근거는 두 조각으로 나뉘고
                // 둘 다 여기서 실을 수 없다: 성립 house는 실을 수 있지만(아래), "house의 다른
                // 빈 칸에서 무엇이 이 값을 막았는가"는 보드에서 재구성되므로 HintEngine 몫이다.
                return SolveStep(
                    technique: .hiddenSingle,
                    patternCells: [],
                    constrainingHouses: [house],
                    focusValues: [value],
                    placements: [ValuePlacement(position: pos, value: value)],
                    eliminations: []
                )
            }
        }
        return nil
    }

    // MARK: - 3. Naked Pair (벌거벗은 쌍)

    /// house 내에서 정확히 같은 2개 후보만 가진 2개 셀을 찾는다.
    /// 해당 house의 다른 셀에서 그 2개 숫자를 제거한다.
    private func findNakedPair() -> SolveStep? {
        for house in SolveHouse.ordered {
            if let step = findNakedPairInHouse(house) {
                return step
            }
        }
        return nil
    }

    private func findNakedPairInHouse(_ house: SolveHouse) -> SolveStep? {
        let indices = house.indices
        // 후보가 정확히 2개인 셀 수집
        var pairCells: [(index: Int, mask: UInt16)] = []
        for idx in indices {
            guard board.cells[idx].value == nil else { continue }
            let mask = candidates[idx]
            if CandidateGrid.count(of: mask) == 2 {
                pairCells.append((idx, mask))
            }
        }

        // 같은 mask를 가진 2개 셀 쌍 탐색
        for i in 0..<pairCells.count {
            for j in (i + 1)..<pairCells.count {
                guard pairCells[i].mask == pairCells[j].mask else { continue }
                let pairMask = pairCells[i].mask
                let pairValues = CandidateGrid.candidates(from: pairMask)

                // house의 다른 빈 셀에서 이 값들을 제거할 수 있는지
                var eliminations: [CandidateElimination] = []
                for idx in indices {
                    if idx == pairCells[i].index || idx == pairCells[j].index { continue }
                    guard board.cells[idx].value == nil else { continue }
                    let cellMask = candidates[idx]
                    let overlap = cellMask & pairMask
                    if overlap != 0 {
                        let removedValues = CandidateGrid.candidates(from: overlap)
                        let pos = CellPosition(row: idx / 9, column: idx % 9)
                        eliminations.append(CandidateElimination(position: pos, values: removedValues))
                    }
                }

                if !eliminations.isEmpty {
                    let pos1 = CellPosition(
                        row: pairCells[i].index / 9,
                        column: pairCells[i].index % 9)
                    let pos2 = CellPosition(
                        row: pairCells[j].index / 9,
                        column: pairCells[j].index % 9)
                    // eliminations 내부 position row-major 정렬
                    let sortedEliminations = eliminations.sorted { $0.position < $1.position }
                    // 제거는 같은 house의 다른 칸에서 일어난다. 두 값이 같아도 비우지 않는다
                    // (빈 배열 = "해당 없음"이라는 의미를 하나로 유지).
                    return SolveStep(
                        technique: .nakedPair,
                        patternCells: [pos1, pos2],
                        constrainingHouses: [house],
                        eliminatingHouses: [house],
                        focusValues: pairValues,
                        placements: [],
                        eliminations: sortedEliminations
                    )
                }
            }
        }
        return nil
    }

    // MARK: - 4. Hidden Pair (숨은 쌍)

    /// house 내에서 2개 숫자가 정확히 같은 2개 셀에만 후보로 존재하는 경우.
    /// 해당 2개 셀에서 그 2개 숫자 외의 모든 후보를 제거한다.
    private func findHiddenPair() -> SolveStep? {
        for house in SolveHouse.ordered {
            if let step = findHiddenPairInHouse(house) {
                return step
            }
        }
        return nil
    }

    private func findHiddenPairInHouse(_ house: SolveHouse) -> SolveStep? {
        let indices = house.indices
        // 각 숫자가 존재하는 셀 위치 수집
        var valueCells: [Int: [Int]] = [:]  // value → [cell indices in this house]
        for idx in indices {
            guard board.cells[idx].value == nil else { continue }
            let mask = candidates[idx]
            for v in 1...9 {
                if mask & CandidateGrid.bit(for: v) != 0 {
                    valueCells[v, default: []].append(idx)
                }
            }
        }

        // 정확히 2개 셀에만 존재하는 숫자들 수집
        let twoPlaceValues = valueCells.filter { $0.value.count == 2 }
            .map { (value: $0.key, cells: $0.value) }

        // 2개 숫자 조합 탐색
        for i in 0..<twoPlaceValues.count {
            for j in (i + 1)..<twoPlaceValues.count {
                let v1 = twoPlaceValues[i]
                let v2 = twoPlaceValues[j]
                // 같은 2개 셀에 존재해야 함
                guard v1.cells == v2.cells else { continue }

                let cellIndices = v1.cells
                let pairMask = CandidateGrid.bit(for: v1.value) | CandidateGrid.bit(for: v2.value)

                // 해당 2개 셀에서 pair 외 후보를 제거할 수 있는지 확인
                var eliminations: [CandidateElimination] = []
                for idx in cellIndices {
                    let mask = candidates[idx]
                    let extraBits = mask & ~pairMask & CandidateGrid.fullMask
                    if extraBits != 0 {
                        let removedValues = CandidateGrid.candidates(from: extraBits)
                        let pos = CellPosition(row: idx / 9, column: idx % 9)
                        eliminations.append(CandidateElimination(position: pos, values: removedValues))
                    }
                }

                if !eliminations.isEmpty {
                    let pos1 = CellPosition(row: cellIndices[0] / 9, column: cellIndices[0] % 9)
                    let pos2 = CellPosition(row: cellIndices[1] / 9, column: cellIndices[1] % 9)
                    let sortedEliminations = eliminations.sorted { $0.position < $1.position }
                    // 제거 대상이 **패턴 칸 자신**이다(위 루프가 `for idx in cellIndices`).
                    // 8기법 중 근거 집합과 대상 집합이 완전히 겹치는 유일한 경우이며,
                    // 그래서 `HintResolution.hasEvidence`를 렌더 집합에서 파생하면 안 된다
                    // (근거에서 대상을 빼면 이 기법만 근거 페이지를 잃는다).
                    return SolveStep(
                        technique: .hiddenPair,
                        patternCells: [pos1, pos2],
                        constrainingHouses: [house],
                        eliminatingHouses: [house],
                        focusValues: [v1.value, v2.value].sorted(),
                        placements: [],
                        eliminations: sortedEliminations
                    )
                }
            }
        }
        return nil
    }

    // MARK: - 5. Pointing Pair (가리키는 쌍)

    /// 박스 내에서 어떤 숫자가 한 행(또는 열)에만 존재할 때,
    /// 그 행(또는 열)의 박스 바깥 셀에서 해당 숫자를 제거한다.
    private func findPointingPair() -> SolveStep? {
        for boxRow in 0..<3 {
            for boxCol in 0..<3 {
                for value in 1...9 {
                    let bit = CandidateGrid.bit(for: value)
                    var rowSet: Set<Int> = []
                    var colSet: Set<Int> = []
                    var cellsWithValue: [Int] = []

                    for r in 0..<3 {
                        for c in 0..<3 {
                            let row = boxRow * 3 + r
                            let col = boxCol * 3 + c
                            let idx = row * 9 + col
                            guard board.cells[idx].value == nil else { continue }
                            if candidates[idx] & bit != 0 {
                                rowSet.insert(row)
                                colSet.insert(col)
                                cellsWithValue.append(idx)
                            }
                        }
                    }

                    guard cellsWithValue.count >= 2 else { continue }

                    // 모든 후보가 같은 행에 있으면 → 행의 박스 외 셀에서 제거
                    if rowSet.count == 1 {
                        let row = rowSet.first!
                        var eliminations: [CandidateElimination] = []
                        for col in 0..<9 {
                            let idx = row * 9 + col
                            // 박스 외부의 셀만
                            if col / 3 == boxCol { continue }
                            guard board.cells[idx].value == nil else { continue }
                            if candidates[idx] & bit != 0 {
                                let pos = CellPosition(row: row, column: col)
                                eliminations.append(CandidateElimination(position: pos, values: [value]))
                            }
                        }
                        if !eliminations.isEmpty {
                            let evidence = cellsWithValue.map {
                                CellPosition(row: $0 / 9, column: $0 % 9)
                            }
                            let sortedEliminations = eliminations.sorted { $0.position < $1.position }
                            // 박스가 제약하고 행에서 제거된다 — 두 house가 서로 다른 기법이다.
                            // 제거 칸이 1개일 수 있어(위 가드는 패턴 쪽에만 하한이 있다)
                            // 제거 집합 기하만으로는 방향을 판별할 수 없다. 그래서 둘 다 싣는다.
                            return SolveStep(
                                technique: .pointingPair,
                                patternCells: evidence,
                                constrainingHouses: [.box(boxRow * 3 + boxCol)],
                                eliminatingHouses: [.row(row)],
                                focusValues: [value],
                                placements: [],
                                eliminations: sortedEliminations
                            )
                        }
                    }

                    // 모든 후보가 같은 열에 있으면 → 열의 박스 외 셀에서 제거
                    if colSet.count == 1 {
                        let col = colSet.first!
                        var eliminations: [CandidateElimination] = []
                        for row in 0..<9 {
                            let idx = row * 9 + col
                            // 박스 외부의 셀만
                            if row / 3 == boxRow { continue }
                            guard board.cells[idx].value == nil else { continue }
                            if candidates[idx] & bit != 0 {
                                let pos = CellPosition(row: row, column: col)
                                eliminations.append(CandidateElimination(position: pos, values: [value]))
                            }
                        }
                        if !eliminations.isEmpty {
                            let evidence = cellsWithValue.map {
                                CellPosition(row: $0 / 9, column: $0 % 9)
                            }
                            let sortedEliminations = eliminations.sorted { $0.position < $1.position }
                            return SolveStep(
                                technique: .pointingPair,
                                patternCells: evidence,
                                constrainingHouses: [.box(boxRow * 3 + boxCol)],
                                eliminatingHouses: [.column(col)],
                                focusValues: [value],
                                placements: [],
                                eliminations: sortedEliminations
                            )
                        }
                    }
                }
            }
        }
        return nil
    }

    // MARK: - 6. Box-Line Reduction (박스-라인 축소)

    /// 행(또는 열)에서 어떤 숫자가 한 박스에만 존재할 때,
    /// 그 박스의 해당 행/열 이외 셀에서 해당 숫자를 제거한다.
    /// Pointing Pair의 역방향.
    private func findBoxLineReduction() -> SolveStep? {
        // 행 기반 탐색
        for row in 0..<9 {
            for value in 1...9 {
                let bit = CandidateGrid.bit(for: value)
                var boxCols: Set<Int> = []  // 이 값이 존재하는 박스 열 인덱스
                var cellsWithValue: [Int] = []

                for col in 0..<9 {
                    let idx = row * 9 + col
                    guard board.cells[idx].value == nil else { continue }
                    if candidates[idx] & bit != 0 {
                        boxCols.insert(col / 3)
                        cellsWithValue.append(idx)
                    }
                }

                guard cellsWithValue.count >= 2, boxCols.count == 1 else { continue }
                let boxCol = boxCols.first!
                let boxRow = row / 3

                // 박스 내 해당 행 외의 셀에서 값 제거
                var eliminations: [CandidateElimination] = []
                for r in 0..<3 {
                    let actualRow = boxRow * 3 + r
                    if actualRow == row { continue }
                    for c in 0..<3 {
                        let actualCol = boxCol * 3 + c
                        let idx = actualRow * 9 + actualCol
                        guard board.cells[idx].value == nil else { continue }
                        if candidates[idx] & bit != 0 {
                            let pos = CellPosition(row: actualRow, column: actualCol)
                            eliminations.append(CandidateElimination(position: pos, values: [value]))
                        }
                    }
                }

                if !eliminations.isEmpty {
                    let evidence = cellsWithValue.map {
                        CellPosition(row: $0 / 9, column: $0 % 9)
                    }
                    let sortedEliminations = eliminations.sorted { $0.position < $1.position }
                    // pointing pair와 방향이 반대다: 줄이 제약하고 박스에서 제거된다.
                    return SolveStep(
                        technique: .boxLineReduction,
                        patternCells: evidence,
                        constrainingHouses: [.row(row)],
                        eliminatingHouses: [.box(boxRow * 3 + boxCol)],
                        focusValues: [value],
                        placements: [],
                        eliminations: sortedEliminations
                    )
                }
            }
        }

        // 열 기반 탐색
        for col in 0..<9 {
            for value in 1...9 {
                let bit = CandidateGrid.bit(for: value)
                var boxRows: Set<Int> = []
                var cellsWithValue: [Int] = []

                for row in 0..<9 {
                    let idx = row * 9 + col
                    guard board.cells[idx].value == nil else { continue }
                    if candidates[idx] & bit != 0 {
                        boxRows.insert(row / 3)
                        cellsWithValue.append(idx)
                    }
                }

                guard cellsWithValue.count >= 2, boxRows.count == 1 else { continue }
                let boxRow = boxRows.first!
                let boxCol = col / 3

                // 박스 내 해당 열 외의 셀에서 값 제거
                var eliminations: [CandidateElimination] = []
                for r in 0..<3 {
                    let actualRow = boxRow * 3 + r
                    for c in 0..<3 {
                        let actualCol = boxCol * 3 + c
                        if actualCol == col { continue }
                        let idx = actualRow * 9 + actualCol
                        guard board.cells[idx].value == nil else { continue }
                        if candidates[idx] & bit != 0 {
                            let pos = CellPosition(row: actualRow, column: actualCol)
                            eliminations.append(CandidateElimination(position: pos, values: [value]))
                        }
                    }
                }

                if !eliminations.isEmpty {
                    let evidence = cellsWithValue.map {
                        CellPosition(row: $0 / 9, column: $0 % 9)
                    }
                    let sortedEliminations = eliminations.sorted { $0.position < $1.position }
                    return SolveStep(
                        technique: .boxLineReduction,
                        patternCells: evidence,
                        constrainingHouses: [.column(col)],
                        eliminatingHouses: [.box(boxRow * 3 + boxCol)],
                        focusValues: [value],
                        placements: [],
                        eliminations: sortedEliminations
                    )
                }
            }
        }
        return nil
    }

    // MARK: - 7. X-Wing

    /// 어떤 숫자가 2개 행(또는 열)에서 각각 정확히 2개 열(또는 행)에만 존재하고,
    /// 그 열(또는 행) 위치가 동일할 때, 해당 열(또는 행)의 다른 셀에서 그 숫자를 제거한다.
    /// 4개의 근거 셀, 대상 숫자, 모든 제거 위치를 step에 기록한다.
    private func findXWing() -> SolveStep? {
        // 행 기반 X-Wing: 2개 행에서 같은 2개 열에만 숫자가 후보인 경우
        for value in 1...9 {
            let bit = CandidateGrid.bit(for: value)

            // 각 행에서 이 값의 후보 위치(열) 수집
            var rowPositions: [Int: [Int]] = [:]  // row → [columns]
            for row in 0..<9 {
                var cols: [Int] = []
                for col in 0..<9 {
                    let idx = row * 9 + col
                    guard board.cells[idx].value == nil else { continue }
                    if candidates[idx] & bit != 0 {
                        cols.append(col)
                    }
                }
                if cols.count == 2 {
                    rowPositions[row] = cols
                }
            }

            // 같은 열 쌍을 가진 2개 행 찾기
            let rows = rowPositions.keys.sorted()
            for i in 0..<rows.count {
                for j in (i + 1)..<rows.count {
                    let r1 = rows[i]
                    let r2 = rows[j]
                    let cols1 = rowPositions[r1]!
                    let cols2 = rowPositions[r2]!
                    guard cols1 == cols2 else { continue }

                    let c1 = cols1[0]
                    let c2 = cols1[1]

                    // 해당 2개 열에서 r1, r2 이외의 셀에서 값 제거
                    var eliminations: [CandidateElimination] = []
                    for col in [c1, c2] {
                        for row in 0..<9 {
                            if row == r1 || row == r2 { continue }
                            let idx = row * 9 + col
                            guard board.cells[idx].value == nil else { continue }
                            if candidates[idx] & bit != 0 {
                                let pos = CellPosition(row: row, column: col)
                                eliminations.append(CandidateElimination(position: pos, values: [value]))
                            }
                        }
                    }

                    if !eliminations.isEmpty {
                        let evidence = [
                            CellPosition(row: r1, column: c1),
                            CellPosition(row: r1, column: c2),
                            CellPosition(row: r2, column: c1),
                            CellPosition(row: r2, column: c2),
                        ]
                        let sortedEliminations = eliminations.sorted { $0.position < $1.position }
                        // base 2줄(행)이 제약하고 cross 2줄(열)에서 제거된다.
                        // 단일 옵셔널 house로는 base 2개를 담을 수 없어 배열로 둔 이유가 여기다.
                        return SolveStep(
                            technique: .xWing,
                            patternCells: evidence,
                            constrainingHouses: [.row(r1), .row(r2)],
                            eliminatingHouses: [.column(c1), .column(c2)],
                            focusValues: [value],
                            placements: [],
                            eliminations: sortedEliminations
                        )
                    }
                }
            }

            // 열 기반 X-Wing: 2개 열에서 같은 2개 행에만 숫자가 후보인 경우
            var colPositions: [Int: [Int]] = [:]  // col → [rows]
            for col in 0..<9 {
                var rows: [Int] = []
                for row in 0..<9 {
                    let idx = row * 9 + col
                    guard board.cells[idx].value == nil else { continue }
                    if candidates[idx] & bit != 0 {
                        rows.append(row)
                    }
                }
                if rows.count == 2 {
                    colPositions[col] = rows
                }
            }

            let cols = colPositions.keys.sorted()
            for i in 0..<cols.count {
                for j in (i + 1)..<cols.count {
                    let c1 = cols[i]
                    let c2 = cols[j]
                    let rows1 = colPositions[c1]!
                    let rows2 = colPositions[c2]!
                    guard rows1 == rows2 else { continue }

                    let r1 = rows1[0]
                    let r2 = rows1[1]

                    // 해당 2개 행에서 c1, c2 이외의 셀에서 값 제거
                    var eliminations: [CandidateElimination] = []
                    for row in [r1, r2] {
                        for col in 0..<9 {
                            if col == c1 || col == c2 { continue }
                            let idx = row * 9 + col
                            guard board.cells[idx].value == nil else { continue }
                            if candidates[idx] & bit != 0 {
                                let pos = CellPosition(row: row, column: col)
                                eliminations.append(CandidateElimination(position: pos, values: [value]))
                            }
                        }
                    }

                    if !eliminations.isEmpty {
                        let evidence = [
                            CellPosition(row: r1, column: c1),
                            CellPosition(row: r1, column: c2),
                            CellPosition(row: r2, column: c1),
                            CellPosition(row: r2, column: c2),
                        ]
                        let sortedEliminations = eliminations.sorted { $0.position < $1.position }
                        // 열 기반: base 2줄(열)이 제약하고 cross 2줄(행)에서 제거된다.
                        return SolveStep(
                            technique: .xWing,
                            patternCells: evidence,
                            constrainingHouses: [.column(c1), .column(c2)],
                            eliminatingHouses: [.row(r1), .row(r2)],
                            focusValues: [value],
                            placements: [],
                            eliminations: sortedEliminations
                        )
                    }
                }
            }
        }
        return nil
    }

    // MARK: - 8. Swordfish

    /// X-Wing의 3행/3열 일반화.
    /// 어떤 숫자가 3개 행에서 각각 2~3개 열에만 후보로 존재하고,
    /// 그 열들의 합집합이 정확히 3개일 때, 해당 3개 열의 다른 행 셀에서 그 숫자를 제거한다.
    /// 열 기반은 대칭(3열에서 2~3개 행, 합집합 행이 3개).
    ///
    /// 후보 행/열을 2~3개 후보만 갖도록 먼저 좁혀 3중 조합 폭발을 억제한다.
    /// X-Wing(정확히 2행/2열)과 겹치지 않도록 합집합 열/행이 정확히 3개인 경우만 채택한다.
    private func findSwordfish() -> SolveStep? {
        for value in 1...9 {
            let bit = CandidateGrid.bit(for: value)

            // 행 기반 Swordfish: 후보가 2~3개 열에만 있는 행 수집
            var rowPositions: [(row: Int, cols: [Int])] = []
            for row in 0..<9 {
                var cols: [Int] = []
                for col in 0..<9 {
                    let idx = row * 9 + col
                    guard board.cells[idx].value == nil else { continue }
                    if candidates[idx] & bit != 0 {
                        cols.append(col)
                    }
                }
                if cols.count == 2 || cols.count == 3 {
                    rowPositions.append((row, cols))
                }
            }

            if let step = swordfishStep(
                value: value, bit: bit, lines: rowPositions, isRowBased: true
            ) {
                return step
            }

            // 열 기반 Swordfish: 후보가 2~3개 행에만 있는 열 수집
            var colPositions: [(col: Int, rows: [Int])] = []
            for col in 0..<9 {
                var rows: [Int] = []
                for row in 0..<9 {
                    let idx = row * 9 + col
                    guard board.cells[idx].value == nil else { continue }
                    if candidates[idx] & bit != 0 {
                        rows.append(row)
                    }
                }
                if rows.count == 2 || rows.count == 3 {
                    colPositions.append((col, rows))
                }
            }

            if let step = swordfishStep(
                value: value, bit: bit, lines: colPositions, isRowBased: false
            ) {
                return step
            }
        }
        return nil
    }

    /// Swordfish 3-line 조합을 탐색해 step을 만드는 헬퍼.
    /// isRowBased=true면 lines는 (base=row, cross=cols), cross(열)에서 제거.
    /// isRowBased=false면 lines는 (base=col, cross=rows), cross(행)에서 제거.
    private func swordfishStep(
        value: Int,
        bit: UInt16,
        lines: [(Int, [Int])],
        isRowBased: Bool
    ) -> SolveStep? {
        guard lines.count >= 3 else { return nil }

        for i in 0..<lines.count {
            for j in (i + 1)..<lines.count {
                for k in (j + 1)..<lines.count {
                    let base1 = lines[i].0
                    let base2 = lines[j].0
                    let base3 = lines[k].0
                    // 세 라인의 cross 인덱스 합집합이 정확히 3개여야 한다.
                    var crossSet: Set<Int> = []
                    crossSet.formUnion(lines[i].1)
                    crossSet.formUnion(lines[j].1)
                    crossSet.formUnion(lines[k].1)
                    guard crossSet.count == 3 else { continue }

                    let crosses = crossSet.sorted()
                    let bases = [base1, base2, base3]

                    // cross 라인의 base 이외 셀에서 값 제거
                    var eliminations: [CandidateElimination] = []
                    for cross in crosses {
                        for other in 0..<9 {
                            if bases.contains(other) { continue }
                            let idx: Int =
                                isRowBased
                                ? other * 9 + cross  // cross=col, other=row
                                : cross * 9 + other  // cross=row, other=col
                            guard board.cells[idx].value == nil else { continue }
                            if candidates[idx] & bit != 0 {
                                let pos = CellPosition(row: idx / 9, column: idx % 9)
                                eliminations.append(
                                    CandidateElimination(position: pos, values: [value])
                                )
                            }
                        }
                    }

                    if !eliminations.isEmpty {
                        // 근거 셀: 세 base 라인에서 값이 후보인 모든 cross 셀
                        var evidence: [CellPosition] = []
                        for (base, crossList) in lines where bases.contains(base) {
                            for cross in crossList {
                                let (r, c) =
                                    isRowBased
                                    ? (base, cross)
                                    : (cross, base)
                                evidence.append(CellPosition(row: r, column: c))
                            }
                        }
                        let sortedEliminations = eliminations.sorted { $0.position < $1.position }
                        // base 3줄이 제약하고 cross 3줄에서 제거된다. isRowBased가 어느 축인지
                        // 결정하므로 방향을 배열의 case 종류로 그대로 표현한다.
                        let constraining = bases.map { isRowBased ? SolveHouse.row($0) : .column($0) }
                        let eliminating = crosses.map { isRowBased ? SolveHouse.column($0) : .row($0) }
                        return SolveStep(
                            technique: .swordfish,
                            patternCells: evidence,
                            constrainingHouses: constraining,
                            eliminatingHouses: eliminating,
                            focusValues: [value],
                            placements: [],
                            eliminations: sortedEliminations
                        )
                    }
                }
            }
        }
        return nil
    }

}
