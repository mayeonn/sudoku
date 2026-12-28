// BoardTests.swift
// sudokuTests
//
// Board 및 Cell 모델의 단위 테스트.

import Testing

@testable import sudoku

struct BoardTests {

    // MARK: - Cell 기본 테스트

    @Test func cellDefaultIsEmptyAndNotGiven() {
        let cell = Cell()
        #expect(cell.value == nil)
        #expect(cell.isGiven == false)
    }

    @Test func cellWithValue() {
        let cell = Cell(value: 5, isGiven: true)
        #expect(cell.value == 5)
        #expect(cell.isGiven == true)
    }

    // MARK: - Board 초기화 테스트

    @Test func emptyBoardHas81EmptyCells() {
        let board = Board.empty()
        #expect(board.cells.count == 81)
        #expect(board.emptyCellCount == 81)
        #expect(board.isFilled == false)
    }

    @Test func boardInitWith81Cells() {
        var cells = Array(repeating: Cell(), count: 81)
        cells[0] = Cell(value: 1, isGiven: true)
        let board = Board(cells: cells)
        #expect(board[0, 0].value == 1)
        #expect(board[0, 0].isGiven == true)
        #expect(board.emptyCellCount == 80)
    }

    // MARK: - 좌표 접근 테스트

    @Test func indexCalculation() {
        #expect(Board.index(row: 0, column: 0) == 0)
        #expect(Board.index(row: 0, column: 8) == 8)
        #expect(Board.index(row: 8, column: 8) == 80)
        #expect(Board.index(row: 4, column: 5) == 41)
    }

    @Test func positionFromIndex() {
        let (row, col) = Board.position(from: 41)
        #expect(row == 4)
        #expect(col == 5)

        let (r0, c0) = Board.position(from: 0)
        #expect(r0 == 0)
        #expect(c0 == 0)

        let (r80, c80) = Board.position(from: 80)
        #expect(r80 == 8)
        #expect(c80 == 8)
    }

    @Test func subscriptAccess() {
        var board = Board.empty()
        board[3, 7] = Cell(value: 9, isGiven: true)
        #expect(board[3, 7].value == 9)
        #expect(board.cells[Board.index(row: 3, column: 7)].value == 9)
    }

    // MARK: - Peers 테스트

    @Test func peersCount() {
        // 각 셀의 peer는 정확히 20개
        let peers = Board.peers(row: 0, column: 0)
        #expect(peers.count == 20)

        let peers2 = Board.peers(row: 4, column: 4)
        #expect(peers2.count == 20)
    }

    @Test func peersDoNotContainSelf() {
        let selfIdx = Board.index(row: 4, column: 4)
        let peers = Board.peers(row: 4, column: 4)
        #expect(!peers.contains(selfIdx))
    }

    @Test func peersContainAllRowColumnBoxCells() {
        let peers = Set(Board.peers(row: 0, column: 0))
        // 같은 행: 1~8
        for c in 1..<9 {
            #expect(peers.contains(Board.index(row: 0, column: c)))
        }
        // 같은 열: 9, 18, ..., 72
        for r in 1..<9 {
            #expect(peers.contains(Board.index(row: r, column: 0)))
        }
        // 같은 박스 (0,0의 박스: (1,1), (1,2), (2,1), (2,2))
        #expect(peers.contains(Board.index(row: 1, column: 1)))
        #expect(peers.contains(Board.index(row: 1, column: 2)))
        #expect(peers.contains(Board.index(row: 2, column: 1)))
        #expect(peers.contains(Board.index(row: 2, column: 2)))
    }

    // MARK: - 유효성 검증 테스트

    @Test func validPlacementOnEmptyBoard() {
        let board = Board.empty()
        #expect(board.isValidPlacement(row: 0, column: 0, value: 5) == true)
    }

    @Test func invalidPlacementSameRow() {
        var board = Board.empty()
        board[0, 3] = Cell(value: 5, isGiven: true)
        #expect(board.isValidPlacement(row: 0, column: 0, value: 5) == false)
    }

    @Test func invalidPlacementSameColumn() {
        var board = Board.empty()
        board[5, 0] = Cell(value: 7, isGiven: true)
        #expect(board.isValidPlacement(row: 0, column: 0, value: 7) == false)
    }

    @Test func invalidPlacementSameBox() {
        var board = Board.empty()
        board[1, 1] = Cell(value: 3, isGiven: true)
        #expect(board.isValidPlacement(row: 0, column: 0, value: 3) == false)
    }

    // MARK: - valuesEqual(to:) 값 전용 동등성 테스트

    @Test func valuesEqualIgnoresIsGiven() {
        // 동일한 숫자 배치지만 isGiven 마킹이 다른 두 보드
        let givenCells = (0..<81).map { Cell(value: ($0 % 9) + 1, isGiven: true) }
        let derivedCells = (0..<81).map { Cell(value: ($0 % 9) + 1, isGiven: false) }
        let givenBoard = Board(cells: givenCells)
        let derivedBoard = Board(cells: derivedCells)

        // 값은 동일 → valuesEqual true
        #expect(givenBoard.valuesEqual(to: derivedBoard))
        // 합성 Equatable은 isGiven까지 비교 → false (역할 분리 확인)
        #expect(givenBoard != derivedBoard)
    }

    @Test func valuesEqualDetectsDifferentValues() {
        var a = Board.empty()
        var b = Board.empty()
        a[0, 0] = Cell(value: 5, isGiven: true)
        b[0, 0] = Cell(value: 6, isGiven: true)
        #expect(a.valuesEqual(to: b) == false)
    }

    @Test func valuesEqualTreatsEmptyConsistently() {
        let a = Board.empty()
        let b = Board.empty()
        #expect(a.valuesEqual(to: b))
    }

    // MARK: - isFilled 테스트

    @Test func filledBoard() {
        // 단순히 모든 셀에 값을 넣음 (유효하지 않을 수 있으나 isFilled 테스트용)
        let cells = (0..<81).map { Cell(value: ($0 % 9) + 1, isGiven: true) }
        let board = Board(cells: cells)
        #expect(board.isFilled == true)
        #expect(board.emptyCellCount == 0)
    }
}
