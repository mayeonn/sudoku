// SolverTests.swift
// sudokuTests
//
// Solver 논리 기법, backtracking, 난이도 분석 테스트.

import Testing

@testable import sudoku

struct SolverTests {

    // MARK: - 헬퍼: 문자열로 보드 생성

    /// "0"=빈칸, "1"~"9"=값. 81자리 문자열에서 Board를 생성한다.
    private func makeBoard(_ str: String) -> Board {
        let chars = Array(str)
        precondition(chars.count == 81, "보드 문자열은 81자여야 합니다")
        let cells = chars.map { ch -> Cell in
            if ch == "0" || ch == "." {
                return Cell(value: nil, isGiven: false)
            }
            let value = Int(String(ch))!
            return Cell(value: value, isGiven: true)
        }
        return Board(cells: cells)
    }

    // MARK: - Naked Single 테스트

    @Test func nakedSingleDetected() throws {
        // 첫 행에 2~9를 채우고 (0,0)만 비움 → naked single = 1
        var cells = Array(repeating: Cell(), count: 81)
        for col in 1..<9 {
            cells[col] = Cell(value: col + 1, isGiven: true)  // 2~9
        }
        let board = Board(cells: cells)
        let step = try Solver.nextLogicalStep(board: board)

        #expect(step != nil)
        #expect(step?.technique == .nakedSingle)
        #expect(step?.placements.count == 1)
        #expect(step?.placements.first?.value == 1)
        #expect(step?.placements.first?.position == CellPosition(row: 0, column: 0))
    }

    // MARK: - Hidden Single 테스트

    @Test func hiddenSingleDetected() throws {
        // 유효한 Normal 퍼즐에서 Naked Single들을 공개 API로 순서대로 배치한 뒤,
        // 첫 비-Naked 단계가 Hidden Single인지 검증한다. 보드는 생성기의 실제 유일해
        // 퍼즐에서 가져왔으므로 중복 given을 이용한 거짓 fixture가 아니다.
        var board = makeBoard(
            "080000309000700500006002807001903005070000900040000080002401000064085002000000050"
        )
        var step = try Solver.nextLogicalStep(board: board)
        var appliedNakedSingles = 0

        while step?.technique == .nakedSingle, appliedNakedSingles < 81 {
            let placement = step!.placements[0]
            board[placement.position.row, placement.position.column] = Cell(
                value: placement.value,
                isGiven: false
            )
            appliedNakedSingles += 1
            step = try Solver.nextLogicalStep(board: board)
        }

        #expect(step?.technique == .hiddenSingle)
        #expect(step?.placements.count == 1)
        #expect(step?.eliminations.isEmpty == true)
    }

    // MARK: - Backtracking Solve 테스트

    @Test func solveEmptyBoard() throws {
        let board = Board.empty()
        let (result, solution) = try Solver.solve(board: board)
        #expect(result == .solved)
        #expect(solution != nil)
        #expect(solution!.isFilled)
    }

    @Test func solveValidPuzzle() throws {
        // 간단한 퍼즐 (첫 행 빈 칸 하나)
        var cells = Array(repeating: Cell(), count: 81)
        let firstRow = [0, 2, 3, 4, 5, 6, 7, 8, 9]  // 0 = 빈칸 → 정답 1
        for col in 0..<9 {
            if firstRow[col] == 0 {
                cells[col] = Cell(value: nil, isGiven: false)
            } else {
                cells[col] = Cell(value: firstRow[col], isGiven: true)
            }
        }
        let board = Board(cells: cells)
        let (result, solution) = try Solver.solve(board: board)
        #expect(result == .solved)
        #expect(solution != nil)
        #expect(solution![0, 0].value == 1)
    }

    @Test func solveContradiction() throws {
        // 같은 행에 같은 값 → unsolvable
        var cells = Array(repeating: Cell(), count: 81)
        cells[0] = Cell(value: 5, isGiven: true)
        cells[1] = Cell(value: 5, isGiven: true)
        let board = Board(cells: cells)
        let (result, _) = try Solver.solve(board: board)
        #expect(result == .unsolvable)
    }

    @Test func solveNodeLimitExhausted() throws {
        // 매우 작은 nodeLimit로 빈 보드 풀기 → exhausted
        let board = Board.empty()
        let (result, _) = try Solver.solve(board: board, nodeLimit: 1)
        #expect(result == .searchExhausted)
    }

    // MARK: - CountSolutions 테스트

