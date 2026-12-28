// Board.swift
// sudoku
//
// 스도쿠 보드의 핵심 데이터 모델.
// Cell은 값(1~9)과 고정 여부만 저장하며, 후보(candidates)는 포함하지 않는다.
// Board는 정확히 81개의 flat [Cell] 배열로 9×9 불변식을 단일 지점에서 보장한다.
// index = row * 9 + column (row-major order).

// MARK: - Cell

/// 스도쿠 보드의 단일 셀.
/// value: nil이면 빈 칸, 1~9이면 채워진 칸.
/// isGiven: 퍼즐 생성 시 주어진 숫자(고정)인지 여부.
nonisolated struct Cell: Sendable, Equatable, Hashable {
    var value: Int?
    let isGiven: Bool

    /// 빈 칸 생성
    nonisolated init(value: Int? = nil, isGiven: Bool = false) {
        self.value = value
        self.isGiven = isGiven
    }
}

// MARK: - Board

/// 9×9 스도쿠 보드. 정확히 81개의 Cell을 flat 배열로 보관한다.
/// 모든 좌표 접근은 row(0~8), column(0~8) 기반이며,
/// 내부적으로 index = row * 9 + column 으로 변환한다.
/// Sendable 값 타입이므로 Task.detached 캡처에 안전하다.
nonisolated struct Board: Sendable, Equatable {
    // MARK: - 내부 저장소

    /// 정확히 81개인 셀 배열. init에서 크기를 검증한다.
    private(set) var cells: [Cell]

    // MARK: - 초기화

    /// 81개 Cell 배열로 Board를 생성한다.
    /// - Precondition: cells.count == 81
    nonisolated init(cells: [Cell]) {
        precondition(cells.count == 81, "Board는 정확히 81개의 Cell이 필요합니다. 실제: \(cells.count)")
        self.cells = cells
    }

    /// 빈 보드 생성 (모든 셀이 value=nil, isGiven=false)
    nonisolated static func empty() -> Board {
        Board(cells: Array(repeating: Cell(), count: 81))
    }

    // MARK: - 좌표 접근

    /// row, column으로 flat index를 계산한다.
    /// - Precondition: row와 column은 각각 0~8 범위
    nonisolated static func index(row: Int, column: Int) -> Int {
        precondition(
            (0..<9).contains(row) && (0..<9).contains(column),
            "좌표 범위 초과: row=\(row), column=\(column)")
        return row * 9 + column
    }

    /// row, column으로 셀에 접근
    subscript(row: Int, column: Int) -> Cell {
        get { cells[Board.index(row: row, column: column)] }
        set { cells[Board.index(row: row, column: column)] = newValue }
    }

    // MARK: - 좌표 유틸리티

    /// flat index에서 (row, column) 추출
    nonisolated static func position(from index: Int) -> (row: Int, column: Int) {
        precondition((0..<81).contains(index), "인덱스 범위 초과: \(index)")
        return (index / 9, index % 9)
    }

    /// 주어진 (row, column)과 같은 행, 열, 박스에 속하는 모든 peer 인덱스 집합.
    /// 자기 자신은 포함하지 않는다.
    nonisolated static func peers(row: Int, column: Int) -> [Int] {
        var result: [Int] = []
        result.reserveCapacity(20)  // 행 8 + 열 8 + 박스(최대 4 추가) = 최대 20

        let selfIndex = index(row: row, column: column)

        // 같은 행의 다른 셀
        for c in 0..<9 where c != column {
            result.append(row * 9 + c)
        }
        // 같은 열의 다른 셀
        for r in 0..<9 where r != row {
            result.append(r * 9 + column)
        }
        // 같은 3×3 박스의 다른 셀 (행/열에서 이미 포함된 것 제외)
        let boxRowStart = (row / 3) * 3
        let boxColStart = (column / 3) * 3
        for r in boxRowStart..<(boxRowStart + 3) {
            for c in boxColStart..<(boxColStart + 3) {
                let idx = r * 9 + c
                if idx != selfIndex && r != row && c != column {
                    result.append(idx)
                }
            }
        }
        return result
    }

    // MARK: - 보드 상태 조회

    /// 빈 셀의 개수
    var emptyCellCount: Int {
        cells.count(where: { $0.value == nil })
    }

    /// 보드가 완전히 채워졌는지 (빈 칸 없음)
    var isFilled: Bool {
        emptyCellCount == 0
    }

    /// 두 보드의 "숫자 값"만 동일한지 비교한다.
    /// 합성된 Equatable(==)은 Cell.isGiven까지 포함해 상태 전체를 비교하지만,
    /// 이 헬퍼는 오직 각 셀의 value(1~9 또는 nil)만 대조한다.
    /// 예: 퍼즐(given 표시)과 풀이 결과(given=false)처럼 isGiven이 다른 두 보드라도
    ///     동일한 숫자 배치를 가지면 valuesEqual(to:)는 true를 반환한다.
    /// 합성 Equatable은 상태 동등성, valuesEqual(to:)는 값 동등성으로 역할을 명확히 분리한다.
    nonisolated func valuesEqual(to other: Board) -> Bool {
        for i in 0..<81 {
            if cells[i].value != other.cells[i].value { return false }
        }
        return true
    }

    /// 주어진 (row, column)에 value를 배치할 수 있는지 검증한다.
    /// 같은 행, 열, 박스에 동일 value가 없으면 true.
    nonisolated func isValidPlacement(row: Int, column: Int, value: Int) -> Bool {
        // 같은 행 검사
        for c in 0..<9 where c != column {
            if cells[row * 9 + c].value == value { return false }
        }
        // 같은 열 검사
        for r in 0..<9 where r != row {
            if cells[r * 9 + column].value == value { return false }
        }
        // 같은 박스 검사
        let boxRowStart = (row / 3) * 3
        let boxColStart = (column / 3) * 3
        for r in boxRowStart..<(boxRowStart + 3) {
            for c in boxColStart..<(boxColStart + 3) {
                if r == row && c == column { continue }
                if cells[r * 9 + c].value == value { return false }
            }
        }
        return true
    }
}
