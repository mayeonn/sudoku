// sudoku

/// Preview와 UI 테스트가 실제 퍼즐 뱅크 상태와 무관하게 사용하는 결정적 fixture.
enum AppPuzzleFixtures {
    nonisolated static func make(difficulty: Difficulty) -> PlayablePuzzle {
        let solutionValues = (0..<81).map { index in
            let row = index / 9
            let column = index % 9
            return ((row * 3 + row / 3 + column) % 9) + 1
        }
        let emptyIndices: Set<Int> = [4, 6, 10, 25, 39, 40, 41, 42]
        let puzzleCells = solutionValues.enumerated().map { index, value in
            Cell(value: emptyIndices.contains(index) ? nil : value, isGiven: !emptyIndices.contains(index))
        }
        let solutionCells = solutionValues.map { Cell(value: $0, isGiven: true) }
        return PlayablePuzzle(
            puzzle: Board(cells: puzzleCells),
            solution: Board(cells: solutionCells),
            difficulty: difficulty,
            requiresGuessing: false
        )
    }
}
