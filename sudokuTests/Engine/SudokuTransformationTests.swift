// SudokuTransformationTests.swift
// sudokuTests
//
// SudokuTransformation 값 타입 테스트. 6-3a 요구: 변환 불변성은 체크인된 고정 보드
// fixture로 검증하고 Hard/Normal 실제 생성을 하지 않는다.

import Testing

@testable import sudoku

struct SudokuTransformationTests {

    // MARK: - 픽스처

    /// 좌표 방향(행 vs 열)을 구분할 수 있는 비대칭 완성 보드.
    /// 각 셀 값은 (row, column)에서 결정적으로 파생되며 대칭이 아니다 —
    /// transpose 여부를 값만 보고 판별할 수 있어야 한다.
    private func asymmetricFilledBoard() -> Board {
        let values = (0..<81).map { index -> Int in
            let (row, column) = (index / 9, index % 9)
            return ((row * 3 + row / 3 + column) % 9) + 1
        }
        return Board(cells: values.map { Cell(value: $0, isGiven: true) })
    }

    /// given 여부가 섞인 puzzle 보드(일부 칸은 nil). isGiven 보존을 검증하는 데 쓴다.
    private func puzzleWithMixedGiven() -> Board {
        var cells = asymmetricFilledBoard().cells
        // 몇 개 칸을 빈 칸(비-given)으로 만든다.
        for index in [0, 5, 13, 40, 61, 80] {
            cells[index] = Cell(value: nil, isGiven: false)
        }
        // 나머지는 given으로 마킹한다.
        for index in 0..<81 where cells[index].value != nil {
            cells[index] = Cell(value: cells[index].value, isGiven: true)
        }
        return Board(cells: cells)
    }

    // MARK: - identity

    @Test func identityLeavesFilledBoardUnchanged() {
        let board = asymmetricFilledBoard()
        let result = SudokuTransformation.identity.apply(to: board)
        #expect(result == board)
    }

    @Test func identityLeavesMixedGivenBoardUnchanged() {
        let board = puzzleWithMixedGiven()
        let result = SudokuTransformation.identity.apply(to: board)
        #expect(result == board)
    }

    @Test func identityHasNoTransposeAndAllIdentityPermutations() {
        let identity = SudokuTransformation.identity
        #expect(identity.transpose == false)
        #expect(identity.digitMapping == Array(1...9))
        #expect(identity.bandRowOrders == [[0, 1, 2], [0, 1, 2], [0, 1, 2]])
        #expect(identity.stackColumnOrders == [[0, 1, 2], [0, 1, 2], [0, 1, 2]])
        #expect(identity.bandOrder == [0, 1, 2])
        #expect(identity.stackOrder == [0, 1, 2])
    }

    // MARK: - transpose 표현 (양방향)

    /// transpose=false 계획(다른 모든 요소는 항등)은 보드를 그대로 반환해야 한다.
    /// 첫 라운드 구현은 항상 전치했으므로 이 케이스를 표현할 수 없었다.
    @Test func nonTransposedPlanWithIdentityPermutationsLeavesBoardUnchanged() {
        let plan = SudokuTransformation(
            digitMapping: Array(1...9),
            bandRowOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
            stackColumnOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
            bandOrder: [0, 1, 2],
            stackOrder: [0, 1, 2],
            transpose: false
        )
        let board = asymmetricFilledBoard()
        #expect(plan.apply(to: board) == board)
    }

    /// transpose=true 계획(다른 모든 요소는 항등)은 행/열을 교환해야 한다.
    @Test func transposedPlanWithIdentityPermutationsSwapsRowsAndColumns() {
        let plan = SudokuTransformation(
            digitMapping: Array(1...9),
            bandRowOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
            stackColumnOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
            bandOrder: [0, 1, 2],
            stackOrder: [0, 1, 2],
            transpose: true
        )
        let board = asymmetricFilledBoard()
        let result = plan.apply(to: board)

        for row in 0..<9 {
            for column in 0..<9 {
                #expect(result[row, column].value == board[column, row].value)
            }
        }
        // 비대칭 fixture이므로 전치 결과는 원본과 달라야 한다(방향이 실제로 바뀌었음을 확인).
        #expect(result != board)
    }

    // MARK: - 숫자 치환

