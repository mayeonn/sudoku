// PuzzleGenerator.swift
// sudoku
//
// 스도쿠 퍼즐 생성기.
// 완성 보드 생성 → 6종 변환 → clue 제거(유일해 검증) → 난이도 분석 → 목표 등급 확인.
// 모든 API는 nonisolated 동기 함수이며 MainActor 호출자는 Task.detached로 감싸야 한다.
//
// RNG: generate/transform/shuffle에 <G: RandomNumberGenerator>(rng: inout G) generic 주입.
// 프로덕션 편의 overload는 SystemRandomNumberGenerator를 사용한다.
// RNG는 전역/싱글톤이 아닌 호출 지역값으로만 존재한다.
//
// Bounded 정책:
// - 단일 solve/countSolutions: nodeLimit = 100,000
// - 목표 난이도 생성 루프: maxAttempts = 30
//
// 생성 순서:
// 1. 완성 보드 (backtracking + shuffle)
// 2. SudokuTransformation.legacy 계획 적용(6종 변환, 기존 RNG 소비 순서 보존)
// 3. Clue 제거 (매번 countSolutions upTo:2, one만 유지, zero/multiple/exhausted rollback)
// 4. 최종 난이도 분석
// 5. outcome==.solvedLogically + 목표 등급이면 즉시 반환. 논리 완결 목표 후보가 없으면
//    제거 과정에서 확보한 "추측 필요 목표 등급" 후보를 fallback으로 반환한다(추측을 막지 않되 우선순위 최하).
//
// 취소(6-3a): attempt 루프 · 완성 보드 재귀 · clue 제거 루프 · repairToLogical 반복
// 경계에 RNG를 소비하지 않는 throwing cancellation probe가 있다. CancellationError는
// exhaustedAttempts나 다른 실패로 변환하지 않고 그대로 전파한다.

import os

// MARK: - GeneratedPuzzle

/// 생성된 퍼즐의 완전한 결과.
/// puzzle: 빈 칸이 있는 퍼즐 보드.
/// solution: 유일한 정답 보드.
/// difficulty: 실제 난이도 등급.
/// analysis: 상세 난이도 분석 결과.
/// skeletonID: 생성 결과가 뱅크에 입고될 때 사용할 canonical 골격 id. 생성기 자체는 뱅크를
///   모르므로 이 필드를 채우지 않는다(nil). 실제 게임 공급은 좁은 `PlayablePuzzle`을 사용한다.
nonisolated struct GeneratedPuzzle: Sendable, Equatable {
    let puzzle: Board
    let solution: Board
    let difficulty: Difficulty
    let analysis: DifficultyAnalysis
    var skeletonID: String? = nil
}

/// 검증을 마친 원본을 실제 게임에 전달하는 좁은 표면. 생성 과정의 상세 분석을 가장하지 않고,
/// 런타임 소비자가 필요한 논리 완결 여부만 전달한다.
nonisolated struct PlayablePuzzle: Sendable, Equatable {
    let puzzle: Board
    let solution: Board
    let difficulty: Difficulty
    let requiresGuessing: Bool
    var skeletonID: String? = nil
}

// MARK: - PuzzleGenerationError

/// 퍼즐 생성 실패 에러.
/// exhaustedAttempts: maxAttempts 내에서 목표 난이도 퍼즐을 생성하지 못함.
/// requested: 요청된 난이도, lastProduced: 마지막으로 생성된 퍼즐의 난이도 (nil이면 유효한 퍼즐이 하나도 생성되지 않음).
nonisolated enum PuzzleGenerationError: Error, Sendable, Equatable {
    case exhaustedAttempts(requested: Difficulty, lastProduced: Difficulty?)
}

// MARK: - PuzzleGenerator

