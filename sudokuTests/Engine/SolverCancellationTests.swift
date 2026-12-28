// SolverCancellationTests.swift
// sudokuTests
//
// 6-3a: 이미 취소된 Task에서 Solver의 4개 공개 API가 빠른 반환 경로(완성 보드,
// 모순 보드, 논리 단계 없음)에서도 CancellationError를 내는지 검증한다.
// 실제 생성을 기다리지 않고, Task 본문 안에서 `withUnsafeCurrentTask { $0?.cancel() }`로
// 자기 자신을 취소한 직후 API를 호출해 검증한다.
//
// Agent B 리뷰 반영: 바깥에서 `Task { API 호출 }.cancel()`을 거는 이전 패턴은 unstructured
// Task의 본문이 `cancel()` 호출 전에 이미 실행을 시작할 수 있는 스케줄링 경합이 있었다
// (실측: 2000회 중 4회 관측). 자기 자신을 취소하는 방식은 취소 상태가 API 호출 **전에**
// 확정되므로 이 경합이 없다.

import Testing

@testable import sudoku

/// 현재 Task를 취소한다. 반환 시점에는 `Task.isCancelled`가 이미 true다.
private func cancelCurrentTask() {
    withUnsafeCurrentTask { $0?.cancel() }
}

struct SolverCancellationTests {

    /// 완성된(=빠른 반환) 보드. analyzeDifficulty가 0 step으로 즉시 solvedLogically를
    /// 내는 경로를 취소가 먼저 가로채는지 확인하는 fixture다.
    private func filledBoard() -> Board {
        let values = (0..<81).map { index -> Int in
            let (row, column) = (index / 9, index % 9)
            return ((row * 3 + row / 3 + column) % 9) + 1
        }
        return Board(cells: values.map { Cell(value: $0, isGiven: true) })
    }

    /// 모순 보드(같은 행에 같은 값). isConsistent가 false를 반환해
    /// solve/countSolutions/analyzeDifficulty가 사전 유효성 검사에서 즉시 끝내는 경로다.
    private func contradictoryBoard() -> Board {
        var cells = Array(repeating: Cell(), count: 81)
        cells[0] = Cell(value: 5, isGiven: true)
        cells[1] = Cell(value: 5, isGiven: true)
        return Board(cells: cells)
    }

    /// 논리 단계가 없는 완전 빈 보드. nextLogicalStep이 8기법 모두 실패하고 nil을
    /// 반환하는 경로다.
    private func emptyBoard() -> Board { Board.empty() }

    // MARK: - nextLogicalStep

    @Test func nextLogicalStepThrowsOnAlreadyCancelledTaskEvenForContradictoryBoard() async {
        let board = contradictoryBoard()
        let task = Task {
            cancelCurrentTask()
            return try Solver.nextLogicalStep(board: board)
        }
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    @Test func nextLogicalStepThrowsOnAlreadyCancelledTaskEvenWhenNoLogicalStepExists() async {
        let board = emptyBoard()
        let task = Task {
            cancelCurrentTask()
            return try Solver.nextLogicalStep(board: board)
        }
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    // MARK: - solve

    @Test func solveThrowsOnAlreadyCancelledTaskEvenForFilledBoard() async {
        let board = filledBoard()
        let task = Task {
            cancelCurrentTask()
            return try Solver.solve(board: board)
        }
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    @Test func solveThrowsOnAlreadyCancelledTaskEvenForContradictoryBoard() async {
        let board = contradictoryBoard()
        let task = Task {
            cancelCurrentTask()
            return try Solver.solve(board: board)
        }
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    // MARK: - countSolutions

    @Test func countSolutionsThrowsOnAlreadyCancelledTaskEvenForFilledBoard() async {
        let board = filledBoard()
        let task = Task {
            cancelCurrentTask()
            return try Solver.countSolutions(board: board)
        }
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    @Test func countSolutionsThrowsOnAlreadyCancelledTaskEvenForContradictoryBoard() async {
        let board = contradictoryBoard()
        let task = Task {
            cancelCurrentTask()
            return try Solver.countSolutions(board: board)
        }
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    // MARK: - analyzeDifficulty

    @Test func analyzeDifficultyThrowsOnAlreadyCancelledTaskEvenForFilledBoard() async {
        // 완성 보드는 findNextStep 호출 없이 0 step으로 즉시 solvedLogically를 내는 경로다.
        // 브리프 요구: analyzeDifficulty의 루프는 findNextStep 호출 전에 취소를 확인해야 하며,
        // 여기서는 진입 즉시 확인(사전 유효성 검사보다 먼저)이 이 경로를 가로챈다.
        let board = filledBoard()
        let task = Task {
            cancelCurrentTask()
            return try Solver.analyzeDifficulty(board: board)
        }
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    @Test func analyzeDifficultyThrowsOnAlreadyCancelledTaskEvenForContradictoryBoard() async {
        let board = contradictoryBoard()
        let task = Task {
            cancelCurrentTask()
            return try Solver.analyzeDifficulty(board: board)
        }
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    @Test func analyzeDifficultyThrowsOnAlreadyCancelledTaskEvenWhenNoLogicalStepExists() async {
        let board = emptyBoard()
        let task = Task {
            cancelCurrentTask()
            return try Solver.analyzeDifficulty(board: board)
        }
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    // MARK: - CancellationError는 다른 결과로 변환되지 않는다

    /// 취소를 searchExhausted나 nil로 변환하면 이 테스트가 실패한다 —
    /// #expect(throws:)는 정상 반환(그 값이 무엇이든)에서는 통과하지 않는다.
    @Test func cancellationIsNotDowngradedToSearchExhausted() async {
        let board = filledBoard()
        let task = Task {
            cancelCurrentTask()
            return try Solver.solve(board: board, nodeLimit: 1)
        }
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }
}