    @Test func digitMappingRelabelsEveryValue() {
        // 1↔9, 2↔8 ... 를 교환하는 순열(자기 역원). mapping[v-1] = 새 값.
        let mapping = [9, 8, 7, 6, 5, 4, 3, 2, 1]
        let plan = SudokuTransformation(
            digitMapping: mapping,
            bandRowOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
            stackColumnOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
            bandOrder: [0, 1, 2],
            stackOrder: [0, 1, 2],
            transpose: false
        )
        let board = asymmetricFilledBoard()
        let result = plan.apply(to: board)

        for index in 0..<81 {
            let original = board.cells[index].value!
            #expect(result.cells[index].value == mapping[original - 1])
        }
    }

    // MARK: - 밴드 내 행 교환 / 스택 내 열 교환

    @Test func bandRowOrderPermutesRowsOnlyWithinItsBand() {
        // 밴드 0(행 0~2) 내부만 역순으로 섞고 나머지 밴드는 항등.
        let plan = SudokuTransformation(
            digitMapping: Array(1...9),
            bandRowOrders: [[2, 1, 0], [0, 1, 2], [0, 1, 2]],
            stackColumnOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
            bandOrder: [0, 1, 2],
            stackOrder: [0, 1, 2],
            transpose: false
        )
        let board = asymmetricFilledBoard()
        let result = plan.apply(to: board)

        // 새 행 0 == 원본 행 2, 새 행 2 == 원본 행 0, 새 행 1 == 원본 행 1(가운데는 불변)
        for column in 0..<9 {
            #expect(result[0, column].value == board[2, column].value)
            #expect(result[1, column].value == board[1, column].value)
            #expect(result[2, column].value == board[0, column].value)
        }
        // 밴드 1, 2는 항등이어야 한다.
        for row in 3..<9 {
            for column in 0..<9 {
                #expect(result[row, column].value == board[row, column].value)
            }
        }
    }

    @Test func stackColumnOrderPermutesColumnsOnlyWithinItsStack() {
        let plan = SudokuTransformation(
            digitMapping: Array(1...9),
            bandRowOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
            stackColumnOrders: [[2, 1, 0], [0, 1, 2], [0, 1, 2]],
            bandOrder: [0, 1, 2],
            stackOrder: [0, 1, 2],
            transpose: false
        )
        let board = asymmetricFilledBoard()
        let result = plan.apply(to: board)

        for row in 0..<9 {
            #expect(result[row, 0].value == board[row, 2].value)
            #expect(result[row, 1].value == board[row, 1].value)
            #expect(result[row, 2].value == board[row, 0].value)
        }
        for row in 0..<9 {
            for column in 3..<9 {
                #expect(result[row, column].value == board[row, column].value)
            }
        }
    }

    // MARK: - 밴드 순서 / 스택 순서 교환

    @Test func bandOrderReordersEntireThreeRowBands() {
        // 밴드 순서를 [2, 0, 1]로 바꾼다 → 새 밴드0=원본 밴드2, 새 밴드1=원본 밴드0, 새 밴드2=원본 밴드1.
        let plan = SudokuTransformation(
            digitMapping: Array(1...9),
            bandRowOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
            stackColumnOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
            bandOrder: [2, 0, 1],
            stackOrder: [0, 1, 2],
            transpose: false
        )
        let board = asymmetricFilledBoard()
        let result = plan.apply(to: board)

        for r in 0..<3 {
            for column in 0..<9 {
                #expect(result[r, column].value == board[6 + r, column].value)
                #expect(result[3 + r, column].value == board[r, column].value)
                #expect(result[6 + r, column].value == board[3 + r, column].value)
            }
        }
    }

    @Test func stackOrderReordersEntireThreeColumnStacks() {
        let plan = SudokuTransformation(
            digitMapping: Array(1...9),
            bandRowOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
            stackColumnOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
            bandOrder: [0, 1, 2],
            stackOrder: [2, 0, 1],
            transpose: false
        )
        let board = asymmetricFilledBoard()
        let result = plan.apply(to: board)

        for c in 0..<3 {
            for row in 0..<9 {
                #expect(result[row, c].value == board[row, 6 + c].value)
                #expect(result[row, 3 + c].value == board[row, c].value)
                #expect(result[row, 6 + c].value == board[row, 3 + c].value)
            }
        }
    }

