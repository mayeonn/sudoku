// SudokuPerformanceSignposts.swift
// sudoku
//
// 실기 Release의 게임 시작 지연과 해당 구간의 퍼즐 생성 호출을 Instruments에서 함께 본다.

import os

nonisolated enum PuzzleGenerationSource: String, Sendable {
    case backgroundRefill = "background-refill"
    case unspecified
}

nonisolated enum SudokuPerformanceSignposts {
    static let signposter = OSSignposter(
        subsystem: "com.mayeonn.sudoku",
        category: "PuzzlePerformance"
    )

    /// 터치 입력과 화면 상태 게시 사이의 지연을 퍼즐 생성 계측과 분리한다.
    static let inputSignposter = OSSignposter(
        subsystem: "com.mayeonn.sudoku",
        category: "InputLatency"
    )

    /// 생성기 호출자가 배경 보충인지 표시한다. 값이 `unspecified`인 생성이 `GameStart`와
    /// 겹치면 foreground/on-demand 생성 경로가 다시 들어온 회귀로 취급한다.
    @TaskLocal static var puzzleGenerationSource: PuzzleGenerationSource = .unspecified
}
