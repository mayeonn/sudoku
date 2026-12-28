// GameState.swift
// sudoku
//
// Runtime game state. This is intentionally not a SwiftData model.

import Foundation

struct GameState: Equatable {
    /// 판의 identity. 진행 저장과 완료 기록의 멱등 키. 매 판(재개 포함) 고정이며 새로 만들 때만
    /// 새 UUID를 받는다. 기존 `PuzzleProgress.id`·`GameRecord.id`가 이미 이 의미로 쓰이고
    /// 있었으므로(값 재작성 없이 의미만 재해석, 6-3b 합의) 여기 기본값도 새 UUID다.
    var attemptID: String
    /// 이번 판에 실제로 나온 변형 보드의 안정 SHA-256(81바이트 표현, `BoardIdentity`).
    /// 이전에는 이 필드가 `puzzleID`라는 이름으로 진행·기록의 멱등 키를 겸했으나,
    /// 뱅크 도입 후 같은 골격이 최대 5판에 재사용되므로 그 겸용이 깨진다. 이제 순수하게
    /// "이 판의 보드가 무엇이었는가"만 의미하고 멱등 키 역할은 attemptID로 옮겼다.
    var puzzleID: String
    /// 뱅크에서 나온 판이면 canonical 골격의 SHA-256(뱅크 항목 id와 동일).
    /// 테스트 fixture나 직접 생성 경로에서는 nil일 수 있다.
    var skeletonID: String?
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
    /// 각 칸의 확정 점수 원장(6-5). 플레이어가 정답으로 확정한 칸만 값을 갖고 나머지는 nil.
    ///
    /// **불변식**: `cellScores[i] != nil` ⟺ `values[i] == solutionBoard[i] && !isGiven[i]`.
    /// 정답 확정 순간 그 시점 경과초로 봉인한 칸점수가 들어가고, erase/undo로 `values[i]`가
    /// 정답이 아니게 되면 함께 nil이 된다(`BoardEdit`가 values와 같이 되돌린다). 판 점수는 이
    /// 배열의 합에서 오답 감산을 뺀 **파생값**이다 — 별도 누적 변수를 두지 않으므로 "입력→undo→
    /// 재입력" 파밍이 상태 모델에서 표현 불가능하다. `BoardEdit`에 포함되는 유일한 "점수" 상태다.
    var cellScores: [Int?]
    var errorIndices: Set<Int>
    var mistakeCount: Int
    var mistakeLimit: Int?
    /// 이 판에 동결된 오답 처리 정책(6-3b). `GameViewModel`이 별도로 소유하던 값을 옮겨왔다 —
    /// 설정이 바뀌어도 진행 중인 판은 시작 시점 정책을 유지해야 하고, 그 정책은 판의 상태다.
    var errorMode: GameErrorMode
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
        attemptID: String = UUID().uuidString,
        puzzleID: String = UUID().uuidString,
        skeletonID: String? = nil,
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
        cellScores: [Int?]? = nil,
        errorIndices: Set<Int> = [],
        mistakeCount: Int = 0,
        mistakeLimit: Int? = 3,
        errorMode: GameErrorMode = .immediate,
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
        if let cellScores { precondition(cellScores.count == 81) }
        self.attemptID = attemptID
        self.puzzleID = puzzleID
        self.skeletonID = skeletonID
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
        self.cellScores = cellScores ?? Array(repeating: nil, count: 81)
        self.errorIndices = errorIndices
        self.mistakeCount = mistakeCount
        self.mistakeLimit = mistakeLimit
        self.errorMode = errorMode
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
    static let freeHintAllowance = 5

    /// 지금 쓸 수 있는 무료 힌트 수. 툴바 배지에 그대로 표시된다.
    var remainingFreeHints: Int {
        max(Self.freeHintAllowance - hintsUsed, 0)
    }
}

extension GameState {
    /// 뱅크에서 서브된 판을 만든다. `puzzleID`는 실제 변형 보드의 안정 해시,
    /// `skeletonID`는 `generatedPuzzle.skeletonID`(뱅크 항목·canonical 골격 id)를 그대로 옮긴다.
    init(
        generatedPuzzle: PlayablePuzzle,
        requestedDifficulty: Difficulty,
        mistakeLimit: Int?,
        errorMode: GameErrorMode
    ) {
        let puzzleBoard = Board(cells: generatedPuzzle.puzzle.cells)
        self.init(
            puzzleID: BoardIdentity.sha256Hex(of: puzzleBoard),
            skeletonID: generatedPuzzle.skeletonID,
            requestedDifficulty: requestedDifficulty,
            difficulty: generatedPuzzle.difficulty,
            puzzleBoard: generatedPuzzle.puzzle.cells.map(\.value),
            solutionBoard: generatedPuzzle.solution.cells.map { $0.value! },
            mistakeLimit: mistakeLimit,
            errorMode: errorMode,
            requiresGuessing: generatedPuzzle.requiresGuessing
        )
    }
}