    // MARK: - puzzle/solution 대응 + isGiven 보존

    @Test func samePlanAppliedToPuzzleAndSolutionPreservesCorrespondence() {
        // solution(완전히 채워짐)과 puzzle(그 solution의 부분집합, given 마킹)에
        // 동일 계획을 적용하면 puzzle의 given 칸 값이 solution과 계속 일치해야 한다.
        let solution = asymmetricFilledBoard()
        var puzzleCells = solution.cells
        let emptied: Set<Int> = [0, 5, 13, 40, 61, 80]
        for index in emptied {
            puzzleCells[index] = Cell(value: nil, isGiven: false)
        }
        for index in 0..<81 where !emptied.contains(index) {
            puzzleCells[index] = Cell(value: puzzleCells[index].value, isGiven: true)
        }
        let puzzle = Board(cells: puzzleCells)

        var rng = SeededRandomNumberGenerator(seed: 7)
        let plan = SudokuTransformation.random(rng: &rng)

        let transformedSolution = plan.apply(to: solution)
        let transformedPuzzle = plan.apply(to: puzzle)

        for index in 0..<81 {
            if let puzzleValue = transformedPuzzle.cells[index].value {
                #expect(puzzleValue == transformedSolution.cells[index].value)
            }
        }
    }

    @Test func applyPreservesIsGivenFlagPerCell() {
        let puzzle = puzzleWithMixedGiven()
        var rng = SeededRandomNumberGenerator(seed: 11)
        let plan = SudokuTransformation.random(rng: &rng)
        let result = plan.apply(to: puzzle)

        // given 칸 개수가 보존된다(변환은 순열/전치이므로 given 칸 자체가 이동할 뿐 개수는 불변).
        let originalGivenCount = puzzle.cells.filter(\.isGiven).count
        let resultGivenCount = result.cells.filter(\.isGiven).count
        #expect(originalGivenCount == resultGivenCount)

        // 빈 칸(비-given, value=nil)의 개수도 보존된다.
        let originalEmptyCount = puzzle.cells.filter { $0.value == nil }.count
        let resultEmptyCount = result.cells.filter { $0.value == nil }.count
        #expect(originalEmptyCount == resultEmptyCount)
    }

    // MARK: - legacy 결정성 계약

    /// legacy(rng:)는 항상 transpose=true를 지정한다(기존 파이프라인이 조건 없이 전치했으므로).
    @Test func legacyPlanAlwaysTransposes() {
        var rng = SeededRandomNumberGenerator(seed: 1)
        let plan = SudokuTransformation.legacy(rng: &rng)
        #expect(plan.transpose == true)
    }

    /// legacy(rng:)는 매번 9회의 shuffle을 소비한다(숫자 1 + 밴드 내부 행 3 + 스택 내부 열 3 +
    /// 밴드 순서 1 + 스택 순서 1). Agent B 리뷰 반영: 이전 테스트는 새 구현을 같은 seed로 두 번
    /// 호출해 서로 비교했을 뿐이라 호출 수·순서·입력 배열이 달라져도 통과했다. 아래 golden 값은
    /// 패치 이전 `PuzzleGenerator`(git 커밋 `f4176ec`의 `applyTransformations` 6단계, 숫자 치환→
    /// 밴드 내 행 교환→스택 내 열 교환→밴드 교환→스택 교환→무조건 전치)를 seed=555로 직접 실행해
    /// 얻은 실제 결과다. 두 구현을 나란히 실행해 보드·다음 RNG draw가 정확히 일치함을 확인했다
    /// (검증 스크립트는 임시 파일로 실행 후 삭제했으며 저장소에는 golden 값만 남긴다).
    @Test func legacyPlanMatchesPrePatchImplementationGoldenValues() {
        var rng = SeededRandomNumberGenerator(seed: 555)
        let plan = SudokuTransformation.legacy(rng: &rng)

        #expect(plan.transpose == true)
        #expect(plan.digitMapping == [9, 8, 6, 2, 1, 3, 7, 5, 4])
        #expect(plan.bandRowOrders == [[1, 2, 0], [1, 2, 0], [0, 2, 1]])
        #expect(plan.stackColumnOrders == [[1, 0, 2], [2, 0, 1], [2, 1, 0]])
        #expect(plan.bandOrder == [1, 2, 0])
        #expect(plan.stackOrder == [1, 2, 0])

        // legacy(rng:)가 정확히 9회의 shuffle을 소비했는지: 소비 이후 다음 draw가
        // 패치 이전 구현으로 같은 seed에서 같은 지점까지 소비한 뒤의 다음 draw와 일치해야 한다.
        #expect(rng.next() == 2439842756249410847)

        // 변환 적용 결과도 패치 이전 구현과 정확히 같은 보드를 내는지 확인한다.
        let board = asymmetricFilledBoard()
        let result = plan.apply(to: board)
        let expectedValues = [
            9, 2, 7, 5, 1, 8, 4, 6, 3,
            5, 8, 1, 3, 6, 4, 7, 9, 2,
            4, 6, 3, 7, 2, 9, 5, 8, 1,
            2, 7, 9, 8, 5, 1, 6, 3, 4,
            6, 3, 4, 9, 7, 2, 8, 1, 5,
            8, 1, 5, 4, 3, 6, 9, 2, 7,
            3, 4, 6, 2, 9, 7, 1, 5, 8,
            1, 5, 8, 6, 4, 3, 2, 7, 9,
            7, 9, 2, 1, 8, 5, 3, 4, 6,
        ]
        #expect(result.cells.map { $0.value! } == expectedValues)
    }

