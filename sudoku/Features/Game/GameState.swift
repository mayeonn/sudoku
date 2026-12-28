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
    /// 열려 있는 힌트 시트의 강조. 역할별로 나뉘어 있다(대상 / 근거).
    ///
    /// **영속화되지 않는다.** `GameStateSnapshot`에 대응 필드가 없으므로
    /// "세션 없는 강조가 디스크에 남는다"는 상태가 타입 수준에서 표현 불가능하다.
    /// 5단계는 같은 결론을 `normalizedRestoredState`의 런타임 정규화로 지켰고,
    /// 5-1단계에서 근거 강조가 더해지면 그 보정이 필드마다 한 줄씩 늘어나므로
    /// 두 집합을 한 값 타입으로 묶고 저장 경로에서 뺐다.
    var hintHighlight: HintHighlight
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
    var completedAt: Date?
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
        hintHighlight: HintHighlight = .empty,
        errorIndices: Set<Int> = [],
        mistakeCount: Int = 0,
        mistakeLimit: Int? = 3,
        elapsedSeconds: Int = 0,
        hintsUsed: Int = 0,
        requiresGuessing: Bool,
        isCompleted: Bool = false,
        isFailed: Bool = false,
        completedAt: Date? = nil,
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
        self.hintHighlight = hintHighlight
        self.errorIndices = errorIndices
        self.mistakeCount = mistakeCount
        self.mistakeLimit = mistakeLimit
        self.elapsedSeconds = elapsedSeconds
        self.hintsUsed = hintsUsed
        self.requiresGuessing = requiresGuessing
        self.isCompleted = isCompleted
        self.isFailed = isFailed
        self.completedAt = completedAt
        self.hasRecordedCompletion = hasRecordedCompletion
    }
}

extension GameState {
    mutating func markCompleted(at date: Date) {
        guard !isCompleted, !isFailed else { return }
        isCompleted = true
        completedAt = date
    }
}

extension GameState {
    /// 판당 무료로 제공되는 힌트 수.
    /// 9단계 광고 보상 힌트는 이 상수를 바꾸지 않고 `earnedHints` 같은 별도 누적값을
    /// remaining 계산식에 더하는 방식으로 흡수한다.
    ///
    /// **임시 값**: 힌트 근거 제시(5-1단계)를 실기기에서 반복 확인하려고 1 → 5로 올렸다.
    /// 확정 정책은 판당 1개이므로 검증이 끝나면 1로 되돌린다.
    /// 이 상수에 의존하는 테스트는 값을 하드코딩하지 않고 `GameState.freeHintAllowance`를
    /// 기준으로 단정하므로, 되돌릴 때 테스트를 함께 고칠 필요는 없다.
    /// (`GameStateSnapshot.legacyV1FreeHintAllowance`는 v1 데이터의 의미를 동결하는
    /// 별개 상수이므로 여기 값과 무관하게 1로 유지한다.)
    static let freeHintAllowance = 5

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
