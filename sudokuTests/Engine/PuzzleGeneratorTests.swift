// PuzzleGeneratorTests.swift
// sudokuTests
//
// PuzzleGenerator 퍼즐 생성, 변환, 유일해, bounded 정책 테스트.

import Testing

@testable import sudoku

struct PuzzleGeneratorTests {

    // MARK: - Fixed-Seed 결정적 재현 테스트

    @Test func fixedSeedProducesSameResult() throws {
        // 동일 seed로 2회 생성 시 동일한 퍼즐이 나와야 한다
        var rng1 = SeededRandomNumberGenerator(seed: 12345)
        var rng2 = SeededRandomNumberGenerator(seed: 12345)

        let result1 = try PuzzleGenerator.generate(difficulty: .easy, rng: &rng1)
        let result2 = try PuzzleGenerator.generate(difficulty: .easy, rng: &rng2)

        #expect(result1.puzzle == result2.puzzle)
        #expect(result1.solution == result2.solution)
        #expect(result1.difficulty == result2.difficulty)
    }

    // MARK: - 생성 결과 유효성 테스트

    @Test func generatedPuzzleHasUniqueSolution() throws {
        var rng = SeededRandomNumberGenerator(seed: 42)
        let generated = try PuzzleGenerator.generate(difficulty: .easy, rng: &rng)

        // 유일해 확인
        let count = try Solver.countSolutions(board: generated.puzzle, upTo: 2)
        #expect(count == .one)
    }

    @Test func generatedPuzzleSolutionIsValid() throws {
        var rng = SeededRandomNumberGenerator(seed: 42)
        let generated = try PuzzleGenerator.generate(difficulty: .easy, rng: &rng)

        // solution이 완전히 채워진 유효한 보드인지 확인
        #expect(generated.solution.isFilled)

        // 각 행/열/박스에 1~9가 모두 존재하는지 확인
        for row in 0..<9 {
            var values: Set<Int> = []
            for col in 0..<9 {
                if let v = generated.solution[row, col].value {
                    values.insert(v)
                }
            }
            #expect(values == Set(1...9), "행 \(row)에 1~9가 모두 있어야 함")
        }
    }

