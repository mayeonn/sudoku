// CandidateGridTests.swift
// sudokuTests
//
// CandidateGrid 비트마스크 후보 관리 테스트.

import Testing

@testable import sudoku

struct CandidateGridTests {

    // MARK: - 비트 유틸리티 테스트

    @Test func bitForValue() {
        #expect(CandidateGrid.bit(for: 1) == 0b10)
        #expect(CandidateGrid.bit(for: 9) == 0b1000000000)
        #expect(CandidateGrid.bit(for: 5) == 0b100000)
    }

    @Test func candidatesFromMask() {
        let mask: UInt16 = CandidateGrid.bit(for: 2) | CandidateGrid.bit(for: 5) | CandidateGrid.bit(for: 9)
        let result = CandidateGrid.candidates(from: mask)
        #expect(result == [2, 5, 9])
    }

    @Test func countOfMask() {
        #expect(CandidateGrid.count(of: CandidateGrid.fullMask) == 9)
        #expect(CandidateGrid.count(of: 0) == 0)
        let mask = CandidateGrid.bit(for: 3) | CandidateGrid.bit(for: 7)
        #expect(CandidateGrid.count(of: mask) == 2)
    }

    @Test func fullMaskContainsAllDigits() {
        let all = CandidateGrid.candidates(from: CandidateGrid.fullMask)
        #expect(all == [1, 2, 3, 4, 5, 6, 7, 8, 9])
    }

    // MARK: - Board에서 생성 테스트

    @Test func emptyBoardAllCellsHaveFullMask() {
        let board = Board.empty()
        let grid = CandidateGrid(board: board)
        for i in 0..<81 {
            #expect(grid[i] == CandidateGrid.fullMask)
        }
    }

    @Test func filledCellHasZeroMask() {
        var board = Board.empty()
        board[0, 0] = Cell(value: 5, isGiven: true)
        let grid = CandidateGrid(board: board)
        #expect(grid[0] == 0)
    }

    @Test func peerCandidatesReduced() {
        var board = Board.empty()
        board[0, 0] = Cell(value: 5, isGiven: true)
        let grid = CandidateGrid(board: board)

        // 같은 행의 빈 셀에서 5가 제거됨
        let bit5 = CandidateGrid.bit(for: 5)
        for col in 1..<9 {
            let idx = Board.index(row: 0, column: col)
            #expect(grid[idx] & bit5 == 0, "row peer at col \(col) should not have 5")
        }

        // 같은 열의 빈 셀에서 5가 제거됨
        for row in 1..<9 {
            let idx = Board.index(row: row, column: 0)
            #expect(grid[idx] & bit5 == 0, "column peer at row \(row) should not have 5")
        }

        // 같은 박스의 빈 셀에서 5가 제거됨
        for r in 0..<3 {
            for c in 0..<3 {
                if r == 0 && c == 0 { continue }
                let idx = Board.index(row: r, column: c)
                #expect(grid[idx] & bit5 == 0, "box peer at (\(r),\(c)) should not have 5")
            }
        }
    }

    // MARK: - 변형 연산 테스트

    @Test func eliminateValue() {
        var grid = CandidateGrid(board: Board.empty())
        grid.eliminate(value: 3, at: 0)
        #expect(grid[0] & CandidateGrid.bit(for: 3) == 0)
        // 다른 값은 유지
        #expect(grid[0] & CandidateGrid.bit(for: 4) != 0)
    }

    @Test func eliminateMultipleValues() {
        var grid = CandidateGrid(board: Board.empty())
        grid.eliminate(values: [1, 5, 9], at: 10)
        #expect(grid[10] & CandidateGrid.bit(for: 1) == 0)
        #expect(grid[10] & CandidateGrid.bit(for: 5) == 0)
        #expect(grid[10] & CandidateGrid.bit(for: 9) == 0)
        #expect(grid[10] & CandidateGrid.bit(for: 2) != 0)
    }

    @Test func placeValueClearsMaskAndPeers() {
        var grid = CandidateGrid(board: Board.empty())
        grid.placeValue(7, at: 4, column: 4)
        let idx = Board.index(row: 4, column: 4)
        #expect(grid[idx] == 0)

        // Peer에서 7이 제거됨
        let bit7 = CandidateGrid.bit(for: 7)
        for peerIdx in Board.peers(row: 4, column: 4) {
            #expect(grid[peerIdx] & bit7 == 0)
        }
    }

    // MARK: - Naked Single 감지 테스트

    @Test func nakedSingleDetection() {
        var grid = CandidateGrid(board: Board.empty())
        // 셀 0의 후보를 3만 남김
        grid[0] = CandidateGrid.bit(for: 3)
        #expect(grid.nakedSingle(at: 0) == 3)
    }

    @Test func noNakedSingleForMultipleCandidates() {
        let grid = CandidateGrid(board: Board.empty())
        #expect(grid.nakedSingle(at: 0) == nil)
    }

    @Test func noNakedSingleForZeroMask() {
        var grid = CandidateGrid(board: Board.empty())
        grid[0] = 0
        #expect(grid.nakedSingle(at: 0) == nil)
    }
}
