// GameState.swift
// sudoku
//
// Runtime game state. This is intentionally not a SwiftData model.

import Foundation

struct GameState: Equatable {
    var puzzleID: String
    var requestedDifficulty: Difficulty
    var difficulty: Difficulty
    var puzzleBoard: [Int?]
    var solutionBoard: [Int]
    var values: [Int?]
    var isGiven: [Bool]
    var pencilMarks: [Set<Int>]
    var selectedIndices: Set<Int>
    var highlightedNumber: Int?
    var fixedMode: FixedNumberMode
    var inputMode: InputMode
    var hintTargetIndices: Set<Int>
    var errorIndices: Set<Int>
    var mistakeCount: Int
    var mistakeLimit: Int?
    var elapsedSeconds: Int
    /// 이 판에서 실제로 소모한 힌트 수(0에서 시작하는 누적값).
    /// "남은 개수"를 저장하지 않는 이유: 무료 지급량이 바뀌거나 9단계에서 광고 보상 힌트가
    /// 더해질 때 저장된 잔여값과 정책이 어긋난다. 잔여값은 remainingFreeHints로 파생한다.
    var hintsUsed: Int
    var requiresGuessing: Bool
    var isCompleted: Bool
    var isFailed: Bool
    var hasRecordedCompletion: Bool

    init(
        puzzleID: String = UUID().uuidString,
        requestedDifficulty: Difficulty,
        difficulty: Difficulty,
        puzzleBoard: [Int?],
        solutionBoard: [Int],
        values: [Int?]? = nil,
        isGiven: [Bool]? = nil,
        pencilMarks: [Set<Int>] = Array(repeating: [], count: 81),
        selectedIndices: Set<Int> = [],
        highlightedNumber: Int? = nil,
        fixedMode: FixedNumberMode = .inactive,
        inputMode: InputMode = .normal,
        hintTargetIndices: Set<Int> = [],
        errorIndices: Set<Int> = [],
        mistakeCount: Int = 0,
        mistakeLimit: Int? = 3,
        elapsedSeconds: Int = 0,
        hintsUsed: Int = 0,
        requiresGuessing: Bool,
        isCompleted: Bool = false,
        isFailed: Bool = false,
        hasRecordedCompletion: Bool = false
    ) {
        precondition(puzzleBoard.count == 81)
        precondition(solutionBoard.count == 81)
        precondition(pencilMarks.count == 81)
        self.puzzleID = puzzleID
        self.requestedDifficulty = requestedDifficulty
        self.difficulty = difficulty
        self.puzzleBoard = puzzleBoard
        self.solutionBoard = solutionBoard
        self.values = values ?? puzzleBoard
        self.isGiven = isGiven ?? puzzleBoard.map { $0 != nil }
        self.pencilMarks = pencilMarks
        self.selectedIndices = selectedIndices
        self.highlightedNumber = highlightedNumber
        self.fixedMode = fixedMode
        self.inputMode = inputMode
        self.hintTargetIndices = hintTargetIndices
        self.errorIndices = errorIndices
        self.mistakeCount = mistakeCount
        self.mistakeLimit = mistakeLimit
        self.elapsedSeconds = elapsedSeconds
        self.hintsUsed = hintsUsed
        self.requiresGuessing = requiresGuessing
        self.isCompleted = isCompleted
        self.isFailed = isFailed
        self.hasRecordedCompletion = hasRecordedCompletion
    }
}

extension GameState {
    /// 판당 무료로 제공되는 힌트 수.
    /// 9단계 광고 보상 힌트는 이 상수를 바꾸지 않고 `earnedHints` 같은 별도 누적값을
    /// remaining 계산식에 더하는 방식으로 흡수한다.
    static let freeHintAllowance = 1

    /// 지금 쓸 수 있는 무료 힌트 수. 툴바 배지에 그대로 표시된다.
    var remainingFreeHints: Int {
        max(Self.freeHintAllowance - hintsUsed, 0)
    }
}

extension GameState {
    init(generatedPuzzle: GeneratedPuzzle, requestedDifficulty: Difficulty, mistakeLimit: Int?) {
        self.init(
            requestedDifficulty: requestedDifficulty,
            difficulty: generatedPuzzle.difficulty,
            puzzleBoard: generatedPuzzle.puzzle.cells.map(\.value),
            solutionBoard: generatedPuzzle.solution.cells.map { $0.value! },
            mistakeLimit: mistakeLimit,
            requiresGuessing: generatedPuzzle.analysis.requiresGuessing
        )
    }
}