    // MARK: - 체크인된 고정 Hard/Normal fixture로 변환 불변성 검증

    // 아래 두 fixture는 PuzzleGenerator.generate(difficulty:rng:)를 seed=0(normal)·seed=9(hard)로
    // 한 번 실행해 얻은 실제 산출물을 그대로 체크인한 값이다(추출 스크립트는 임시 파일로 실행 후
    // 삭제했다 — legacyPlanMatchesPrePatchImplementationGoldenValues의 golden 값 추출과 같은 방식).
    // 이 테스트 스위트는 PuzzleGenerator를 호출하지 않는다 — 브리프가 금지한 "Hard/Normal 실제
    // 생성"은 테스트 실행 시점의 러타임 생성을 뜻하고, 체크인된 리터럴 값으로 Board를 직접
    // 구성하는 것은 그 금지에 해당하지 않는다.
    //
    // 목적: identity가 아닌 임의 변환(전치/비전치, 숫자 재라벨, 행/열 교환, 밴드/스택 순서)이
    // puzzle-solution 대응, SolutionCount.one, DifficultyAnalysis(difficulty/outcome/
    // highestTechnique/requiresGuessing)를 보존하는지 확인한다. asymmetricFilledBoard 같은
    // 합성 fixture는 대응 관계는 검증하지만 "실제 생성기가 만든 난이도 경계"를 대표하지
    // 않는다 — highestTechnique이 nakedPair(normal)·xWing(hard)인 실제 퍼즐에서 변환 후에도
    // 같은 기법 경계가 유지되는지가 이 테스트의 고유한 커버리지다.

    /// seed=0으로 생성된 normal 퍼즐의 고정 값. highestTechnique=nakedPair, requiresGuessing=false.
    private func fixedNormalPuzzleValues() -> [Int?] {
        Array("020000009005470000000030000200600004980000305000000007040098503600301000800060010")
            .map { $0 == "0" ? nil : Int(String($0)) }
    }

    private func fixedNormalSolutionValues() -> [Int] {
        Array("328156749195472836467839251273685194986714325514923687741298563652341978839567412")
            .compactMap { Int(String($0)) }
    }

    /// seed=9로 생성된 hard 퍼즐의 고정 값. highestTechnique=xWing, requiresGuessing=false.
    private func fixedHardPuzzleValues() -> [Int?] {
        [
            nil, 7, 3, nil, 5, 4, nil, nil, nil,
            nil, 4, nil, nil, nil, nil, nil, nil, nil,
            nil, 8, nil, 3, nil, nil, nil, 5, 7,
            nil, 6, nil, 7, nil, nil, nil, nil, 1,
            nil, nil, nil, nil, 4, nil, 9, 8, nil,
            nil, nil, nil, nil, nil, 1, nil, nil, 3,
            2, nil, 7, nil, 3, nil, 1, 6, nil,
            nil, nil, nil, nil, 6, 2, nil, nil, nil,
            nil, 5, nil, 8, nil, 7, 3, nil, nil,
        ]
    }

