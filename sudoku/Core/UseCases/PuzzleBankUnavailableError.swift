// PuzzleBankUnavailableError.swift
// sudoku
//
// 뱅크에 서브 가능한 후보가 없을 때(6-3b, 9-2절 "temporarilyUnavailable 경로")
// puzzleFactory가 던지는 오류. foreground 생성 fallback을 만들지 않고, GameViewModel이
// 이 오류를 일반 생성 실패와 구분된 문구로 표시한다.

nonisolated enum PuzzleBankUnavailableError: Error, Equatable {
    case temporarilyUnavailable
}