    @Test func countSolutionsFilledBoard() throws {
        // 완성된 유효 보드 → one
        // generate를 사용하지 않고 빈 보드를 직접 풀어 완성 보드를 만든다.
        let (_, solution) = try Solver.solve(board: Board.empty())
        if let sol = solution {
            let count = try Solver.countSolutions(board: sol)
            #expect(count == .one)
        }
    }

    @Test func countSolutionsEmpty() throws {
        let board = Board.empty()
        let count = try Solver.countSolutions(board: board, upTo: 2)
        #expect(count == .multiple)
    }

    @Test func countSolutionsContradiction() throws {
        var cells = Array(repeating: Cell(), count: 81)
        cells[0] = Cell(value: 5, isGiven: true)
        cells[1] = Cell(value: 5, isGiven: true)
        let board = Board(cells: cells)
        let count = try Solver.countSolutions(board: board)
        #expect(count == .zero)
    }

    // MARK: - Difficulty Analysis 테스트

    @Test func analyzeDifficultyOnSolvedBoard() throws {
        // 완전 채워진 보드 → 0 steps, solvedLogically, easy
        let (_, solution) = try Solver.solve(board: Board.empty())
        guard let sol = solution else { return }

        let analysis = try Solver.analyzeDifficulty(board: sol)
        #expect(analysis.outcome == .solvedLogically)
        #expect(analysis.totalSteps == 0)
        #expect(analysis.difficulty == .easy)
        #expect(analysis.requiresGuessing == false)
    }

    // MARK: - SolveStep 구조화 테스트

    @Test func solveStepPatternCellsAreSorted() {
        let step = SolveStep(
            technique: .nakedPair,
            patternCells: [CellPosition(row: 5, column: 3), CellPosition(row: 2, column: 1)],
            constrainingHouses: [.row(2)],
            eliminatingHouses: [.row(2)],
            focusValues: [7, 3],
            placements: [],
            eliminations: [CandidateElimination(position: CellPosition(row: 0, column: 0), values: [3])]
        )
        #expect(step.patternCells == [CellPosition(row: 2, column: 1), CellPosition(row: 5, column: 3)])
        #expect(step.focusValues == [3, 7])
        // house는 솔버가 고른 순서를 그대로 보존한다(X-Wing의 base 2줄 순서가 의미를 가진다).
        #expect(step.constrainingHouses == [.row(2)])
        #expect(step.eliminatingHouses == [.row(2)])
    }

    // MARK: - 성립 house 적재 (5-1단계)

    /// single 계열은 패턴 칸이 없다. 옛 `evidenceCells`에는 **대상 칸 자신**이 들어가 있어
    /// 힌트 강조가 한 칸으로 붕괴했고, 그것이 5-1단계가 고친 결함이다.
    @Test func singleTechniquesCarryNoPatternCells() throws {
        // 40번 칸만 비운 보드 → naked single.
        let solved = (0..<81).map { index -> Int in
            let (row, column) = (index / 9, index % 9)
            return ((row * 3 + row / 3 + column) % 9) + 1
        }
        var cells = solved.map { Cell(value: $0, isGiven: true) }
        cells[40] = Cell(value: nil, isGiven: false)
        let step = try Solver.nextLogicalStep(board: Board(cells: cells))

        #expect(step?.technique == .nakedSingle)
        #expect(step?.patternCells.isEmpty == true)
        // naked single의 제약은 peer 집합 전체이고 특정 unit이 아니다.
        #expect(step?.constrainingHouses.isEmpty == true)
        #expect(step?.eliminatingHouses.isEmpty == true)
        #expect(step?.placements.first?.position.index == 40)
    }

    /// Hidden Single은 **성립한 house를 실어 보낸다.** 탐색 순서(행 → 열 → 박스)에서 먼저
    /// 걸린 house가 채택되므로 이 값은 밖에서 복원할 수 없고, 근거 문안이 이름으로 부른다.
    @Test func hiddenSingleReportsTheHouseItWasFoundIn() throws {
        let board = makeBoard(
            "100300728002701069700200015001600804500400103040017652217000546090576231635124987"
        )
        let analysis = try Solver.analyzeDifficulty(board: board)
        let hiddenSingles = analysis.steps.filter { $0.technique == .hiddenSingle }
        #expect(!hiddenSingles.isEmpty)
        for step in hiddenSingles {
            // house가 정확히 1개이고, 배치 대상 칸이 그 house에 속한다.
            #expect(step.constrainingHouses.count == 1)
            guard let house = step.constrainingHouses.first,
                let target = step.placements.first?.position.index
            else { continue }
            #expect(house.indices.contains(target))
            // placement 기법이므로 제거 house는 없다.
            #expect(step.eliminatingHouses.isEmpty)
        }
    }