    private func fixedHardSolutionValues() -> [Int] {
        [
            6, 7, 3, 2, 5, 4, 8, 1, 9,
            5, 4, 1, 9, 7, 8, 2, 3, 6,
            9, 8, 2, 3, 1, 6, 4, 5, 7,
            3, 6, 8, 7, 2, 9, 5, 4, 1,
            7, 1, 5, 6, 4, 3, 9, 8, 2,
            4, 2, 9, 5, 8, 1, 6, 7, 3,
            2, 9, 7, 4, 3, 5, 1, 6, 8,
            8, 3, 4, 1, 6, 2, 7, 9, 5,
            1, 5, 6, 8, 9, 7, 3, 2, 4,
        ]
    }

    private func fixedPuzzleBoard(values: [Int?]) -> Board {
        Board(cells: values.map { Cell(value: $0, isGiven: $0 != nil) })
    }

    private func fixedSolutionBoard(values: [Int]) -> Board {
        Board(cells: values.map { Cell(value: $0, isGiven: false) })
    }

    /// 대표 변환 계획 6종: 각 6단계 중 하나만 비항등으로 바꿔 그 단계 하나의 효과를
    /// 독립적으로 검증한다(비전치·전치·숫자·행/열·밴드/스택 순서).
    private func representativePlans() -> [(name: String, plan: SudokuTransformation)] {
        [
            ("identity", .identity),
            (
                "transposeOnly",
                SudokuTransformation(
                    digitMapping: Array(1...9),
                    bandRowOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
                    stackColumnOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
                    bandOrder: [0, 1, 2],
                    stackOrder: [0, 1, 2],
                    transpose: true
                )
            ),
            (
                "digitRelabelOnly",
                SudokuTransformation(
                    digitMapping: [9, 8, 7, 6, 5, 4, 3, 2, 1],
                    bandRowOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
                    stackColumnOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
                    bandOrder: [0, 1, 2],
                    stackOrder: [0, 1, 2],
                    transpose: false
                )
            ),
            (
                "rowAndColumnSwapOnly",
                SudokuTransformation(
                    digitMapping: Array(1...9),
                    bandRowOrders: [[2, 1, 0], [1, 0, 2], [0, 2, 1]],
                    stackColumnOrders: [[1, 0, 2], [0, 2, 1], [2, 1, 0]],
                    bandOrder: [0, 1, 2],
                    stackOrder: [0, 1, 2],
                    transpose: false
                )
            ),
            (
                "bandAndStackOrderOnly",
                SudokuTransformation(
                    digitMapping: Array(1...9),
                    bandRowOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
                    stackColumnOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
                    bandOrder: [2, 0, 1],
                    stackOrder: [1, 2, 0],
                    transpose: false
                )
            ),
            (
                "combinedTransposeAndDigitAndOrders",
                SudokuTransformation(
                    digitMapping: [9, 1, 8, 2, 7, 3, 6, 4, 5],
                    bandRowOrders: [[1, 2, 0], [2, 0, 1], [0, 2, 1]],
                    stackColumnOrders: [[2, 0, 1], [1, 2, 0], [0, 1, 2]],
                    bandOrder: [1, 0, 2],
                    stackOrder: [2, 1, 0],
                    transpose: true
                )
            ),
        ]
    }

