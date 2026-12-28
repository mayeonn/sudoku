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
// 5. outcome==.solvedLogically + 목표 등급이면 GeneratedPuzzle 반환, 아니면 다음 attempt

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

    /// 지정 난이도의 퍼즐을 생성한다.
    /// maxAttempts 내에 목표 난이도를 달성하지 못하면 PuzzleGenerationError.exhaustedAttempts를 throw한다.
    /// - Parameters:
    ///   - difficulty: 목표 난이도
    ///   - rng: 난수 생성기 (inout으로 상태 진행)
    /// - Returns: GeneratedPuzzle
    nonisolated static func generate<G: RandomNumberGenerator>(
        difficulty: Difficulty,
        rng: inout G
    ) throws -> GeneratedPuzzle {
        var lastProduced: Difficulty? = nil

        for _ in 0..<maxAttempts {
            // 1. 완성 보드 생성
            guard let solution = generateFilledBoard(rng: &rng) else { continue }

            // 2. 6종 변환 적용
            let transformed = applyTransformations(board: solution, rng: &rng)

            // 3. Clue 제거 (유일해 유지)
            let puzzle = removeClues(from: transformed, difficulty: difficulty, rng: &rng)

            // 4. 난이도 분석
            let analysis = Solver.analyzeDifficulty(board: puzzle, nodeLimit: nodeLimit)

            // 5. outcome==.solvedLogically + 목표 등급 확인
            guard analysis.outcome == .solvedLogically else { continue }
            lastProduced = analysis.difficulty

            if analysis.difficulty == difficulty {
                return GeneratedPuzzle(
                    puzzle: puzzle,
                    solution: transformed,
                    difficulty: analysis.difficulty,
                    analysis: analysis
                )
            }
        }

        throw PuzzleGenerationError.exhaustedAttempts(requested: difficulty, lastProduced: lastProduced)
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
        if idx >= 81 { return true } // 모든 셀 채움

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
    /// 기존의 "고정 빈칸 수까지만 제거" 방식은 최종 난이도를 통제하지 못했다.
    /// 대신 다음 목표 지향(target-directed) 전략을 사용한다.
    ///
    /// 1) given 마킹 후 제거 순서를 셔플한다.
    /// 2) 유일해가 유지되는 한 셀을 제거한다(countSolutions == .one 만 채택,
    ///    zero/multiple/exhausted 는 즉시 rollback).
    /// 3) 최소 제거 바닥(minRemovals)까지는 난이도 검사 없이 제거만 진행해
    ///    지나치게 쉬운(clue 과다) 퍼즐을 방지한다.
    /// 4) 바닥을 넘어선 뒤에는 매 제거마다 analyzeDifficulty로 분석하여:
    ///    - outcome != .solvedLogically 가 되면(= backtracking 필요/모순) 그 제거를 rollback.
    ///    - 실제 난이도(analysis.difficulty)가 목표를 초과하면 그 제거를 rollback.
    ///      (예: normal 목표인데 x-wing까지 필요한 hard가 되면 되돌린다)
    ///    - 실제 난이도가 정확히 목표와 일치하면 그 퍼즐을 즉시 채택하고 종료한다.
    ///
    /// 반환 규칙: 난이도는 절대 하드코딩하지 않는다. 이 함수는 "목표에 도달했거나
    /// 더 제거하면 목표를 벗어나는" 지점의 논리 완결(solvedLogically) 보드만 돌려주며,
    /// 실제 난이도 판정은 상위 generate()가 analyzeDifficulty로 다시 확인한다.
    ///
    /// - Note: 여기서의 nodeLimit/countSolutions 예산은 PuzzleGenerator.nodeLimit(100,000)와
    ///         동일하며 변경하지 않는다.
    private static func removeClues<G: RandomNumberGenerator>(
        from board: Board,
        difficulty: Difficulty,
        rng: inout G
    ) -> Board {
        // 목표 난이도별 최소 제거 바닥.
        // 바닥까지는 무조건 제거를 시도하여 난이도 하한을 확보하고,
        // 이후에는 목표 초과를 막는 방향으로 제어한다.
        let minRemovals: Int
        switch difficulty {
        case .easy: minRemovals = 30
        case .normal: minRemovals = 40
        case .hard: minRemovals = 48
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

        var removed = 0
        for idx in indices {
            guard puzzle.cells[idx].value != nil else { continue }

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

            // 최소 제거 바닥에 도달하기 전에는 난이도 검사 없이 계속 제거한다.
            guard removed >= minRemovals else { continue }

            // 바닥 이후: 난이도를 분석하여 목표 지향으로 정지/rollback을 결정한다.
            let analysis = Solver.analyzeDifficulty(board: puzzle, nodeLimit: nodeLimit)

            // 논리로 완결되지 않으면(= backtracking 필요/모순) 이 제거는 너무 과했다 → rollback
            guard analysis.outcome == .solvedLogically else {
                puzzle[row, col] = backup
                removed -= 1
                continue
            }

            if analysis.difficulty == difficulty {
                // 목표 난이도에 정확히 도달 → 즉시 채택하고 종료
                return puzzle
            }

            if analysis.difficulty > difficulty {
                // 목표를 초과(더 어려워짐) → 이 제거를 rollback하여 목표 등급을 유지
                puzzle[row, col] = backup
                removed -= 1
                continue
            }

            // analysis.difficulty < difficulty: 아직 목표보다 쉬움 → 계속 제거하여 난이도를 올린다.
        }

        // 모든 후보를 순회했으나 정확한 목표 등급에서 멈추지 못한 경우,
        // 현재까지 유일해가 보장된 논리 완결 보드를 그대로 반환한다.
        // 실제 난이도는 상위 generate()가 재분석하며, 목표와 다르면 다음 attempt로 넘어간다.
        return puzzle
    }
}