    /// Pointing Pair는 박스가 제약하고 줄에서 제거된다.
    /// Box-Line Reduction은 그 반대다. 두 house가 서로 다르다는 것이 두 배열을 둔 이유다.
    @Test func pointingAndBoxLineCarryOppositeHouseRoles() throws {
        let board = makeBoard(
            "200039675000060492690702831406020000102980006930600120000090260520306010069210503"
        )
        let analysis = try Solver.analyzeDifficulty(board: board)

        for step in analysis.steps where step.technique == .pointingPair {
            #expect(step.constrainingHouses.count == 1)
            #expect(step.eliminatingHouses.count == 1)
            if case .box = step.constrainingHouses[0] {
            } else {
                Issue.record("pointingPair의 constraining house는 박스여야 한다")
            }
            if case .box = step.eliminatingHouses[0] {
                Issue.record("pointingPair의 eliminating house는 행 또는 열이어야 한다")
            }
        }
        for step in analysis.steps where step.technique == .boxLineReduction {
            #expect(step.constrainingHouses.count == 1)
            #expect(step.eliminatingHouses.count == 1)
            if case .box = step.constrainingHouses[0] {
                Issue.record("boxLineReduction의 constraining house는 행 또는 열이어야 한다")
            }
            if case .box = step.eliminatingHouses[0] {
            } else {
                Issue.record("boxLineReduction의 eliminating house는 박스여야 한다")
            }
        }
    }

    /// 기법별 house 적재 규격을 한 표로 고정한다.
    /// 기법이 추가되면 이 테스트가 그 기법의 규격을 명시하도록 강제한다.
    @Test func houseCardinalityMatchesTechniqueSpec() throws {
        let boards = [
            "100300728002701069700200015001600804500400103040017652217000546090576231635124987",
            "200039675000060492690702831406020000102980006930600120000090260520306010069210503",
            "086120050149605802052900100461752008593846200827319645635201480278403500914500020",
        ]
        for raw in boards {
            for step in try Solver.analyzeDifficulty(board: makeBoard(raw)).steps {
                switch step.technique {
                case .nakedSingle:
                    #expect(step.constrainingHouses.isEmpty)
                    #expect(step.eliminatingHouses.isEmpty)
                case .hiddenSingle:
                    #expect(step.constrainingHouses.count == 1)
                    #expect(step.eliminatingHouses.isEmpty)
                case .nakedPair, .hiddenPair, .pointingPair, .boxLineReduction:
                    #expect(step.constrainingHouses.count == 1)
                    #expect(step.eliminatingHouses.count == 1)
                case .xWing:
                    #expect(step.constrainingHouses.count == 2)
                    #expect(step.eliminatingHouses.count == 2)
                case .swordfish:
                    #expect(step.constrainingHouses.count == 3)
                    #expect(step.eliminatingHouses.count == 3)
                }
            }
        }
    }

    /// `SolveHouse.indices`가 순수 기하로 옳은지. 탐색이 이 값을 쓰므로 여기서 고정한다.
    @Test func solveHouseIndicesCoverTheirUnit() {
        #expect(SolveHouse.row(2).indices == Array(18..<27))
        #expect(SolveHouse.column(3).indices == (0..<9).map { $0 * 9 + 3 })
        // box 4 = 가운데 박스(4~6행 × 4~6열, 0-based 3~5)
        #expect(SolveHouse.box(4).indices == [30, 31, 32, 39, 40, 41, 48, 49, 50])
        // 27개 house가 각 칸을 정확히 3번 덮는다.
        var coverage = Array(repeating: 0, count: 81)
        for house in SolveHouse.ordered {
            for index in house.indices { coverage[index] += 1 }
        }
        #expect(coverage.allSatisfy { $0 == 3 })
        #expect(SolveHouse.ordered.count == 27)
    }

    // MARK: - Naked Pair → Naked Single 진행 테스트 (누적 SolvingState)

    @Test func nakedPairEliminationDoesNotAutoPlaceThenNakedSingle() throws {
        // 실제 생성 퍼즐 풀이 도중의 유효한 스냅샷이다. DifficultyAnalysis.steps는
        // 한 private SolvingState에서 후보 제거를 누적한 순서이므로, 첫 Naked Pair가
        // 값을 자동 배치하지 않고 바로 다음 단계에서 Naked Single을 만든다는 것을 검증한다.
        let board = makeBoard(
            "100300728002701069700200015001600804500400103040017652217000546090576231635124987"
        )
        let analysis = try Solver.analyzeDifficulty(board: board)

        #expect(analysis.steps.count >= 2)
        let first = analysis.steps[0]
        let second = analysis.steps[1]

        #expect(first.technique == .nakedPair)
        #expect(first.placements.isEmpty)
        #expect(!first.eliminations.isEmpty)
        #expect(first.focusValues == [8, 9])

        #expect(second.technique == .nakedSingle)
        #expect(second.placements.count == 1)
        #expect(second.placements.first?.position == CellPosition(row: 4, column: 5))
        #expect(second.placements.first?.value == 2)
    }