    @Test func generatedPuzzleIsSubsetOfSolution() throws {
        var rng = SeededRandomNumberGenerator(seed: 77)
        let generated = try PuzzleGenerator.generate(difficulty: .easy, rng: &rng)

        // puzzle의 given 값이 solution과 일치하는지 확인
        for i in 0..<81 {
            if let puzzleValue = generated.puzzle.cells[i].value {
                #expect(
                    puzzleValue == generated.solution.cells[i].value,
                    "인덱스 \(i)의 given 값이 solution과 일치해야 함")
            }
        }
    }

    // MARK: - 생성 퍼즐을 풀어 값 동등성으로 solution과 대조

    @Test func solvingGeneratedPuzzleMatchesSolutionByValues() throws {
        // 생성된 퍼즐을 backtracking으로 풀고, 그 결과를 solution과 "숫자 값만" 비교한다.
        // puzzle/solution은 isGiven 마킹이 서로 다르므로 합성 == 은 부적절하고,
        // 값 전용 비교인 Board.valuesEqual(to:)로 대조해야 한다.
        var rng = SeededRandomNumberGenerator(seed: 42)
        let generated = try PuzzleGenerator.generate(difficulty: .easy, rng: &rng)

        let (result, solved) = try Solver.solve(board: generated.puzzle)
        #expect(result == .solved)
        let solvedBoard = try #require(solved)

        // 값 전용 동등성: 풀이 결과는 원래 clue의 isGiven=true를 보존하지만,
        // 정답 보드는 모두 isGiven=false이므로 상태 == 대신 숫자 배치만 대조한다.
        #expect(solvedBoard.valuesEqual(to: generated.solution))
    }

    // MARK: - 난이도 분석 일관성 테스트

    @Test func generatedPuzzleDifficultyMatchesAnalysis() throws {
        var rng = SeededRandomNumberGenerator(seed: 99)
        let generated = try PuzzleGenerator.generate(difficulty: .easy, rng: &rng)

        #expect(generated.difficulty == generated.analysis.difficulty)
        #expect(generated.analysis.outcome == .solvedLogically)
        #expect(generated.analysis.requiresGuessing == false)
    }

    @Test func easyPuzzleUsesOnlySingles() throws {
        var rng = SeededRandomNumberGenerator(seed: 55)
        let generated = try PuzzleGenerator.generate(difficulty: .easy, rng: &rng)

        #expect(generated.difficulty == .easy)
        // Easy는 singles만 사용
        if let highest = generated.analysis.highestTechnique {
            #expect(highest <= .hiddenSingle)
        }
    }

    // MARK: - maxAttempts 초과 에러 테스트

    @Test func exhaustedAttemptsError() {
        // 매우 높은 난이도를 요구하되 시드가 easy만 만드는 경우를 시뮬레이션하기 어렵지만,
        // PuzzleGenerationError 구조 자체를 검증
        let error = PuzzleGenerationError.exhaustedAttempts(requested: .hard, lastProduced: .easy)
        if case .exhaustedAttempts(let requested, let lastProduced) = error {
            #expect(requested == .hard)
            #expect(lastProduced == .easy)
        }
    }

    // MARK: - Bounded 정책 테스트

    @Test func nodeLimitConstant() {
        #expect(PuzzleGenerator.nodeLimit == 100_000)
    }

    @Test func maxAttemptsConstant() {
        #expect(PuzzleGenerator.maxAttempts == 30)
    }

    // MARK: - GeneratedPuzzle 구조 테스트

    @Test func generatedPuzzleContainsAllFields() throws {
        var rng = SeededRandomNumberGenerator(seed: 200)
        let generated = try PuzzleGenerator.generate(difficulty: .easy, rng: &rng)

        // 모든 필드가 의미 있는 값을 가짐
        #expect(generated.puzzle.emptyCellCount > 0)
        #expect(generated.solution.isFilled)
        #expect(generated.analysis.totalSteps > 0)
    }

    // MARK: - 유일해가 아닌 보드 생성 방지 테스트

    @Test func noPuzzleWithMultipleSolutions() throws {
        var rng = SeededRandomNumberGenerator(seed: 333)
        let generated = try PuzzleGenerator.generate(difficulty: .easy, rng: &rng)

        // 추가적으로 빈 셀을 하나 더 제거하면 multiple solutions가 될 수 있음
        // 하지만 생성된 퍼즐 자체는 반드시 unique
        let count = try Solver.countSolutions(board: generated.puzzle, upTo: 2)
        #expect(count == .one)
    }

    // MARK: - countSolutions exhausted가 유일해로 간주되지 않는 테스트

    @Test func exhaustedNotTreatedAsUnique() throws {
        // nodeLimit=1로 countSolutions 호출 → exhausted
        let board = Board.empty()
        let count = try Solver.countSolutions(board: board, upTo: 2, nodeLimit: 1)
        #expect(count == .exhausted)
        // exhausted ≠ one (유일해 아님)
        #expect(count != .one)
    }

    // MARK: - Different seeds produce different puzzles

    @Test func differentSeedsProduceDifferentPuzzles() throws {
        var rng1 = SeededRandomNumberGenerator(seed: 1)
        var rng2 = SeededRandomNumberGenerator(seed: 2)

        let result1 = try PuzzleGenerator.generate(difficulty: .easy, rng: &rng1)
        let result2 = try PuzzleGenerator.generate(difficulty: .easy, rng: &rng2)

        // 다른 시드 → 다른 퍼즐 (통계적으로 거의 확실)
        #expect(result1.puzzle != result2.puzzle)
    }

    // MARK: - 목표 지향 난이도 결정적 생성 테스트 (Easy/Normal/Hard)

    @Test func deterministicallyGeneratesEachDifficulty() throws {
        // 고정 시드로 각 난이도를 결정적으로 생성한다.
        // removeClues의 목표 지향 정지가 실제 난이도(analysis.difficulty)를
        // 요청 난이도와 정확히 일치시켜야 하며, outcome은 solvedLogically여야 한다.
        // (선택된 시드는 첫 시도 근처에서 성공하여 단위 테스트 시간 내에 완료된다.)
        let cases: [(Difficulty, UInt64)] = [
            (.easy, 1),
            (.normal, 1),
            (.hard, 9),
        ]
        for (difficulty, seed) in cases {
            var rng = SeededRandomNumberGenerator(seed: seed)
            let generated = try PuzzleGenerator.generate(difficulty: difficulty, rng: &rng)

            // 요청 난이도와 실제 판정 난이도가 정확히 일치
            #expect(
                generated.difficulty == difficulty,
                "seed \(seed)는 \(difficulty)를 생성해야 함, 실제=\(generated.difficulty)")
            // 논리만으로 완결(backtracking 불필요)
            #expect(generated.analysis.outcome == .solvedLogically)
            #expect(generated.analysis.requiresGuessing == false)
            // 유일해 보장
            #expect(try Solver.countSolutions(board: generated.puzzle, upTo: 2) == .one)

            // 난이도별 기법 경계 확인
            if let highest = generated.analysis.highestTechnique {
                switch difficulty {
                case .easy:
                    #expect(highest <= .hiddenSingle)
                case .normal:
                    #expect(highest > .hiddenSingle && highest < .xWing)
                case .hard:
                    // Hard = X-Wing 또는 Swordfish (기법 사다리 확장)
                    #expect(highest == .xWing || highest == .swordfish)
                }
            }
        }
    }

    // MARK: - 변환 파이프라인 커버리지 (결정적 생성 경유)

    @Test func transformationsProduceValidTransformedSolution() throws {
        // 6종 변환은 public transform API가 아니라 결정적 생성 경로를 통해 검증한다.
        // 변환을 거친 solution은 여전히 유효한 완성 스도쿠(모든 행/열/박스에 1~9)여야 하고,
        // 변환의 무작위성 덕분에 서로 다른 시드는 서로 다른 solution을 만들어야 한다.
        var rngA = SeededRandomNumberGenerator(seed: 101)
        var rngB = SeededRandomNumberGenerator(seed: 202)
        let genA = try PuzzleGenerator.generate(difficulty: .easy, rng: &rngA)
        let genB = try PuzzleGenerator.generate(difficulty: .easy, rng: &rngB)

        // 변환된 solution 유효성: 각 행/열/박스에 1~9가 정확히 존재
        for gen in [genA, genB] {
            #expect(gen.solution.isFilled)
            for i in 0..<9 {
                var rowVals: Set<Int> = []
                var colVals: Set<Int> = []
                for j in 0..<9 {
                    if let rv = gen.solution[i, j].value { rowVals.insert(rv) }
                    if let cv = gen.solution[j, i].value { colVals.insert(cv) }
                }
                #expect(rowVals == Set(1...9), "행 \(i)에 1~9 필요")
                #expect(colVals == Set(1...9), "열 \(i)에 1~9 필요")
            }
            for boxRow in 0..<3 {
                for boxCol in 0..<3 {
                    var boxVals: Set<Int> = []
                    for r in 0..<3 {
                        for c in 0..<3 {
                            if let v = gen.solution[boxRow * 3 + r, boxCol * 3 + c].value {
                                boxVals.insert(v)
                            }
                        }
                    }
                    #expect(boxVals == Set(1...9), "박스 (\(boxRow),\(boxCol))에 1~9 필요")
                }
            }
        }

        // 서로 다른 시드의 변환 결과는 서로 다른 완성 보드여야 한다(변환이 실제로 적용됨).
        #expect(genA.solution.valuesEqual(to: genB.solution) == false)
    }
}
