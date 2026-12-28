// sudoku

/// 게임 시작 경계가 난이도에 맞는 검증된 퍼즐을 비동기로 공급받는 계약.
typealias PuzzleFactory = @Sendable (Difficulty) async throws -> PlayablePuzzle