    // MARK: - X-Wing 테스트

    @Test func xWingDetectedWithFourPatternCells() throws {
        // 실제 생성 퍼즐(hard, seed=5)의 풀이 도중 스냅샷 보드에서
        // 첫 논리 step이 X-Wing으로 탐지된다.
        // 근거 셀 정확히 4개, focus 값, 모든 제거 위치를 검증한다.
        let board = makeBoard(
            "200039675000060492690702831406020000102980006930600120000090260520306010069210503"
        )
        let step = try Solver.nextLogicalStep(board: board)

        #expect(step?.technique == .xWing)
        // 근거 셀은 정확히 4개 (두 행/열의 교차 4점)
        #expect(step?.patternCells.count == 4)
        #expect(
            step?.patternCells == [
                CellPosition(row: 4, column: 5),
                CellPosition(row: 4, column: 7),
                CellPosition(row: 8, column: 5),
                CellPosition(row: 8, column: 7),
            ])
        // focus 값은 단일 숫자 4
        #expect(step?.focusValues == [4])
        // X-Wing은 배치가 아닌 제거만 수행
        #expect(step?.placements.isEmpty == true)
        // 모든 제거 위치와 값 검증 (row-major 정렬)
        #expect(
            step?.eliminations == [
                CandidateElimination(position: CellPosition(row: 5, column: 5), values: [4]),
                CandidateElimination(position: CellPosition(row: 6, column: 5), values: [4]),
            ])
    }

    /// 이미 적용한 X-Wing 제거를 넘기면 같은 step을 반복하지 않고 다음 기법을 찾는다.
    @Test func nextLogicalStepWithAppliedEliminationsAdvancesPastXWing() throws {
        let board = makeBoard(
            "200039675000060492690702831406020000102980006930600120000090260520306010069210503"
        )
        var extras = Array(repeating: Set<Int>(), count: 81)
        extras[50] = [4]
        extras[59] = [4]

        let step = try #require(try Solver.nextLogicalStep(board: board, extraEliminations: extras))
        #expect(
            !step.eliminations.contains { elimination in
                (elimination.position.index == 50 || elimination.position.index == 59)
                    && elimination.values.contains(4)
            })
    }

    // MARK: - Swordfish 테스트

    @Test func swordfishDetectedWithSixPatternCells() throws {
        // 실제 생성 퍼즐(hard, seed=90)의 풀이 도중 스냅샷 보드에서
        // 첫 논리 step이 Swordfish로 탐지된다.
        //
        // Swordfish는 X-Wing의 3행/3열 일반화다. 값 7의 후보가 3개 행(1, 4, 6)에
        // 정확히 3개 열(4, 7, 8)로 덮이므로, 그 3개 열의 나머지 셀에서 7을 제거한다.
        // X-Wing과 달리 각 행의 후보가 2개 또는 3개일 수 있어 근거 셀은 4개가 아니다.
        //
        // 이 테스트는 탐지 정확성을 생성 수율과 분리해 고정한다.
        // 잘못된 제거는 유일해 판정 자체를 틀리게 만들므로 제거 목록 전체를 검증한다.
        let board = makeBoard(
            "086120050149605802052900100461752008593846200827319645635201480278403500914500020"
        )
        let step = try Solver.nextLogicalStep(board: board)

        #expect(step?.technique == .swordfish)
        #expect(step?.focusValues == [7])
        // Swordfish는 배치가 아닌 제거만 수행
        #expect(step?.placements.isEmpty == true)
        // 근거 셀: 3개 행 × 해당 행의 후보 열 (row-major 정렬)
        #expect(
            step?.patternCells == [
                CellPosition(row: 1, column: 4),
                CellPosition(row: 1, column: 7),
                CellPosition(row: 4, column: 7),
                CellPosition(row: 4, column: 8),
                CellPosition(row: 6, column: 4),
                CellPosition(row: 6, column: 8),
            ])
        // 덮인 3개 열(4, 7, 8)에서 근거 행(1, 4, 6)을 제외한 모든 7 후보 제거
        #expect(
            step?.eliminations == [
                CandidateElimination(position: CellPosition(row: 0, column: 8), values: [7]),
                CandidateElimination(position: CellPosition(row: 2, column: 4), values: [7]),
                CandidateElimination(position: CellPosition(row: 2, column: 7), values: [7]),
                CandidateElimination(position: CellPosition(row: 2, column: 8), values: [7]),
                CandidateElimination(position: CellPosition(row: 8, column: 4), values: [7]),
                CandidateElimination(position: CellPosition(row: 8, column: 8), values: [7]),
            ])
    }

    // MARK: - 충돌 보드에서 nextLogicalStep 거부 테스트

    @Test func nextLogicalStepRejectsConflictingBoard() throws {
        // 같은 행에 5가 중복된 모순 보드는 논리 단계를 산출하지 않아야 한다(nil).
        // solve/countSolutions/analyzeDifficulty와 동일한 사전 유효성 정책을 공유한다.
        var cells = Array(repeating: Cell(), count: 81)
        cells[0] = Cell(value: 5, isGiven: true)
        cells[1] = Cell(value: 5, isGiven: true)
        let board = Board(cells: cells)
        #expect(try Solver.nextLogicalStep(board: board) == nil)
    }

    // MARK: - Placement Peer 갱신 테스트

    @Test func placementPeerUpdateInSolvingState() throws {
        // SolvingState 내부 테스트: placement 적용 후 peer에서 비트 제거 확인
        // 직접 SolvingState에 접근할 수 없으므로 nextLogicalStep 반복 호출로 간접 확인
        // 빈 보드에서 solve → 유효한 완성 보드
        let (result, solution) = try Solver.solve(board: Board.empty())
        #expect(result == .solved)
        #expect(solution != nil)

        // 완성 보드에서 한 셀을 비우면 → naked single로 원래 값 복원
        if var sol = solution {
            let originalValue = sol[4, 4].value!
            sol[4, 4] = Cell(value: nil, isGiven: false)
            let step = try Solver.nextLogicalStep(board: sol)
            #expect(step?.technique == .nakedSingle)
            #expect(step?.placements.first?.value == originalValue)
        }
    }

    // MARK: - Contradiction Rollback 테스트

    @Test func contradictionRollback() throws {
        // analyzeDifficulty가 모순 보드에서 unsolvable을 반환하는지 확인
        var cells = Array(repeating: Cell(), count: 81)
        // 같은 열에 1 중복 배치 → 사전 유효성 검사에서 unsolvable 판정
        cells[0] = Cell(value: 1, isGiven: true)
        cells[9] = Cell(value: 1, isGiven: true)  // 같은 열에 1 중복
        let board = Board(cells: cells)

        let analysis = try Solver.analyzeDifficulty(board: board)
        #expect(analysis.outcome == .unsolvable)
    }

    // MARK: - DifficultyAnalysisOutcome computed property

    @Test func requiresGuessingOnlyForBacktracking() {
        #expect(DifficultyAnalysisOutcome.solvedLogically.requiresGuessing == false)
        #expect(DifficultyAnalysisOutcome.solvedUsingBacktracking.requiresGuessing == true)
        #expect(DifficultyAnalysisOutcome.unsolvable.requiresGuessing == false)
        #expect(DifficultyAnalysisOutcome.searchExhausted.requiresGuessing == false)
    }

    // MARK: - SolveTechnique 순서 테스트

    @Test func techniqueOrdering() {
        #expect(SolveTechnique.nakedSingle < SolveTechnique.hiddenSingle)
        #expect(SolveTechnique.hiddenSingle < SolveTechnique.nakedPair)
        #expect(SolveTechnique.nakedPair < SolveTechnique.hiddenPair)
        #expect(SolveTechnique.hiddenPair < SolveTechnique.pointingPair)
        #expect(SolveTechnique.pointingPair < SolveTechnique.boxLineReduction)
        #expect(SolveTechnique.boxLineReduction < SolveTechnique.xWing)
        #expect(SolveTechnique.xWing < SolveTechnique.swordfish)
    }

    // MARK: - CellPosition Comparable

    @Test func cellPositionSorting() {
        let positions = [
            CellPosition(row: 8, column: 0),
            CellPosition(row: 0, column: 5),
            CellPosition(row: 0, column: 2),
            CellPosition(row: 3, column: 3),
        ]
        let sorted = positions.sorted()
        #expect(
            sorted == [
                CellPosition(row: 0, column: 2),
                CellPosition(row: 0, column: 5),
                CellPosition(row: 3, column: 3),
                CellPosition(row: 8, column: 0),
            ])
    }
}
