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
    var hintCount: Int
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
        hintCount: Int = 1,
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
        self.hintCount = hintCount
        self.requiresGuessing = requiresGuessing
        self.isCompleted = isCompleted
        self.isFailed = isFailed
        self.hasRecordedCompletion = hasRecordedCompletion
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
