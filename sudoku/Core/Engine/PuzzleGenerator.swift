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
// 2. 6종 private 변환 (숫자 치환, 밴드 내 행 교환, 스택 내 열 교환, 밴드 교환, 스택 교환, 전치)
// 3. Clue 제거 (매번 countSolutions upTo:2, one만 유지, zero/multiple/exhausted rollback)
// 4. 최종 난이도 분석
// 5. outcome==.solvedLogically + 목표 등급이면 즉시 반환. 논리 완결 목표 후보가 없으면
//    제거 과정에서 확보한 "추측 필요 목표 등급" 후보를 fallback으로 반환한다(추측을 막지 않되 우선순위 최하).

// MARK: - GeneratedPuzzle

/// 생성된 퍼즐의 완전한 결과.
/// puzzle: 빈 칸이 있는 퍼즐 보드.
/// solution: 유일한 정답 보드.
/// difficulty: 실제 난이도 등급.
/// analysis: 상세 난이도 분석 결과.
nonisolated struct GeneratedPuzzle: Sendable, Equatable {
    let puzzle: Board
    let solution: Board
    let difficulty: Difficulty
    let analysis: DifficultyAnalysis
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
    /// - Parameters:
    ///   - difficulty: 목표 난이도
    ///   - rng: 난수 생성기 (inout으로 상태 진행)
    /// - Returns: GeneratedPuzzle
    nonisolated static func generate<G: RandomNumberGenerator>(
        difficulty: Difficulty,
        rng: inout G
    ) throws -> GeneratedPuzzle {
        var lastProduced: Difficulty? = nil
        // 목표에 가장 가까운 논리 완결 후보. 정확 일치를 얻지 못했을 때의 대체값.
        var closest: GeneratedPuzzle? = nil
        // 목표 등급이지만 추측이 필요한 후보. 논리 완결 목표 후보가 없을 때만 반환한다.
        var guessingFallback: GeneratedPuzzle? = nil

        for _ in 0..<maxAttempts {
            // 1. 완성 보드 생성
            guard let solution = generateFilledBoard(rng: &rng) else { continue }

            // 2. 6종 변환 적용
            let transformed = applyTransformations(board: solution, rng: &rng)

            // 3. Clue 제거 (유일해 유지). 추측 필요 목표 후보를 별도 슬롯으로 함께 받는다.
            let removal = removeClues(from: transformed, difficulty: difficulty, rng: &rng)

            // 3-1. 추측 필요 목표 등급 후보를 최초 1회 보관(논리 후보 부재 시의 fallback).
            if guessingFallback == nil, let guessingBoard = removal.guessingCandidate {
                let guessingAnalysis = Solver.analyzeDifficulty(board: guessingBoard, nodeLimit: nodeLimit)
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
            let analysis = Solver.analyzeDifficulty(board: removal.puzzle, nodeLimit: nodeLimit)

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
    private static func repairToLogical(
        from guessingBoard: Board,
        removedCells: [(index: Int, value: Int)],
        target: Difficulty
    ) -> Board? {
        // 1) 단일 add-back 탐색
        for entry in removedCells.reversed() {
            guard guessingBoard.cells[entry.index].value == nil else { continue }
            var board = guessingBoard
            let (row, col) = Board.position(from: entry.index)
            board[row, col] = Cell(value: entry.value, isGiven: true)

            let analysis = Solver.analyzeDifficulty(board: board, nodeLimit: nodeLimit)
            if analysis.outcome == .solvedLogically, analysis.difficulty == target {
                return board
            }
        }

        // 2) 순차 누적 add-back 탐색
        var board = guessingBoard
        for entry in removedCells.reversed() {
            guard board.cells[entry.index].value == nil else { continue }
            let (row, col) = Board.position(from: entry.index)
            board[row, col] = Cell(value: entry.value, isGiven: true)

            let analysis = Solver.analyzeDifficulty(board: board, nodeLimit: nodeLimit)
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
        var rng = SystemRandomNumberGenerator()
        return try generate(difficulty: difficulty, rng: &rng)
    }

    // MARK: - 완성 보드 생성

    /// Backtracking + 셔플로 랜덤 완성 보드를 생성한다.
    /// 첫 번째 행을 셔플하여 시작하고, MRV + 랜덤 후보 순서로 탐색한다.
    private static func generateFilledBoard<G: RandomNumberGenerator>(rng: inout G) -> Board? {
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
        if fillBoard(board: &board, startIndex: 9, nodeCount: &nodeCount, rng: &rng) {
            return board
        }
        return nil
    }

    /// 재귀 backtracking으로 보드를 채운다.
    /// 후보 순서를 셔플하여 매번 다른 완성 보드를 생성한다.
    private static func fillBoard<G: RandomNumberGenerator>(
        board: inout Board,
        startIndex: Int,
        nodeCount: inout Int,
        rng: inout G
    ) -> Bool {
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
                if fillBoard(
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

    // MARK: - 6종 변환

    /// 6종의 대칭 변환을 무작위 순서로 적용한다.
    /// 숫자 치환, 밴드 내 행 교환, 스택 내 열 교환, 밴드 교환, 스택 교환, 전치.
    private static func applyTransformations<G: RandomNumberGenerator>(
        board: Board,
        rng: inout G
    ) -> Board {
        var result = board

        // 1. 숫자 레이블 치환 (1~9의 순열로 매핑)
        result = permuteDigits(board: result, rng: &rng)

        // 2. 밴드 내 행 교환 (각 3-행 밴드 내에서 행 셔플)
        result = shuffleRowsWithinBands(board: result, rng: &rng)

        // 3. 스택 내 열 교환 (각 3-열 스택 내에서 열 셔플)
        result = shuffleColumnsWithinStacks(board: result, rng: &rng)

        // 4. 밴드 교환 (3개 밴드의 순서 셔플)
        result = shuffleBands(board: result, rng: &rng)

        // 5. 스택 교환 (3개 스택의 순서 셔플)
        result = shuffleStacks(board: result, rng: &rng)

        // 6. 전치. 다른 변환의 셔플이 이미 무작위성을 제공하므로 조건 없이 실행해
        // 합의된 여섯 연산이 모든 생성 attempt의 실제 파이프라인에 포함되도록 한다.
        result = transpose(board: result)

        return result
    }

    /// 숫자 레이블 치환: 1~9를 다른 순열로 매핑.
    private static func permuteDigits<G: RandomNumberGenerator>(board: Board, rng: inout G) -> Board {
        var mapping = Array(1...9)
        mapping.shuffle(using: &rng)
        // mapping[i-1] = i가 매핑되는 새 숫자

        var newCells = board.cells
        for i in 0..<81 {
            if let value = newCells[i].value {
                newCells[i] = Cell(value: mapping[value - 1], isGiven: newCells[i].isGiven)
            }
        }
        return Board(cells: newCells)
    }

    /// 밴드 내 행 교환: 각 3-행 밴드 내에서 행을 셔플.
    private static func shuffleRowsWithinBands<G: RandomNumberGenerator>(
        board: Board, rng: inout G
    ) -> Board {
        var newCells = [Cell](repeating: Cell(), count: 81)
        for band in 0..<3 {
            var rows = [band * 3, band * 3 + 1, band * 3 + 2]
            rows.shuffle(using: &rng)
            for (newLocalRow, originalRow) in rows.enumerated() {
                let newRow = band * 3 + newLocalRow
                for col in 0..<9 {
                    newCells[newRow * 9 + col] = board.cells[originalRow * 9 + col]
                }
            }
        }
        return Board(cells: newCells)
    }

    /// 스택 내 열 교환: 각 3-열 스택 내에서 열을 셔플.
    private static func shuffleColumnsWithinStacks<G: RandomNumberGenerator>(
        board: Board, rng: inout G
    ) -> Board {
        var newCells = [Cell](repeating: Cell(), count: 81)
        for stack in 0..<3 {
            var cols = [stack * 3, stack * 3 + 1, stack * 3 + 2]
            cols.shuffle(using: &rng)
            for (newLocalCol, originalCol) in cols.enumerated() {
                let newCol = stack * 3 + newLocalCol
                for row in 0..<9 {
                    newCells[row * 9 + newCol] = board.cells[row * 9 + originalCol]
                }
            }
        }
        return Board(cells: newCells)
    }

    /// 밴드 교환: 3개 밴드(3행 단위)의 순서를 셔플.
    private static func shuffleBands<G: RandomNumberGenerator>(board: Board, rng: inout G) -> Board {
        var bands = [0, 1, 2]
        bands.shuffle(using: &rng)
        var newCells = [Cell](repeating: Cell(), count: 81)
        for (newBand, originalBand) in bands.enumerated() {
            for r in 0..<3 {
                for col in 0..<9 {
                    newCells[(newBand * 3 + r) * 9 + col] = board.cells[(originalBand * 3 + r) * 9 + col]
                }
            }
        }
        return Board(cells: newCells)
    }

    /// 스택 교환: 3개 스택(3열 단위)의 순서를 셔플.
    private static func shuffleStacks<G: RandomNumberGenerator>(board: Board, rng: inout G) -> Board {
        var stacks = [0, 1, 2]
        stacks.shuffle(using: &rng)
        var newCells = [Cell](repeating: Cell(), count: 81)
        for (newStack, originalStack) in stacks.enumerated() {
            for c in 0..<3 {
                for row in 0..<9 {
                    newCells[row * 9 + (newStack * 3 + c)] = board.cells[row * 9 + (originalStack * 3 + c)]
                }
            }
        }
        return Board(cells: newCells)
    }

    /// 전치: 행과 열을 교환.
    private static func transpose(board: Board) -> Board {
        var newCells = [Cell](repeating: Cell(), count: 81)
        for row in 0..<9 {
            for col in 0..<9 {
                newCells[col * 9 + row] = board.cells[row * 9 + col]
            }
        }
        return Board(cells: newCells)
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
    private static func removeClues<G: RandomNumberGenerator>(
        from board: Board,
        difficulty: Difficulty,
        rng: inout G
    ) -> RemovalResult {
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
            guard let cellValue = puzzle.cells[idx].value else { continue }

            // 임시 제거
            let backup = puzzle.cells[idx]
            let (row, col) = Board.position(from: idx)
            puzzle[row, col] = Cell(value: nil, isGiven: false)

            // 유일해 검증: one 이외(zero/multiple/exhausted)는 즉시 rollback
            let solutionCount = Solver.countSolutions(board: puzzle, upTo: 2, nodeLimit: nodeLimit)
            guard solutionCount == .one else {
                puzzle[row, col] = backup
                continue
            }
            removed += 1
            removedCells.append((idx, cellValue))

            // 최소 제거 바닥에 도달하기 전에는 난이도 검사 없이 계속 제거한다.
            guard removed >= minRemovals else { continue }

            // 바닥 이후: 난이도를 분석하여 목표 지향으로 정지/rollback을 결정한다.
            let analysis = Solver.analyzeDifficulty(board: puzzle, nodeLimit: nodeLimit)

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
                if let repaired = repairToLogical(from: puzzle, removedCells: removedCells,
                                                  target: difficulty) {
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
