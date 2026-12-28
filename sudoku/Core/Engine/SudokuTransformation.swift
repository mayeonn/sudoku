// SudokuTransformation.swift
// sudoku
//
// 스도쿠 동형 변환(symmetry transformation) 계획을 값으로 표현한다.
// 6종 변환(숫자 재라벨 · 밴드 내 행 교환 · 스택 내 열 교환 · 밴드 순서 · 스택 순서 · 전치)을
// 하나의 Sendable 값에 담아 puzzle과 solution에 **동일한 계획**을 적용한다.
//
// transpose를 계획의 상태(Bool)로 표현하는 이유(6-3a 합의): 이전 구현은 항상 전치를
// 실행해 identity가 identity가 아니었고, 동형 변환군의 비전치 절반을 표현할 수 없었다.
// 진짜 identity 계획(모든 순열이 항등 + transpose=false)은 보드를 그대로 반환해야 한다.
//
// PuzzleGenerator는 이 타입을 통해서만 변환을 실행하되, 기존 고정 시드 결과와 RNG 소비
// 순서를 보존하기 위해 `.legacy(rng:)`로 별도 계획 생성 경로를 둔다.

/// 6종 변환을 하나로 묶은 계획. Sendable 값 타입이므로 puzzle과 solution 양쪽에
/// 동일한 인스턴스를 적용할 수 있다.
nonisolated struct SudokuTransformation: Sendable, Equatable {
    /// 숫자 레이블 매핑. digitMapping[v - 1] = v가 매핑되는 새 숫자(1~9).
    let digitMapping: [Int]
    /// 밴드(3행 단위) 3개 각각의 내부 행 순서. bandRowOrders[band] = 그 밴드의 로컬 행 순열([0,1,2]의 순열).
    let bandRowOrders: [[Int]]
    /// 스택(3열 단위) 3개 각각의 내부 열 순서. stackColumnOrders[stack] = 그 스택의 로컬 열 순열.
    let stackColumnOrders: [[Int]]
    /// 3개 밴드의 순서 순열([0,1,2]의 순열).
    let bandOrder: [Int]
    /// 3개 스택의 순서 순열([0,1,2]의 순열).
    let stackOrder: [Int]
    /// 전치 여부. false면 행/열을 바꾸지 않는다.
    let transpose: Bool

    nonisolated init(
        digitMapping: [Int],
        bandRowOrders: [[Int]],
        stackColumnOrders: [[Int]],
        bandOrder: [Int],
        stackOrder: [Int],
        transpose: Bool
    ) {
        precondition(digitMapping.count == 9, "digitMapping은 9개 원소가 필요합니다.")
        precondition(Set(digitMapping) == Set(1...9), "digitMapping은 1...9의 순열이어야 합니다.")
        precondition(bandRowOrders.count == 3, "bandRowOrders는 3개 밴드가 필요합니다.")
        precondition(
            bandRowOrders.allSatisfy { $0.count == 3 && Set($0) == Set(0...2) },
            "각 밴드의 행 순서는 0...2의 순열이어야 합니다.")
        precondition(stackColumnOrders.count == 3, "stackColumnOrders는 3개 스택이 필요합니다.")
        precondition(
            stackColumnOrders.allSatisfy { $0.count == 3 && Set($0) == Set(0...2) },
            "각 스택의 열 순서는 0...2의 순열이어야 합니다.")
        precondition(bandOrder.count == 3 && Set(bandOrder) == Set(0...2), "bandOrder는 0...2의 순열이어야 합니다.")
        precondition(stackOrder.count == 3 && Set(stackOrder) == Set(0...2), "stackOrder는 0...2의 순열이어야 합니다.")
        self.digitMapping = digitMapping
        self.bandRowOrders = bandRowOrders
        self.stackColumnOrders = stackColumnOrders
        self.bandOrder = bandOrder
        self.stackOrder = stackOrder
        self.transpose = transpose
    }

    /// 항등 계획. 모든 순열이 그대로이고 transpose=false이므로 apply(to:)는 보드를 그대로 반환한다.
    nonisolated static let identity = SudokuTransformation(
        digitMapping: Array(1...9),
        bandRowOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
        stackColumnOrders: [[0, 1, 2], [0, 1, 2], [0, 1, 2]],
        bandOrder: [0, 1, 2],
        stackOrder: [0, 1, 2],
        transpose: false
    )

    /// 임의의(무작위) 계획을 생성한다. 6-3b의 canonicalizer 등 변환군 전체가 필요한 호출자를 위한 것이다.
    /// PuzzleGenerator의 legacy 결정성 계약과는 무관한 별도 경로다 — RNG 소비 순서를 보존할 필요가 없는
    /// 새 호출자를 위해 원하는 순서로 6개 요소를 뽑는다.
    nonisolated static func random<G: RandomNumberGenerator>(rng: inout G) -> SudokuTransformation {
        var digitMapping = Array(1...9)
        digitMapping.shuffle(using: &rng)

        let bandRowOrders = (0..<3).map { _ -> [Int] in
            var order = [0, 1, 2]
            order.shuffle(using: &rng)
            return order
        }
        let stackColumnOrders = (0..<3).map { _ -> [Int] in
            var order = [0, 1, 2]
            order.shuffle(using: &rng)
            return order
        }
        var bandOrder = [0, 1, 2]
        bandOrder.shuffle(using: &rng)
        var stackOrder = [0, 1, 2]
        stackOrder.shuffle(using: &rng)
        let transpose = Bool.random(using: &rng)

        return SudokuTransformation(
            digitMapping: digitMapping,
            bandRowOrders: bandRowOrders,
            stackColumnOrders: stackColumnOrders,
            bandOrder: bandOrder,
            stackOrder: stackOrder,
            transpose: transpose
        )
    }

    /// `PuzzleGenerator`의 기존 결정성 계약(고정 시드 결과 · RNG 소비 순서)을 보존하는 계획 생성.
    ///
    /// 기존 구현은 이 순서로 RNG를 소비했다: 숫자 치환(1회 shuffle) → 밴드 내부 행 교환
    /// (밴드마다 1회, 총 3회) → 스택 내부 열 교환(스택마다 1회, 총 3회) → 밴드 순서(1회) →
    /// 스택 순서(1회) → 전치(조건 없이 항상 실행, RNG 비소비). 총 9회의 shuffle 호출이다.
    /// 이 순서를 그대로 재현해야 `PuzzleGeneratorTests`의 고정 시드 재현 단정이 깨지지 않는다.
    /// transpose는 항상 true다(레거시 파이프라인이 조건 없이 전치했으므로).
    nonisolated static func legacy<G: RandomNumberGenerator>(rng: inout G) -> SudokuTransformation {
        var digitMapping = Array(1...9)
        digitMapping.shuffle(using: &rng)

        let bandRowOrders = (0..<3).map { _ -> [Int] in
            var order = [0, 1, 2]
            order.shuffle(using: &rng)
            return order
        }
        let stackColumnOrders = (0..<3).map { _ -> [Int] in
            var order = [0, 1, 2]
            order.shuffle(using: &rng)
            return order
        }
        var bandOrder = [0, 1, 2]
        bandOrder.shuffle(using: &rng)
        var stackOrder = [0, 1, 2]
        stackOrder.shuffle(using: &rng)

        return SudokuTransformation(
            digitMapping: digitMapping,
            bandRowOrders: bandRowOrders,
            stackColumnOrders: stackColumnOrders,
            bandOrder: bandOrder,
            stackOrder: stackOrder,
            transpose: true
        )
    }

    /// 이 계획을 보드에 적용한다. puzzle과 solution에 동일한 계획을 적용하면 대응 관계가 유지된다.
    /// Cell.isGiven은 보존된다(값만 재배치되고 given 여부는 원래 셀을 따라간다).
    ///
    /// 순서: 숫자 치환 → 밴드 내 행 교환 → 스택 내 열 교환 → 밴드 순서 교환 → 스택 순서 교환 → 전치.
    /// identity(모든 순열이 항등 + transpose=false)는 각 단계가 입력을 그대로 반환하므로
    /// 최종 결과도 원본과 동일하다.
    nonisolated func apply(to board: Board) -> Board {
        var result = permuteDigits(board: board)
        result = shuffleRowsWithinBands(board: result)
        result = shuffleColumnsWithinStacks(board: result)
        result = reorderBands(board: result)
        result = reorderStacks(board: result)
        if transpose {
            result = Self.transposed(board: result)
        }
        return result
    }

    // MARK: - 단계별 적용

    private func permuteDigits(board: Board) -> Board {
        var newCells = board.cells
        for i in 0..<81 {
            if let value = newCells[i].value {
                newCells[i] = Cell(value: digitMapping[value - 1], isGiven: newCells[i].isGiven)
            }
        }
        return Board(cells: newCells)
    }

    private func shuffleRowsWithinBands(board: Board) -> Board {
        var newCells = [Cell](repeating: Cell(), count: 81)
        for band in 0..<3 {
            let order = bandRowOrders[band]
            for (newLocalRow, originalLocalRow) in order.enumerated() {
                let newRow = band * 3 + newLocalRow
                let originalRow = band * 3 + originalLocalRow
                for col in 0..<9 {
                    newCells[newRow * 9 + col] = board.cells[originalRow * 9 + col]
                }
            }
        }
        return Board(cells: newCells)
    }

    private func shuffleColumnsWithinStacks(board: Board) -> Board {
        var newCells = [Cell](repeating: Cell(), count: 81)
        for stack in 0..<3 {
            let order = stackColumnOrders[stack]
            for (newLocalCol, originalLocalCol) in order.enumerated() {
                let newCol = stack * 3 + newLocalCol
                let originalCol = stack * 3 + originalLocalCol
                for row in 0..<9 {
                    newCells[row * 9 + newCol] = board.cells[row * 9 + originalCol]
                }
            }
        }
        return Board(cells: newCells)
    }

    private func reorderBands(board: Board) -> Board {
        var newCells = [Cell](repeating: Cell(), count: 81)
        for (newBand, originalBand) in bandOrder.enumerated() {
            for r in 0..<3 {
                for col in 0..<9 {
                    newCells[(newBand * 3 + r) * 9 + col] = board.cells[(originalBand * 3 + r) * 9 + col]
                }
            }
        }
        return Board(cells: newCells)
    }

    private func reorderStacks(board: Board) -> Board {
        var newCells = [Cell](repeating: Cell(), count: 81)
        for (newStack, originalStack) in stackOrder.enumerated() {
            for c in 0..<3 {
                for row in 0..<9 {
                    newCells[row * 9 + (newStack * 3 + c)] = board.cells[row * 9 + (originalStack * 3 + c)]
                }
            }
        }
        return Board(cells: newCells)
    }

    private static func transposed(board: Board) -> Board {
        var newCells = [Cell](repeating: Cell(), count: 81)
        for row in 0..<9 {
            for col in 0..<9 {
                newCells[col * 9 + row] = board.cells[row * 9 + col]
            }
        }
        return Board(cells: newCells)
    }
}