/// 스도쿠 퍼즐 생성기. nonisolated 동기 API.
nonisolated enum PuzzleGenerator {

    // MARK: - 상수

    /// 목표 난이도 생성 최대 시도 횟수
    static let maxAttempts = 30

    /// 솔버/유일해 탐색 노드 제한
    static let nodeLimit = 100_000

    // MARK: - 공개 API (Generic RNG)

    /// removeClues의 산출물. 목표 지향 제거가 멈춘 지점의 보드와,
    /// 그 지점에서 관측된 "추측 필요(solvedUsingBacktracking) 목표 등급 후보"를 함께 전달한다.
    ///
    /// - puzzle: 제거가 최종적으로 멈춘 보드. 유일해가 보장된다.
    /// - guessingCandidate: 제거 과정에서 목표 등급으로 판정됐으나 논리 완결이 아닌
    ///   (추측이 필요한) 후보 보드. generate()가 논리 후보를 얻지 못했을 때만 사용한다.
    private struct RemovalResult {
        let puzzle: Board
        let guessingCandidate: Board?
    }

    /// 지정 난이도의 퍼즐을 생성한다.
    ///
    /// 채택 규칙:
    /// 1. 목표 등급 + outcome==.solvedLogically(추측 불필요) 퍼즐이 나오면 즉시 반환한다.
    /// 2. 논리 완결 목표 후보가 없으면, 제거 과정에서 확보한 "추측 필요 목표 등급 후보"를
    ///    별도 슬롯에 보관해 두고, 루프 소진 시 논리 완결 목표 후보가 하나도 없을 때만 반환한다.
    ///    (피드백: 추측이 필요한 퍼즐을 아예 막지 않되, 논리 완결을 우선한다.)
    /// 3. 위 둘 다 없으면 확보한 후보 중 목표에 가장 가까운 등급을 반환한다.
    ///    (Hard 요청에 Normal이 반환될 수 있다. 반환값의 difficulty는 실제 분석 결과다.)
    /// 4. 유효한 퍼즐을 단 하나도 만들지 못한 경우에만 throw한다.
    ///
    /// 호출자는 `result.difficulty != 요청 난이도`인지 확인해 사용자에게 실제 등급을 표시해야 한다.
    /// 또한 `result.analysis.requiresGuessing`으로 추측 필요 여부를 확인할 수 있다.
    ///
    /// 측정 근거는 `엔진 개선: Hard 난이도 생성.md` 및 하네스 측정(최적화 빌드)을 따른다.
    /// Swordfish 기법 추가로 기존에 추측으로 분류되던 다수의 Hard 후보가 논리 완결이 된다.
    ///
    /// 취소(6-3a): 진입 즉시 확인하고, attempt 루프의 매 반복 시작에서도 확인한다.
    ///
    /// - Parameters:
    ///   - difficulty: 목표 난이도
    ///   - rng: 난수 생성기 (inout으로 상태 진행)
    /// - Returns: GeneratedPuzzle
    nonisolated static func generate<G: RandomNumberGenerator>(
        difficulty: Difficulty,
        rng: inout G
    ) throws -> GeneratedPuzzle {
        let signposter = SudokuPerformanceSignposts.signposter
        let signpostID = signposter.makeSignpostID()
        let source = SudokuPerformanceSignposts.puzzleGenerationSource.rawValue
        let interval = signposter.beginInterval(
            "PuzzleGeneration",
            id: signpostID,
            "difficulty=\(difficulty.rawValue) source=\(source, privacy: .public)"
        )
        defer { signposter.endInterval("PuzzleGeneration", interval) }

        try Task.checkCancellation()
        var lastProduced: Difficulty? = nil
        // 목표에 가장 가까운 논리 완결 후보. 정확 일치를 얻지 못했을 때의 대체값.
        var closest: GeneratedPuzzle? = nil
        // 목표 등급이지만 추측이 필요한 후보. 논리 완결 목표 후보가 없을 때만 반환한다.
        var guessingFallback: GeneratedPuzzle? = nil

        for _ in 0..<maxAttempts {
            try Task.checkCancellation()

            // 1. 완성 보드 생성
            guard let solution = try generateFilledBoard(rng: &rng) else { continue }

            // 2. 6종 변환 적용 (기존 RNG 소비 순서를 보존하는 legacy 계획)
            let plan = SudokuTransformation.legacy(rng: &rng)
            let transformed = plan.apply(to: solution)

            // 3. Clue 제거 (유일해 유지). 추측 필요 목표 후보를 별도 슬롯으로 함께 받는다.
            let removal = try removeClues(from: transformed, difficulty: difficulty, rng: &rng)

            // 3-1. 추측 필요 목표 등급 후보를 최초 1회 보관(논리 후보 부재 시의 fallback).
            if guessingFallback == nil, let guessingBoard = removal.guessingCandidate {
                let guessingAnalysis = try Solver.analyzeDifficulty(board: guessingBoard, nodeLimit: nodeLimit)
                if guessingAnalysis.difficulty == difficulty {
                    guessingFallback = GeneratedPuzzle(
                        puzzle: guessingBoard,
                        solution: transformed,
                        difficulty: guessingAnalysis.difficulty,
                        analysis: guessingAnalysis
                    )
                }
            }

            // 4. 최종 정지 보드 난이도 분석
            let analysis = try Solver.analyzeDifficulty(board: removal.puzzle, nodeLimit: nodeLimit)

            // 5. outcome==.solvedLogically(추측 불필요)만 정규 후보로 취급
            guard analysis.outcome == .solvedLogically else { continue }
            lastProduced = analysis.difficulty

            let candidate = GeneratedPuzzle(
                puzzle: removal.puzzle,
                solution: transformed,
                difficulty: analysis.difficulty,
                analysis: analysis
            )

            if analysis.difficulty == difficulty {
                // 목표 등급 + 논리 완결 → 최우선 채택
                return candidate
            }

            closest = closerToTarget(difficulty, between: closest, and: candidate)
        }

        // 논리 완결 목표 후보를 얻지 못했다. 추측 필요 목표 등급 후보가 있으면
        // 이를 우선 반환한다(목표 등급 정확 일치를 유지하되 추측이 필요함).
        if let guessingFallback {
            return guessingFallback
        }

        if let closest {
            return closest
        }

        throw PuzzleGenerationError.exhaustedAttempts(requested: difficulty, lastProduced: lastProduced)
    }

    /// 목표 등급에 더 가까운 후보를 고른다. 거리가 같으면 더 어려운 쪽을 택한다.
    private static func closerToTarget(
        _ target: Difficulty,
        between current: GeneratedPuzzle?,
        and candidate: GeneratedPuzzle
    ) -> GeneratedPuzzle {
        guard let current else { return candidate }
        let currentDistance = abs(current.difficulty.rawValue - target.rawValue)
        let candidateDistance = abs(candidate.difficulty.rawValue - target.rawValue)
        if candidateDistance < currentDistance { return candidate }
        if candidateDistance == currentDistance,
            candidate.difficulty > current.difficulty
        {
            return candidate
        }
        return current
    }

    /// 추측 필요(solvedUsingBacktracking) 보드를 논리 완결로 "수리"한다.
    ///
    /// 제거된 clue를 되살리면 solver가 더 쉽게 풀 수 있어 논리 완결로 전환될 수 있다.
    /// 두 단계로 목표 등급 논리 완결 보드를 찾는다.
    ///
    /// 1) 단일 add-back: 각 제거 clue를 독립적으로 하나만 되살려, solvedLogically이면서
    ///    목표 등급과 정확히 일치하는 최초 보드를 찾는다(가장 흔한 수리 경로).
    /// 2) 순차 add-back: 1)이 실패하면, clue를 역순으로 누적 되살리며 solvedLogically로
    ///    전환되는 최초 지점을 찾는다. 그 지점 등급이 목표면 채택한다.
    ///
    /// - 되살림은 clue 추가이므로 유일해를 절대 깨지 않는다.
    /// - 탐색 순서는 removedCells 역순(가장 최근 제거부터). 결정적이며 RNG 비의존.
    /// - 비용 상한: 대략 2 * removedCells.count 회의 analyzeDifficulty. 실측으로 시간 검증.
    ///
    /// 취소(6-3a): 두 반복 경계마다 확인한다. RNG를 소비하지 않으므로 결정성에 영향이 없다.
    private static func repairToLogical(
        from guessingBoard: Board,
        removedCells: [(index: Int, value: Int)],
        target: Difficulty
    ) throws -> Board? {
        // 1) 단일 add-back 탐색
        for entry in removedCells.reversed() {
            try Task.checkCancellation()
            guard guessingBoard.cells[entry.index].value == nil else { continue }
            var board = guessingBoard
            let (row, col) = Board.position(from: entry.index)
            board[row, col] = Cell(value: entry.value, isGiven: true)

            let analysis = try Solver.analyzeDifficulty(board: board, nodeLimit: nodeLimit)
            if analysis.outcome == .solvedLogically, analysis.difficulty == target {
                return board
            }
        }

        // 2) 순차 누적 add-back 탐색
        var board = guessingBoard
        for entry in removedCells.reversed() {
            try Task.checkCancellation()
            guard board.cells[entry.index].value == nil else { continue }
            let (row, col) = Board.position(from: entry.index)
            board[row, col] = Cell(value: entry.value, isGiven: true)

            let analysis = try Solver.analyzeDifficulty(board: board, nodeLimit: nodeLimit)
            if analysis.outcome == .solvedLogically {
                // 최초 논리 완결 지점. 목표 등급이면 채택, 아니면(대개 목표 미만) 실패.
                return analysis.difficulty == target ? board : nil
            }
        }
        return nil
    }

    // MARK: - 공개 API (SystemRandomNumberGenerator 편의 overload)

    /// SystemRandomNumberGenerator를 사용하는 편의 overload.
    nonisolated static func generate(difficulty: Difficulty) throws -> GeneratedPuzzle {
        try Task.checkCancellation()
        var rng = SystemRandomNumberGenerator()
        return try generate(difficulty: difficulty, rng: &rng)
    }

    // MARK: - 완성 보드 생성

    /// Backtracking + 셔플로 랜덤 완성 보드를 생성한다.
    /// 첫 번째 행을 셔플하여 시작하고, MRV + 랜덤 후보 순서로 탐색한다.
    private static func generateFilledBoard<G: RandomNumberGenerator>(rng: inout G) throws -> Board? {
        var board = Board.empty()

        // 첫 행을 1~9 셔플로 채움 (시드 다양성 확보)
        var firstRow = Array(1...9)
        firstRow.shuffle(using: &rng)
        for col in 0..<9 {
            board[0, col] = Cell(value: firstRow[col], isGiven: false)
        }

        // 완성 보드 탐색도 solve/countSolutions와 동일한 노드 예산 안에서 끝낸다.
        // 제한을 소진한 attempt는 실패로 돌려 상위 maxAttempts 루프가 다음 seed 상태를 사용한다.
        var nodeCount = 0
        if try fillBoard(board: &board, startIndex: 9, nodeCount: &nodeCount, rng: &rng) {
            return board
        }
        return nil
    }

    /// 재귀 backtracking으로 보드를 채운다.
    /// 후보 순서를 셔플하여 매번 다른 완성 보드를 생성한다.
    ///
    /// 취소(6-3a): 재귀 노드 경계마다 확인한다. RNG 소비(shuffle) **전에** 확인하므로
    /// 취소되지 않은 정상 경로의 RNG 소비 순서는 그대로다.
    private static func fillBoard<G: RandomNumberGenerator>(
        board: inout Board,
        startIndex: Int,
        nodeCount: inout Int,
        rng: inout G
    ) throws -> Bool {
        try Task.checkCancellation()
        nodeCount += 1
        guard nodeCount <= nodeLimit else { return false }

        // 다음 빈 셀 찾기
        var idx = startIndex
        while idx < 81 && board.cells[idx].value != nil {
            idx += 1
        }
        if idx >= 81 { return true }  // 모든 셀 채움

        let (row, col) = Board.position(from: idx)
        var candidates = Array(1...9)
        candidates.shuffle(using: &rng)

        for value in candidates {
            if board.isValidPlacement(row: row, column: col, value: value) {
                board[row, col] = Cell(value: value, isGiven: false)
                if try fillBoard(
                    board: &board,
                    startIndex: idx + 1,
                    nodeCount: &nodeCount,
                    rng: &rng
                ) {
                    return true
                }
                board[row, col] = Cell(value: nil, isGiven: false)
            }
        }
        return false
    }

    // MARK: - Clue 제거 (목표 지향 정지)

    /// 목표 난이도에 도달하도록 clue를 제거한다.
    ///
    /// 목표 지향(target-directed) 전략:
    ///
    /// 1) given 마킹 후 제거 순서를 셔플한다.
    /// 2) 유일해가 유지되는 한 셀을 제거한다(countSolutions == .one 만 채택,
    ///    zero/multiple/exhausted 는 즉시 rollback). 유일해 강제는 무조건 유지한다.
    /// 3) 최소 제거 바닥(minRemovals)까지는 난이도 검사 없이 제거만 진행해
    ///    지나치게 쉬운(clue 과다) 퍼즐을 방지한다.
    /// 4) 바닥을 넘어선 뒤에는 매 제거마다 analyzeDifficulty로 분석하여:
    ///    - outcome == .solvedLogically 이고 목표 등급 정확 일치 → 즉시 채택, 종료.
    ///    - outcome == .solvedLogically 이고 목표 초과 → 이 제거는 rollback(목표 등급 유지).
    ///    - outcome == .solvedLogically 이고 목표 미만 → 계속 제거하여 난이도를 올린다.
    ///    - outcome == .solvedUsingBacktracking(추측 필요) → **즉시 rollback하지 않는다**.
    ///      제거된 상태의 난이도가 목표 등급이면 그 보드를 guessingCandidate 슬롯에 최초 1회
    ///      보관한 뒤, 이 제거는 rollback하고 다른 셀 제거를 계속 시도한다. 이렇게 하면
    ///      Swordfish 추가로 논리 완결이 가능한 목표 후보에 도달할 기회를 유지하면서,
    ///      논리 후보를 못 찾을 때의 fallback(추측 필요 목표 퍼즐)도 확보한다.
    ///    - outcome == .unsolvable(모순) → rollback.
    ///
    /// 왜 solvedUsingBacktracking을 rollback 후 계속 진행하는가(구현 근거):
    /// 문서 실험은 "되돌림을 완전히 없애면" 최종 보드의 80%가 추측 필요가 됨을 보였다.
    /// 추측을 fallback으로만 남기고(피드백: 추측 비율 목표 ≤50%) 우선 논리 완결을 찾으려면,
    /// 추측 제거를 채택하지 않고 되돌린 뒤 다른 셀을 시도하는 것이 옳다. 되돌리므로
    /// removed 카운트가 무한히 늘지 않고, 순회가 끝나면 정지한다.
    ///
    /// 반환: RemovalResult(puzzle, guessingCandidate). 난이도는 하드코딩하지 않으며
    /// 실제 판정은 상위 generate()가 analyzeDifficulty로 다시 확인한다.
    ///
    /// - Note: nodeLimit/countSolutions 예산은 PuzzleGenerator.nodeLimit(100,000)와 동일.
    ///
    /// 취소(6-3a): 제거 루프의 매 반복 시작에서 확인한다. RNG를 소비하지 않으므로
    /// (제거 순서는 진입 시 한 번만 셔플됨) 취소되지 않은 정상 경로에 영향이 없다.
    private static func removeClues<G: RandomNumberGenerator>(
        from board: Board,
        difficulty: Difficulty,
        rng: inout G
    ) throws -> RemovalResult {
        // 목표 난이도별 최소 제거 바닥.
        // 바닥까지는 무조건 제거를 시도하여 난이도 하한을 확보하고,
        // 이후에는 목표 초과를 막는 방향으로 제어한다.
        let minRemovals: Int
        switch difficulty {
        case .easy: minRemovals = 35
        case .normal: minRemovals = 45
        case .hard: minRemovals = 40
        }

        // given 마킹
        var cells = board.cells
        for i in 0..<81 {
            cells[i] = Cell(value: cells[i].value, isGiven: cells[i].value != nil)
        }
        var puzzle = Board(cells: cells)

        // 제거 순서를 셔플
        var indices = Array(0..<81)
        indices.shuffle(using: &rng)

        // 추측 필요 목표 등급 후보(최초 1회 보관).
        var guessingCandidate: Board? = nil
        // 실제로 제거된 셀의 (index, value). add-back 수리에 사용한다.
        var removedCells: [(index: Int, value: Int)] = []

        var removed = 0
        for idx in indices {
            try Task.checkCancellation()
            guard let cellValue = puzzle.cells[idx].value else { continue }

            // 임시 제거
            let backup = puzzle.cells[idx]
            let (row, col) = Board.position(from: idx)
            puzzle[row, col] = Cell(value: nil, isGiven: false)

            // 유일해 검증: one 이외(zero/multiple/exhausted)는 즉시 rollback
            let solutionCount = try Solver.countSolutions(board: puzzle, upTo: 2, nodeLimit: nodeLimit)
            guard solutionCount == .one else {
                puzzle[row, col] = backup
                continue
            }
            removed += 1
            removedCells.append((idx, cellValue))

            // 최소 제거 바닥에 도달하기 전에는 난이도 검사 없이 계속 제거한다.
            guard removed >= minRemovals else { continue }

            // 바닥 이후: 난이도를 분석하여 목표 지향으로 정지/rollback을 결정한다.
            let analysis = try Solver.analyzeDifficulty(board: puzzle, nodeLimit: nodeLimit)

            switch analysis.outcome {
            case .solvedLogically:
                if analysis.difficulty == difficulty {
                    // 목표 난이도 + 논리 완결에 정확히 도달 → 즉시 채택하고 종료
                    return RemovalResult(puzzle: puzzle, guessingCandidate: guessingCandidate)
                }
                if analysis.difficulty > difficulty {
                    // 목표 초과 → 이 제거를 rollback하여 목표 등급을 유지
                    puzzle[row, col] = backup
                    removed -= 1
                    removedCells.removeLast()
                }
            // analysis.difficulty < difficulty: 아직 쉬움 → 계속 제거해 난이도를 올린다.

            case .solvedUsingBacktracking:
                // 추측 필요. add-back 수리로 논리 완결 목표 후보를 시도한다:
                // 제거된 clue를 하나씩 되살려 outcome이 solvedLogically가 되는 지점을 찾고,
                // 그 지점이 목표 등급이면 논리 완결 목표로 즉시 채택한다.
                // 추측 보드 자체의 논리 부분 등급과 무관하게 시도한다(add-back 경로가
                // 목표 등급 논리 완결 구간을 지날 수 있다).
                if let repaired = try repairToLogical(
                    from: puzzle, removedCells: removedCells,
                    target: difficulty)
                {
                    return RemovalResult(puzzle: repaired, guessingCandidate: guessingCandidate)
                }
                // 수리 실패. 목표 등급이면 fallback 슬롯에 최초 1회 보관.
                if guessingCandidate == nil, analysis.difficulty == difficulty {
                    guessingCandidate = puzzle
                }
                // 채택하지 않고 되돌린 뒤 다른 셀 제거를 계속 시도한다.
                puzzle[row, col] = backup
                removed -= 1
                removedCells.removeLast()

            case .unsolvable, .searchExhausted:
                // 모순/분석 불완전 → rollback
                puzzle[row, col] = backup
                removed -= 1
                removedCells.removeLast()
            }
        }

        // 모든 후보를 순회했으나 정확한 목표 등급 논리 완결에서 멈추지 못했다.
        // 현재까지 유일해가 보장된 보드를 최종 정지 보드로, 확보한 추측 후보를 함께 반환한다.
        // 실제 난이도는 상위 generate()가 재분석한다.
        return RemovalResult(puzzle: puzzle, guessingCandidate: guessingCandidate)
    }
}
