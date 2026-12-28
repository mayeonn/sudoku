// HintEngineTests.swift
// sudokuTests
//
// 힌트 결정 로직: 논리 단계 제시, 후보 제거 기법, fallback(정답 공개), unavailable, 결정성.

import Testing

@testable import sudoku

struct HintEngineTests {

    // MARK: - 헬퍼

    /// 유효한 완성 보드(라틴 방진 기반). GameViewModelTests의 fixture와 같은 규칙이다.
    private func solvedValues() -> [Int] {
        (0..<81).map { index in
            let row = index / 9
            let column = index % 9
            return ((row * 3 + row / 3 + column) % 9) + 1
        }
    }

    /// "0"=빈칸. 81자 문자열에서 Board를 만든다.
    private func makeBoard(_ str: String) -> Board {
        let chars = Array(str)
        precondition(chars.count == 81)
        return Board(cells: chars.map { ch in
            ch == "0" ? Cell(value: nil, isGiven: false) : Cell(value: Int(String(ch))!, isGiven: true)
        })
    }

    // MARK: - 논리 단계

    @Test func placementTechniqueIsOfferedForSolvableBoard() {
        let solution = solvedValues()
        var values: [Int?] = solution.map { Optional($0) }
        values[40] = nil
        let isGiven = values.map { $0 != nil }

        let resolution = HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)

