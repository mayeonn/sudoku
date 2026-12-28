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
        return Board(
            cells: chars.map { ch in
                ch == "0" ? Cell(value: nil, isGiven: false) : Cell(value: Int(String(ch))!, isGiven: true)
            })
    }

    // MARK: - 논리 단계

    @Test func placementTechniqueIsOfferedForSolvableBoard() throws {
        let solution = solvedValues()
        var values: [Int?] = solution.map { Optional($0) }
        values[40] = nil
        let isGiven = values.map { $0 != nil }

        let resolution = try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)

        guard case .logical(let step) = resolution else {
            Issue.record("논리 단계를 기대했지만 \(resolution)")
            return
        }
        #expect(step.technique == .nakedSingle)
        #expect(step.isPlacement)
        #expect(step.placements == [HintPlacement(index: 40, value: solution[40])])
        #expect(step.eliminations.isEmpty)
        // 대상은 배치 칸 하나. 근거는 peer에서 재구성되므로 대상과 겹치지 않는다.
        #expect(resolution.hintHighlight.targetIndices == [40])
        #expect(!resolution.hintHighlight.evidenceIndices.contains(40))
        #expect(!resolution.hintHighlight.evidenceIndices.isEmpty)
    }

    @Test func eliminationTechniqueKeepsPlacementsEmptyAndHighlightsEvidenceAndTargets() throws {
        // SolverTests의 X-Wing fixture. 첫 논리 단계가 후보 제거만 하는 기법이다.
        let board = makeBoard(
            "200039675000060492690702831406020000102980006930600120000090260520306010069210503"
        )
        let (result, solvedBoard) = try Solver.solve(board: board)
        #expect(result == .solved)
        let solution = try #require(solvedBoard).cells.map { $0.value! }
        let values = board.cells.map(\.value)
        let isGiven = board.cells.map { $0.value != nil }

        let resolution = try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)

        guard case .logical(let step) = resolution else {
            Issue.record("논리 단계를 기대했지만 \(resolution)")
            return
        }
        #expect(step.technique == .xWing)
        #expect(!step.isPlacement)
        #expect(step.placements.isEmpty)
        #expect(step.focusValues == [4])
        // flat index로 변환된다: (5,5)=50, (6,5)=59
        // cellCandidates(5-2)는 보드 의존이라 여기서 고정하지 않고 제거 대상(index/values)만 본다.
        #expect(
            step.eliminations.map { ($0.index, $0.values) }.elementsEqual(
                [(50, [4]), (59, [4])], by: ==))
        // 제거되는 값은 각 칸의 유효 후보 집합에 포함돼야 한다(values ⊆ cellCandidates).
        #expect(step.eliminations.allSatisfy { Set($0.values).isSubset(of: Set($0.cellCandidates)) })
        // 패턴 계열이므로 근거는 전부 .pattern이고 솔버의 patternCells와 1:1이다.
        #expect(step.evidenceIndices == [41, 43, 77, 79])
        #expect(step.evidence.allSatisfy { $0.role == .pattern })
        // base 2줄이 제약하고 cross 2줄에서 제거된다.
        #expect(step.constrainingHouses == [.row(4), .row(8)])
        #expect(step.eliminatingHouses == [.column(5), .column(7)])
        // 강조가 역할별로 나뉜다. 두 집합은 이 기법에서 겹치지 않는다.
        #expect(resolution.hintHighlight.targetIndices == [50, 59])
        #expect(resolution.hintHighlight.evidenceIndices == [41, 43, 77, 79])
    }

    /// 적용한 후보 제거를 넘기면 같은 X-Wing을 다시 제시하지 않는다.
    @Test func extraEliminationsSkipAlreadyAppliedXWing() throws {
        let board = makeBoard(
            "200039675000060492690702831406020000102980006930600120000090260520306010069210503"
        )
        let (result, solvedBoard) = try Solver.solve(board: board)
        #expect(result == .solved)
        let solution = try #require(solvedBoard).cells.map { $0.value! }
        let values = board.cells.map(\.value)
        let isGiven = board.cells.map { $0.value != nil }

        let firstResolution = try HintEngine.resolve(
            values: values, isGiven: isGiven, solution: solution)
        guard case .logical(let firstStep) = firstResolution else {
            Issue.record("첫 논리 단계를 기대했지만 \(firstResolution)")
            return
        }
        #expect(firstStep.technique == .xWing)
        let applied = AppliedHintStep(step: firstStep)

        let resolution = try HintEngine.resolve(
            values: values, isGiven: isGiven, solution: solution, appliedSteps: [applied])

        guard case .logical(let step) = resolution else {
            Issue.record("다음 논리 단계를 기대했지만 \(resolution)")
            return
        }
        #expect(
            step.eliminations.contains { elimination in
                (elimination.index == 50 || elimination.index == 59) && elimination.values.contains(4)
            } == false)
        #expect(step.eliminations.allSatisfy { Set($0.values).isSubset(of: Set($0.cellCandidates)) })
        #expect(!step.eliminations.contains { $0.cellCandidates.contains(4) && ($0.index == 50 || $0.index == 59) })
        // 이 다음 단계는 첫 X-Wing의 제거를 관찰하지 않으므로 provenance를 억지로 붙이지 않는다.
        #expect(step.prerequisites.isEmpty)
    }

    /// 같은 후보를 이후 숫자 배치가 이미 지웠다면 과거 Apply 기록은 현재 결론의 원인이 아니다.
    @Test func prerequisiteExcludesMechanicallyRedundantElimination() {
        var cells = Array(repeating: Cell(value: nil, isGiven: false), count: 81)
        cells[1] = Cell(value: 1, isGiven: false)
        let current = SolveStep(
            technique: .nakedSingle,
            patternCells: [],
            focusValues: [2],
            placements: [ValuePlacement(position: CellPosition(row: 0, column: 0), value: 2)],
            eliminations: []
        )
        let applied = AppliedHintStep(
            technique: .nakedPair,
            evidence: [],
            constrainingHouses: [.row(0)],
            eliminatingHouses: [.row(0)],
            focusValues: [1, 3],
            eliminations: [HintElimination(index: 0, values: [1], cellCandidates: [])]
        )

        #expect(HintEngine.prerequisites(for: current, board: Board(cells: cells), appliedSteps: [applied]).isEmpty)
    }

    /// 한 Apply 단계에 여러 제거가 있어도 현재 기법이 실제 관찰한 사실만 선행 근거로 전달한다.
    @Test func prerequisiteSlicesUnrelatedEliminationsFromSameStep() throws {
        let board = Board(cells: Array(repeating: Cell(value: nil, isGiven: false), count: 81))
        let current = SolveStep(
            technique: .nakedSingle,
            patternCells: [],
            focusValues: [2],
            placements: [ValuePlacement(position: CellPosition(row: 0, column: 0), value: 2)],
            eliminations: []
        )
        let applied = AppliedHintStep(
            technique: .nakedPair,
            evidence: [],
            constrainingHouses: [.row(0)],
            eliminatingHouses: [.row(0)],
            focusValues: [1, 3],
            eliminations: [
                HintElimination(index: 0, values: [1], cellCandidates: []),
                HintElimination(index: 1, values: [3], cellCandidates: []),
            ]
        )

        let prerequisite = try #require(
            HintEngine.prerequisites(for: current, board: board, appliedSteps: [applied]).first)
        #expect(prerequisite.eliminations == [HintElimination(index: 0, values: [1], cellCandidates: [])])
    }

    /// Swordfish provenance는 선언한 세 cross line을 모두 실제 패턴에서 사용해야 한다.
    @Test func storedSwordfishRejectsUnusedCrossLine() {
        let step = AppliedHintStep(
            technique: .swordfish,
            evidence: [0, 1, 9, 10, 18, 19].map {
                HintEvidence(index: $0, role: .pattern)
            },
            constrainingHouses: [.row(0), .row(1), .row(2)],
            eliminatingHouses: [.column(0), .column(1), .column(2)],
            focusValues: [4],
            eliminations: [HintElimination(index: 29, values: [4], cellCandidates: [])]
        )

        #expect(!step.isStructurallyValid)
    }

    // MARK: - 근거 재구성 (5-1단계)

    /// 브리프 관측 사례 1. R1C1 = 6이고, 1열이 8·4·2·1·3·9·5를, 1행이 7을 지운다.
    /// 근거는 지워진 값마다 정확히 한 칸이며 `Board.peers` 순서 first-match로 결정적이다.
    @Test func nakedSingleEvidenceNamesOneBlockerPerErasedValue() throws {
        let board = makeBoard(
            "000005734879320061430007290200048070004602380100000405360801940941200800528403607"
        )
        let (result, solvedBoard) = try Solver.solve(board: board)
        #expect(result == .solved)
        let solution = try #require(solvedBoard).cells.map { $0.value! }
        let values = board.cells.map(\.value)

        let resolution = try HintEngine.resolve(
            values: values,
            isGiven: board.cells.map { $0.value != nil },
            solution: solution
        )
        guard case .logical(let step) = resolution, step.technique == .nakedSingle else {
            Issue.record("naked single을 기대했지만 \(resolution)")
            return
        }
        let target = try #require(step.placements.first).index
        let survivor = try #require(step.placements.first).value

        // 지워진 값 8개마다 근거 한 칸. blockedIndex는 전부 대상 칸이다.
        var erased: Set<Int> = []
        for item in step.evidence {
            guard case .blocks(let value, let blockedIndex) = item.role else {
                Issue.record("naked single 근거는 blocks만 가진다")
                continue
            }
            #expect(blockedIndex == target)
            #expect(value != survivor)
            // 근거 칸은 실제로 그 값을 갖고 있고 대상의 peer다.
            #expect(values[item.index] == value)
            let (row, column) = (target / 9, target % 9)
            #expect(Board.peers(row: row, column: column).contains(item.index))
            erased.insert(value)
        }
        #expect(erased == Set(1...9).subtracting([survivor]))
        #expect(step.evidence.count == 8)
    }

    /// 같은 입력에 대해 근거가 항상 같은 순서·같은 칸으로 나온다(5단계 결정성 불변식 유지).
    @Test func evidenceIsDeterministicAcrossRepeatedResolves() throws {
        let board = makeBoard(
            "000005734879320061430007290200048070004602380100000405360801940941200800528403607"
        )
        let (_, solvedBoard) = try Solver.solve(board: board)
        let solution = try #require(solvedBoard).cells.map { $0.value! }
        let values = board.cells.map(\.value)
        let isGiven = board.cells.map { $0.value != nil }

        let first = try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)
        let second = try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)
        #expect(first == second)
    }

    /// Hidden Single의 근거는 패턴(house의 다른 빈 칸)과 blocker를 **함께** 갖는다.
    /// 이것이 `.blockers`/`.pattern` 배타 enum을 쓰지 않은 이유이므로 회귀로 고정한다.
    @Test func hiddenSingleEvidenceMixesHouseCellsAndBlockers() throws {
        // `SolverTests.hiddenSingleDetected`가 쓰는 픽스처. naked single을 순서대로 적용하면
        // 첫 비-naked 단계가 hidden single이 되는 것이 그 테스트로 이미 고정돼 있다.
        //
        // hidden single이 **첫** 논리 단계인 보드를 손으로 만드는 것은 실용적이지 않다.
        // 우선순위가 naked single 바로 다음이어서, 칸을 하나 비울 때마다 다른 곳에 후보 1개
        // 짜리 칸이 생긴다. 그래서 이미 검증된 픽스처의 진행 경로를 재사용한다.
        let board = makeBoard(
            "080000309000700500006002807001903005070000900040000080002401000064085002000000050"
        )
        let (result, solvedBoard) = try Solver.solve(board: board)
        #expect(result == .solved)
        let solution = try #require(solvedBoard).cells.map { $0.value! }
        let isGiven = board.cells.map { $0.value != nil }

        // naked single만 적용해 진행시킨다. 정답 값만 놓이므로 보드가 계속 정답의 부분집합이고
        // `HintEngine.resolve`의 오답 게이트를 통과한다.
        var current = board.cells.map(\.value)
        var found: HintStep?
        for _ in 0..<81 {
            let resolution = try HintEngine.resolve(values: current, isGiven: isGiven, solution: solution)
            guard case .logical(let step) = resolution else { break }
            guard step.technique == .nakedSingle else {
                if step.technique == .hiddenSingle { found = step }
                break
            }
            guard let placement = step.placements.first else { break }
            current[placement.index] = placement.value
        }
        let step = try #require(found, "naked single을 모두 적용하면 hidden single이 나와야 한다")

        let patterns = step.evidence.filter { $0.role == .pattern }
        let blockers = step.evidence.filter { $0.role != .pattern }
        #expect(!patterns.isEmpty)
        #expect(!blockers.isEmpty)

        let house = try #require(step.constrainingHouses.first)
        let target = try #require(step.placements.first).index
        let value = try #require(step.focusValues.first)
        // 패턴 칸은 house의 **다른 빈 칸**이다.
        for item in patterns {
            #expect(house.indices.contains(item.index))
            #expect(item.index != target)
            #expect(current[item.index] == nil)
        }
        // blocker는 막힌 칸의 peer이고 그 값을 실제로 갖고 있다.
        for item in blockers {
            guard case .blocks(let blockedValue, let blockedIndex) = item.role else { continue }
            #expect(blockedValue == value)
            #expect(current[item.index] == value)
            let (row, column) = (blockedIndex / 9, blockedIndex % 9)
            #expect(Board.peers(row: row, column: column).contains(item.index))
        }
    }

    /// `canonicalEvidence`는 완전 일치 중복만 제거하고 결정적 순서를 만든다.
    /// 같은 칸이 서로 다른 칸을 막는 것은 중복이 아니다.
    @Test func canonicalEvidenceDeduplicatesOnlyExactMatches() {
        let raw = [
            HintEvidence(index: 5, role: .blocks(value: 7, blockedIndex: 3)),
            HintEvidence(index: 1, role: .pattern),
            HintEvidence(index: 5, role: .blocks(value: 7, blockedIndex: 3)),  // 완전 중복
            HintEvidence(index: 5, role: .blocks(value: 7, blockedIndex: 4)),  // 다른 칸을 막음
            HintEvidence(index: 1, role: .pattern),  // 완전 중복
        ]
        let canonical = HintEngine.canonicalEvidence(raw)
        #expect(
            canonical == [
                HintEvidence(index: 1, role: .pattern),
                HintEvidence(index: 5, role: .blocks(value: 7, blockedIndex: 3)),
                HintEvidence(index: 5, role: .blocks(value: 7, blockedIndex: 4)),
            ])
    }

    /// Hidden Pair는 제거 대상이 패턴 칸 자신이라 렌더용 근거 집합이 빈다.
    /// 그래도 `hasEvidence`는 true여야 한다 — 근거 페이지에 할 말이 있다.
    /// (`hasEvidence`를 `hintHighlight`에서 파생하지 않는 이유를 고정하는 테스트다.)
    @Test func hasEvidenceIsNotDerivedFromRenderHighlight() {
        let step = HintStep(
            technique: .hiddenPair,
            evidence: [
                HintEvidence(index: 0, role: .pattern),
                HintEvidence(index: 1, role: .pattern),
            ],
            constrainingHouses: [.row(0)],
            eliminatingHouses: [.row(0)],
            focusValues: [3, 5],
            placements: [],
            // 제거 대상 == 패턴 칸
            eliminations: [
                HintElimination(index: 0, values: [7], cellCandidates: [3, 5, 7]),
                HintElimination(index: 1, values: [8], cellCandidates: [3, 5, 8]),
            ]
        )
        let resolution = HintResolution.logical(step)
        #expect(resolution.hintHighlight.targetIndices == [0, 1])
        #expect(resolution.hintHighlight.evidenceIndices.isEmpty)
        #expect(resolution.hasEvidence)
    }

    /// 정답 공개 경로에는 기법 근거가 없다. 근거 페이지도 나타나지 않아야 한다 —
    /// 없는 근거를 지어내면 "오답 위치를 지목하지 않는다"(5단계 결론)를 우회한다.
    @Test func revealCarriesNoEvidence() throws {
        let solution = solvedValues()
        var values: [Int?] = solution.map { Optional($0) }
        values[40] = nil
        values[41] = nil
        let isGiven = values.map { $0 != nil }
        values[41] = solution[41] == 9 ? 1 : solution[41] + 1

        let resolution = try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)
        #expect(!resolution.hasEvidence)
        #expect(resolution.hintHighlight.evidenceIndices.isEmpty)
        #expect(!HintResolution.unavailable.hasEvidence)
    }

    // MARK: - fallback: 정답 한 칸 공개

    @Test func wrongPlacedValueDowngradesToReveal() throws {
        let solution = solvedValues()
        var values: [Int?] = solution.map { Optional($0) }
        values[40] = nil
        values[41] = nil
        let isGiven = values.map { $0 != nil }
        // 41번 칸에 정답이 아닌 값을 넣는다.
        values[41] = solution[41] == 9 ? 1 : solution[41] + 1

        let resolution = try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)

        guard case .reveal(let reveal) = resolution else {
            Issue.record("정답 공개를 기대했지만 \(resolution)")
            return
        }
        // 오답 위치(41)를 지목하지 않고, 빈 칸의 정답을 공개한다.
        #expect(reveal.index == 40)
        #expect(reveal.value == solution[40])
        #expect(resolution.hintHighlight.targetIndices == [40])
    }

    @Test func boardWithoutLogicalStepFallsBackToReveal() throws {
        // 완전히 빈 보드에서는 8개 기법 어느 것도 성립하지 않는다.
        let solution = solvedValues()
        let values = [Int?](repeating: nil, count: 81)
        let isGiven = [Bool](repeating: false, count: 81)

        let resolution = try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)

        // 후보 수가 모두 같으므로 최소 index로 결정된다(결정성).
        #expect(resolution == .reveal(HintReveal(index: 0, value: solution[0])))
    }

    @Test func revealAlwaysPicksAnEmptyCellWithTheCorrectValue() throws {
        let solution = solvedValues()
        var values: [Int?] = solution.map { Optional($0) }
        for index in [10, 25, 40, 63] { values[index] = nil }
        let isGiven = values.map { $0 != nil }
        // 오답을 하나 남겨 논리 경로를 막고 fallback을 강제한다.
        values[10] = solution[10] == 9 ? 1 : solution[10] + 1

        let resolution = try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)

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
    @Test func revealSkipsEmptyCellWhoseSolutionWasErasedByAWrongValue() throws {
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

        let resolution = try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)

        #expect(resolution == .reveal(HintReveal(index: 0, value: solution[0])))
    }

    // MARK: - unavailable

    /// 공개할 수 있는 빈 칸이 하나도 없으면(남은 빈 칸의 정답 값이 오답 peer에 이미 놓여 있음)
    /// 아무것도 공개하지 않고 `unavailable`을 반환한다 — 미소모다.
    ///
    /// 폴백으로 그 칸을 공개하지 않는 이유: 적용하면 같은 행/열/박스에 같은 숫자가 두 개
    /// 놓여 "힌트가 규칙 위반을 만들고 무료 힌트를 소모했다"가 된다.
    /// unavailable은 회복 가능하다(오답을 지우면 힌트가 다시 동작한다).
    @Test func revealIsUnavailableWhenEverySolutionCandidateWasErasedByAWrongValue() throws {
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

        #expect(try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution) == .unavailable)
    }

    @Test func filledBoardIsUnavailableSoNoHintIsConsumed() throws {
        let solution = solvedValues()
        let values: [Int?] = solution.map { Optional($0) }
        let isGiven = [Bool](repeating: false, count: 81)

        #expect(try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution) == .unavailable)
    }

    @Test func filledBoardWithWrongValueIsAlsoUnavailable() throws {
        let solution = solvedValues()
        var values: [Int?] = solution.map { Optional($0) }
        values[0] = solution[0] == 9 ? 1 : solution[0] + 1
        let isGiven = [Bool](repeating: false, count: 81)

        // 공개할 빈 칸이 없으면 오답이 있어도 보여줄 것이 없다.
        #expect(try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution) == .unavailable)
    }

    @Test func malformedInputIsUnavailable() throws {
        #expect(try HintEngine.resolve(values: [], isGiven: [], solution: []) == .unavailable)
    }

    // MARK: - 결정성

    @Test func repeatedResolveReturnsSameResult() throws {
        let solution = solvedValues()
        var values: [Int?] = solution.map { Optional($0) }
        for index in [3, 17, 40, 56, 72] { values[index] = nil }
        let isGiven = values.map { $0 != nil }

        let first = try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)
        let second = try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)

        #expect(first == second)
    }
}
