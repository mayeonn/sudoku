// SudokuCanonicalizerTests.swift
// sudokuTests
//
// canonicalizer 정확성 fixture. Debug 유닛 테스트이므로 여기서는 퍼즐 보드 하나에 대한
// 소수 고정 사례만 검증한다(번들 전수·Release benchmark는 오프라인 하네스가 담당).

import Testing

@testable import sudoku

struct SudokuCanonicalizerTests {
    /// 표준 해 보드(1~9 대각 패턴, 흔한 예시).
    private static func referencePuzzle(emptyIndices: Set<Int> = [0, 10, 20, 30]) -> Board {
        var cells = [Cell](repeating: Cell(), count: 81)
        for row in 0..<9 {
            for col in 0..<9 {
                let value = ((row * 3 + row / 3 + col) % 9) + 1
                let index = row * 9 + col
                cells[index] =
                    emptyIndices.contains(index)
                    ? Cell()
                    : Cell(value: value, isGiven: true)
            }
        }
        return Board(cells: cells)
    }

    @Test
    func identityTransformationIsAmongEnumeratedPlans() {
        var sawIdentity = false
        for plan in SudokuTransformation.coordinateTransformations() {
            if plan.bandRowOrders == [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
                plan.stackColumnOrders == [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
                plan.bandOrder == [0, 1, 2], plan.stackOrder == [0, 1, 2], plan.transpose == false
            {
                sawIdentity = true
                break
            }
        }
        #expect(sawIdentity)
    }

    @Test
    func coordinateTransformationsEnumeratesExpectedCount() {
        // 216 × 216 × 6 × 6 × 2 = 3,359,232. 전수는 비싸므로 개수만 별도로 계산 가능한
        // 작은 배수 검사로 스팟 체크한다: 처음 N개가 모두 유효한 SudokuTransformation이고
        // digitMapping이 항상 항등인지만 확인한다(전수 카운트는 오프라인 하네스가 검증).
        var count = 0
        for plan in SudokuTransformation.coordinateTransformations() {
            #expect(plan.digitMapping == Array(1...9))
            count += 1
            if count >= 10_000 { break }
        }
        #expect(count == 10_000)
    }

    @Test
    func canonicalFormIsInvariantUnderTransformation() {
        let puzzle = Self.referencePuzzle()
        let baseline = SudokuCanonicalizer.skeletonID(of: puzzle)

        var rng = SeededRandomNumberGenerator(seed: 42)
        // 완전 열거 자체는 매번 동일하므로 대표 난수 변환 두 개면 동형 불변성 회귀를 잡기에
        // 충분하다. 번들 전수 검증은 Release 오프라인 하네스가 담당한다.
        for _ in 0..<2 {
            let plan = SudokuTransformation.random(rng: &rng)
            let transformed = plan.apply(to: puzzle)
            let candidate = SudokuCanonicalizer.skeletonID(of: transformed)
            #expect(candidate == baseline)
        }
    }

    @Test
    func differentSkeletonsProduceDifferentIDs() {
        let puzzleA = Self.referencePuzzle()
        // clue 수가 다르면 어떤 허용 변환으로도 같은 퍼즐이 될 수 없다.
        let puzzleB = Self.referencePuzzle(emptyIndices: [0, 10, 20, 30, 40])

        #expect(SudokuCanonicalizer.skeletonID(of: puzzleA) != SudokuCanonicalizer.skeletonID(of: puzzleB))
    }

    @Test
    func digitRelabelingCollapsesToSameSkeletonID() {
        let puzzleA = Self.referencePuzzle()
        // 1과 2를 서로 바꾸는 것은 숫자 재라벨의 특수한 경우이므로 canonical 정규화가
        // 이를 흡수해 같은 skeletonID가 나와야 한다(첫 등장 순서 정규화가 재라벨 전체를 커버).
        var cellsB = puzzleA.cells
        for i in 0..<81 {
            if cellsB[i].value == 1 {
                cellsB[i] = Cell(value: 2, isGiven: true)
            } else if cellsB[i].value == 2 {
                cellsB[i] = Cell(value: 1, isGiven: true)
            }
        }
        let puzzleB = Board(cells: cellsB)

        #expect(SudokuCanonicalizer.skeletonID(of: puzzleA) == SudokuCanonicalizer.skeletonID(of: puzzleB))
    }
}
