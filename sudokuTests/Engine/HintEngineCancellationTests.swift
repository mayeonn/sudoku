// HintEngineCancellationTests.swift
// sudokuTests
//
// 6-3a: HintEngine.resolve → Solver.nextLogicalStep 경로가 throwing으로 전환됐다.
// 이미 취소된 Task에서 resolve가 CancellationError를 내는지 확인한다("단발 호출이라
// 보류"는 승인된 합의 이탈이며 받아들이지 않는다는 브리프 요구를 고정한다).
//
// Agent B 리뷰 반영: Task 본문 안에서 자기 자신을 취소한 직후 API를 호출해, 바깥에서
// `Task { ... }.cancel()`을 거는 패턴의 스케줄링 경합(SolverCancellationTests 참조)을
// 제거한다.

import Testing

@testable import sudoku

/// 현재 Task를 취소한다. 반환 시점에는 `Task.isCancelled`가 이미 true다.
private func cancelCurrentTask() {
    withUnsafeCurrentTask { $0?.cancel() }
}

struct HintEngineCancellationTests {

    private func solvedValues() -> [Int] {
        (0..<81).map { index in
            let row = index / 9
            let column = index % 9
            return ((row * 3 + row / 3 + column) % 9) + 1
        }
    }

    @Test func resolveThrowsOnAlreadyCancelledTaskForLogicalStepBoard() async {
        let solution = solvedValues()
        var values: [Int?] = solution.map { Optional($0) }
        values[40] = nil
        let isGiven = values.map { $0 != nil }

        let task = Task {
            cancelCurrentTask()
            return try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)
        }
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    @Test func resolveThrowsOnAlreadyCancelledTaskEvenForMalformedInput() async {
        // 길이 불일치(malformed) 빠른 반환 경로도 취소 확인보다 나중에 검사돼야 한다.
        let task = Task {
            cancelCurrentTask()
            return try HintEngine.resolve(values: [], isGiven: [], solution: [])
        }
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    @Test func resolveThrowsOnAlreadyCancelledTaskForFullyFilledBoard() async {
        // 빈 칸이 없는 보드(unavailable 빠른 반환 경로)에서도 취소가 우선한다.
        let solution = solvedValues()
        let values: [Int?] = solution.map { Optional($0) }
        let isGiven = [Bool](repeating: false, count: 81)

        let task = Task {
            cancelCurrentTask()
            return try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution)
        }
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }
}
