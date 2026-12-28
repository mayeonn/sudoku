// GameStateSnapshot.swift
// sudoku
//
// Codable storage format for in-progress games.

import Foundation

struct GameStateSnapshot: Codable, Equatable {
    var version: Int
    var puzzleID: String
    var requestedDifficultyRaw: Int
    var difficultyRaw: Int
    var puzzleBoard: [Int?]
    var solutionBoard: [Int]
    var values: [Int?]
    var isGiven: [Bool]
    var pencilMarks: [[Int]]
    var selectedIndices: [Int]
    var highlightedNumber: Int?
    var fixedNumber: Int?
    var inputModeRaw: String
    var hintTargetIndices: [Int]
    var errorIndices: [Int]
    var mistakeCount: Int
    var mistakeLimit: Int?
    var elapsedSeconds: Int
    var hintCount: Int
    var requiresGuessing: Bool
    var isCompleted: Bool
    var isFailed: Bool
    var hasRecordedCompletion: Bool

    init(state: GameState) {
        version = 1
        puzzleID = state.puzzleID
        requestedDifficultyRaw = state.requestedDifficulty.rawValue
        difficultyRaw = state.difficulty.rawValue
        puzzleBoard = state.puzzleBoard
        solutionBoard = state.solutionBoard
        values = state.values
        isGiven = state.isGiven
        pencilMarks = state.pencilMarks.map { $0.sorted() }
        selectedIndices = state.selectedIndices.sorted()
        highlightedNumber = state.highlightedNumber
        fixedNumber = state.fixedMode.fixedNumber
        inputModeRaw = state.inputMode.isPencil ? "pencil" : "normal"
        hintTargetIndices = state.hintTargetIndices.sorted()
        errorIndices = state.errorIndices.sorted()
        mistakeCount = state.mistakeCount
        mistakeLimit = state.mistakeLimit
        elapsedSeconds = state.elapsedSeconds
        hintCount = state.hintCount
        requiresGuessing = state.requiresGuessing
        isCompleted = state.isCompleted
        isFailed = state.isFailed
        hasRecordedCompletion = state.hasRecordedCompletion
    }

    func restoreState() -> GameState? {
        guard
            version == 1,
            let requested = Difficulty(rawValue: requestedDifficultyRaw),
            let actual = Difficulty(rawValue: difficultyRaw),
            puzzleBoard.count == 81,
            solutionBoard.count == 81,
            values.count == 81,
            isGiven.count == 81,
            pencilMarks.count == 81,
            puzzleBoard.allSatisfy(Self.isValidOptionalNumber),
            solutionBoard.allSatisfy(Self.isValidNumber),
            values.allSatisfy(Self.isValidOptionalNumber),
            pencilMarks.allSatisfy({ $0.allSatisfy(Self.isValidNumber) }),
            selectedIndices.allSatisfy(Self.isValidIndex),
            hintTargetIndices.allSatisfy(Self.isValidIndex),
            errorIndices.allSatisfy(Self.isValidIndex),
            isGiven == puzzleBoard.map({ $0 != nil }),
            (0..<81).allSatisfy({ index in
                guard isGiven[index], let given = puzzleBoard[index] else { return true }
                return values[index] == given && solutionBoard[index] == given
            }),
            !isCompleted || (0..<81).allSatisfy({ values[$0] == solutionBoard[$0] }),
            errorIndices.allSatisfy({ index in
                guard let value = values[index] else { return false }
                return !isGiven[index] && value != solutionBoard[index]
            }),
            highlightedNumber.map(Self.isValidNumber) ?? true,
            fixedNumber.map(Self.isValidNumber) ?? true,
            inputModeRaw == "normal" || inputModeRaw == "pencil",
            mistakeCount >= 0,
            mistakeLimit.map({ $0 > 0 }) ?? true,
            elapsedSeconds >= 0,
            hintCount >= 0
        else { return nil }

        return GameState(
            puzzleID: puzzleID,
            requestedDifficulty: requested,
            difficulty: actual,
            puzzleBoard: puzzleBoard,
            solutionBoard: solutionBoard,
            values: values,
            isGiven: isGiven,
            pencilMarks: pencilMarks.map { Set($0) },
            selectedIndices: Set(selectedIndices),
            highlightedNumber: highlightedNumber,
            fixedMode: fixedNumber.map { .active(number: $0) } ?? .inactive,
            inputMode: inputModeRaw == "pencil" ? .pencil : .normal,
            hintTargetIndices: Set(hintTargetIndices),
            errorIndices: Set(errorIndices),
            mistakeCount: mistakeCount,
            mistakeLimit: mistakeLimit,
            elapsedSeconds: elapsedSeconds,
            hintCount: hintCount,
            requiresGuessing: requiresGuessing,
            isCompleted: isCompleted,
            isFailed: isFailed,
            hasRecordedCompletion: hasRecordedCompletion
        )
    }

    nonisolated private static func isValidIndex(_ index: Int) -> Bool {
        (0..<81).contains(index)
    }

    nonisolated private static func isValidNumber(_ number: Int) -> Bool {
        (1...9).contains(number)
    }

    nonisolated private static func isValidOptionalNumber(_ number: Int?) -> Bool {
        number.map(isValidNumber) ?? true
    }
}