    /// 픽스처 하나(퍼즐/정답/기대 분석)에 대표 변환 6종을 모두 적용해, 각 변환이
    /// puzzle-solution 대응·SolutionCount.one·DifficultyAnalysis(difficulty/outcome/
    /// highestTechnique/requiresGuessing)를 보존하는지 검증한다.
    private func assertTransformationPreservesFixture(
        puzzleValues: [Int?],
        solutionValues: [Int],
        expectedDifficulty: Difficulty,
        expectedHighestTechnique: SolveTechnique?,
        fixtureName: String
    ) throws {
        let puzzle = fixedPuzzleBoard(values: puzzleValues)
        let solution = fixedSolutionBoard(values: solutionValues)

        // 변환 전 픽스처 자체가 주장하는 분석과 일치하는지 먼저 고정한다(회귀의 기준선).
        let baselineAnalysis = try Solver.analyzeDifficulty(board: puzzle)
        #expect(baselineAnalysis.difficulty == expectedDifficulty, "\(fixtureName) 기준선 difficulty")
        #expect(baselineAnalysis.outcome == .solvedLogically, "\(fixtureName) 기준선 outcome")
        #expect(baselineAnalysis.highestTechnique == expectedHighestTechnique, "\(fixtureName) 기준선 highestTechnique")
        #expect(baselineAnalysis.requiresGuessing == false, "\(fixtureName) 기준선 requiresGuessing")
        #expect(try Solver.countSolutions(board: puzzle, upTo: 2) == .one, "\(fixtureName) 기준선 SolutionCount")

        for (name, plan) in representativePlans() {
            let transformedPuzzle = plan.apply(to: puzzle)
            let transformedSolution = plan.apply(to: solution)

            // puzzle-solution 대응: given 칸의 값이 변환된 solution과 계속 일치해야 한다.
            for index in 0..<81 {
                if let puzzleValue = transformedPuzzle.cells[index].value {
                    #expect(
                        puzzleValue == transformedSolution.cells[index].value,
                        "\(fixtureName)/\(name): 인덱스 \(index)에서 puzzle-solution 대응이 깨짐")
                }
            }
            #expect(
                transformedPuzzle.cells.filter(\.isGiven).count == puzzle.cells.filter(\.isGiven).count,
                "\(fixtureName)/\(name): given 칸 개수가 보존되지 않음")

            // 변환된 퍼즐도 유일해여야 한다(동형 변환은 해의 개수를 보존한다).
            let transformedCount = try Solver.countSolutions(board: transformedPuzzle, upTo: 2)
            #expect(transformedCount == .one, "\(fixtureName)/\(name): SolutionCount.one이 보존되지 않음")

            // 승인된 6-3 변환 불변성 계약을 검증한다: difficulty·outcome·
            // highestTechnique·requiresGuessing과 유일해가 보존돼야 한다.
            // techniqueCounts/totalSteps는 같은 난이도 기법의 동등한 deduction 중 어떤 것을
            // 먼저 적용했는지에 따라 달라지는 실행 trace이며 제품 난이도 계약이 아니다.
            // 예를 들어 전치가 동시에 가능한 row/column naked pair의 적용 순서를 바꾸면,
            // 뒤 pair가 single 연쇄에 흡수되어 count는 달라도 아래 제품 의미는 동일하다.
            let transformedAnalysis = try Solver.analyzeDifficulty(board: transformedPuzzle)
            #expect(
                transformedAnalysis.difficulty == baselineAnalysis.difficulty,
                "\(fixtureName)/\(name): difficulty가 보존되지 않음")
            #expect(
                transformedAnalysis.outcome == baselineAnalysis.outcome,
                "\(fixtureName)/\(name): outcome이 보존되지 않음")
            #expect(
                transformedAnalysis.highestTechnique == baselineAnalysis.highestTechnique,
                "\(fixtureName)/\(name): highestTechnique이 보존되지 않음(순서 의존적 tie-break 결함 가능성)")
            #expect(
                transformedAnalysis.requiresGuessing == baselineAnalysis.requiresGuessing,
                "\(fixtureName)/\(name): requiresGuessing이 보존되지 않음")
        }
    }

    @Test func representativeTransformationsPreserveFixedNormalFixture() throws {
        try assertTransformationPreservesFixture(
            puzzleValues: fixedNormalPuzzleValues(),
            solutionValues: fixedNormalSolutionValues(),
            expectedDifficulty: .normal,
            expectedHighestTechnique: .nakedPair,
            fixtureName: "normal(seed=0)"
        )
    }

    @Test func representativeTransformationsPreserveFixedHardFixture() throws {
        try assertTransformationPreservesFixture(
            puzzleValues: fixedHardPuzzleValues(),
            solutionValues: fixedHardSolutionValues(),
            expectedDifficulty: .hard,
            expectedHighestTechnique: .xWing,
            fixtureName: "hard(seed=9)"
        )
    }
}