        guard case .logical(let step) = resolution else {
            Issue.record("논리 단계를 기대했지만 \(resolution)")
            return
        }
        #expect(step.technique == .nakedSingle)
        #expect(step.isPlacement)
        #expect(step.placements == [HintPlacement(index: 40, value: solution[40])])
        #expect(step.eliminations.isEmpty)
        #expect(resolution.highlightIndices == [40])
    }

    @Test func eliminationTechniqueKeepsPlacementsEmptyAndHighlightsEvidenceAndTargets() throws {
        // SolverTests의 X-Wing fixture. 첫 논리 단계가 후보 제거만 하는 기법이다.
        let board = makeBoard(
            "200039675000060492690702831406020000102980006930600120000090260520306010069210503"
        )
        let (result, solvedBoard) = Solver.solve(board: board)
        #expect(result == .solved)
        let solution = try #require(solvedBoard).cells.map { $0.value! }
        let values = board.cells.map(\.value)
        let isGiven = board.cells.map { $0.value != nil }

        let resolution = HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)

        guard case .logical(let step) = resolution else {
            Issue.record("논리 단계를 기대했지만 \(resolution)")
            return
        }
        #expect(step.technique == .xWing)
        #expect(!step.isPlacement)
        #expect(step.placements.isEmpty)
        #expect(step.focusValues == [4])
        // flat index로 변환된다: (5,5)=50, (6,5)=59
        #expect(step.eliminations == [
            HintElimination(index: 50, values: [4]),
            HintElimination(index: 59, values: [4])
        ])
        #expect(step.evidenceIndices == [41, 43, 77, 79])
        // 강조는 근거 셀 + 제거 대상 셀을 모두 포함한다.
        #expect(resolution.highlightIndices == [41, 43, 77, 79, 50, 59])
    }

    // MARK: - fallback: 정답 한 칸 공개

    @Test func wrongPlacedValueDowngradesToReveal() {
        let solution = solvedValues()
        var values: [Int?] = solution.map { Optional($0) }
        values[40] = nil
        values[41] = nil
        let isGiven = values.map { $0 != nil }
        // 41번 칸에 정답이 아닌 값을 넣는다.
        values[41] = solution[41] == 9 ? 1 : solution[41] + 1

        let resolution = HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)

        guard case .reveal(let reveal) = resolution else {
            Issue.record("정답 공개를 기대했지만 \(resolution)")
            return
        }
        // 오답 위치(41)를 지목하지 않고, 빈 칸의 정답을 공개한다.
        #expect(reveal.index == 40)
        #expect(reveal.value == solution[40])
        #expect(resolution.highlightIndices == [40])
    }

    @Test func boardWithoutLogicalStepFallsBackToReveal() {
        // 완전히 빈 보드에서는 8개 기법 어느 것도 성립하지 않는다.
        let solution = solvedValues()
        let values = [Int?](repeating: nil, count: 81)
        let isGiven = [Bool](repeating: false, count: 81)

        let resolution = HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)

        // 후보 수가 모두 같으므로 최소 index로 결정된다(결정성).
        #expect(resolution == .reveal(HintReveal(index: 0, value: solution[0])))
    }

    @Test func revealAlwaysPicksAnEmptyCellWithTheCorrectValue() {
        let solution = solvedValues()
        var values: [Int?] = solution.map { Optional($0) }
        for index in [10, 25, 40, 63] { values[index] = nil }
        let isGiven = values.map { $0 != nil }
        // 오답을 하나 남겨 논리 경로를 막고 fallback을 강제한다.
        values[10] = solution[10] == 9 ? 1 : solution[10] + 1

        let resolution = HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)

        guard case .reveal(let reveal) = resolution else {
            Issue.record("정답 공개를 기대했지만 \(resolution)")
            return
        }
        #expect(values[reveal.index] == nil)
        #expect(reveal.value == solution[reveal.index])
    }

    /// 오답이 만든 "후보 0개" 빈 칸을 공개 대상으로 고르지 않는다.
    ///
    /// 재현: 40번 칸을 비우고 그 행 peer(36번)에 solution[40]과 같은 값을 오답으로 넣으면
    /// 40번의 후보에서 정답 비트가 지워져 후보 수가 0이 된다. "후보 수 최소"만 보면 이 칸이
    /// 항상 1등이 되지만, 공개해서 적용하면 같은 행에 같은 숫자가 두 개 보이게 되어
    /// 힌트가 규칙 위반을 만든 것처럼 읽힌다. 정답 값이 아직 후보인 칸(0번)을 골라야 한다.
    @Test func revealSkipsEmptyCellWhoseSolutionWasErasedByAWrongValue() {
        let solution = solvedValues()
        var values: [Int?] = solution.map { Optional($0) }
        values[0] = nil
        values[40] = nil
        let isGiven = values.map { $0 != nil }
        // 36번(40번과 같은 행·같은 열 0)에 solution[40]과 같은 값을 오답으로 놓는다.
        values[36] = solution[40]
        #expect(solution[36] != solution[40])

        let board = Board(cells: (0..<81).map { Cell(value: values[$0], isGiven: isGiven[$0]) })
        let candidates = CandidateGrid(board: board)
        // 전제 확인: 40번은 후보 0개, 0번은 후보가 남아 있다.
        #expect(CandidateGrid.count(of: candidates[40]) == 0)
        #expect(CandidateGrid.count(of: candidates[0]) > 0)

        let resolution = HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)

        #expect(resolution == .reveal(HintReveal(index: 0, value: solution[0])))
    }

    // MARK: - unavailable

    /// 공개할 수 있는 빈 칸이 하나도 없으면(남은 빈 칸의 정답 값이 오답 peer에 이미 놓여 있음)
    /// 아무것도 공개하지 않고 `unavailable`을 반환한다 — 미소모다.
    ///
    /// 폴백으로 그 칸을 공개하지 않는 이유: 적용하면 같은 행/열/박스에 같은 숫자가 두 개
    /// 놓이고, 즉시 오답 모드가 꺼진 판에서는 오답 칸이 표시조차 되지 않아
    /// "힌트가 표시 없이 규칙 위반을 만들고 무료 힌트를 소모했다"가 된다.
    /// unavailable은 회복 가능하다(오답을 지우면 힌트가 다시 동작한다).
    @Test func revealIsUnavailableWhenEverySolutionCandidateWasErasedByAWrongValue() {
        let solution = solvedValues()
        var values: [Int?] = solution.map { Optional($0) }
        values[40] = nil
        let isGiven = values.map { $0 != nil }
        // 유일한 빈 칸(40)의 같은 행 peer(36)에 solution[40]을 오답으로 놓는다.
        values[36] = solution[40]
        #expect(solution[36] != solution[40])

        let board = Board(cells: (0..<81).map { Cell(value: values[$0], isGiven: isGiven[$0]) })
        let candidates = CandidateGrid(board: board)
        // 전제 확인: 40번의 정답 후보가 지워져 후보가 하나도 남지 않았다.
        #expect(candidates[40] & CandidateGrid.bit(for: solution[40]) == 0)
        #expect(CandidateGrid.count(of: candidates[40]) == 0)

        #expect(HintEngine.resolve(values: values, isGiven: isGiven, solution: solution) == .unavailable)
    }

    @Test func filledBoardIsUnavailableSoNoHintIsConsumed() {
        let solution = solvedValues()
        let values: [Int?] = solution.map { Optional($0) }
        let isGiven = [Bool](repeating: false, count: 81)

        #expect(HintEngine.resolve(values: values, isGiven: isGiven, solution: solution) == .unavailable)
    }

    @Test func filledBoardWithWrongValueIsAlsoUnavailable() {
        let solution = solvedValues()
        var values: [Int?] = solution.map { Optional($0) }
        values[0] = solution[0] == 9 ? 1 : solution[0] + 1
        let isGiven = [Bool](repeating: false, count: 81)

        // 공개할 빈 칸이 없으면 오답이 있어도 보여줄 것이 없다.
        #expect(HintEngine.resolve(values: values, isGiven: isGiven, solution: solution) == .unavailable)
    }

    @Test func malformedInputIsUnavailable() {
        #expect(HintEngine.resolve(values: [], isGiven: [], solution: []) == .unavailable)
    }

    // MARK: - 결정성

    @Test func repeatedResolveReturnsSameResult() {
        let solution = solvedValues()
        var values: [Int?] = solution.map { Optional($0) }
        for index in [3, 17, 40, 56, 72] { values[index] = nil }
        let isGiven = values.map { $0 != nil }

        let first = HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)
        let second = HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)

        #expect(first == second)
    }
}
