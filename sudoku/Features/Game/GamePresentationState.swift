// GamePresentationState.swift
// sudoku

import Foundation

/// 강조 숫자와 그 숫자를 연필 메모로 포함한 칸은 같은 계산에서 함께 바뀐다.
/// optional 하나로 표현해 숫자 없이 칸만 남는 불가능한 표시 상태를 만들 수 없게 한다.
struct PencilMarkHighlight: Equatable {
    let number: Int
    let cellIndices: Set<Int>
}

/// 보드(그리드)만 소비하는 불변 projection.
/// 도메인 `GameState`의 저장 구조와 View의 관찰 구조를 분리해, 새 필드가 추가돼도 호출자가
/// revision 신호를 수동으로 고르는 대신 이 projection의 값 변화가 갱신 범위를 결정한다.
/// 조작부 상태는 `GameControlsViewState`로 분리해 연필 토글·힌트 해석 같은 조작부 변화가
/// 81칸 보드를 다시 그리지 않게 한다.
struct GameBoardViewState: Equatable {
    /// projection을 만드는 입력. 같으면 projection을 다시 만들지 않는다(타이머 tick, 한 입력 안의
    /// 반복 동기화). 배열은 저장 공간을 공유하면 비교가 즉시 끝나므로 키 비교 비용은 작다.
    struct Inputs: Equatable {
        let values: [Int?]
        let isGiven: [Bool]
        let pencilMarks: [Set<Int>]
        let selectedIndices: Set<Int>
        let highlightedNumber: Int?
        let hintHighlight: HintHighlight
        let errorIndices: Set<Int>
        let numberHighlightEnabled: Bool
        let hintCandidatePreview: [Int: HintCandidatePreview]

        init(
            state: GameState,
            numberHighlightEnabled: Bool,
            hintCandidatePreview: [Int: HintCandidatePreview]
        ) {
            values = state.values
            isGiven = state.isGiven
            pencilMarks = state.pencilMarks
            selectedIndices = state.selectedIndices
            highlightedNumber = state.highlightedNumber
            hintHighlight = state.hintHighlight
            errorIndices = state.errorIndices
            self.numberHighlightEnabled = numberHighlightEnabled
            self.hintCandidatePreview = hintCandidatePreview
        }
    }

    let values: [Int?]
    let isGiven: [Bool]
    let pencilMarks: [Set<Int>]
    let pencilMarkHighlight: PencilMarkHighlight?
    let renderStates: [CellRenderState]
    /// 활성 후보 제거 힌트의 칸별 미리보기(메모 없어도 제거 대상을 보드에 표시, 5-2).
    /// 세션 표시 상태이며 영속 메모와 섞지 않는다.
    let hintCandidatePreview: [Int: HintCandidatePreview]

    static let empty = GameBoardViewState(
        values: Array(repeating: nil, count: 81),
        isGiven: Array(repeating: false, count: 81),
        pencilMarks: Array(repeating: [], count: 81),
        pencilMarkHighlight: nil,
        renderStates: Array(repeating: .normal, count: 81),
        hintCandidatePreview: [:]
    )

    init(_ inputs: Inputs) {
        values = inputs.values
        isGiven = inputs.isGiven
        pencilMarks = inputs.pencilMarks
        hintCandidatePreview = inputs.hintCandidatePreview

        let relatedIndices = Set(
            inputs.selectedIndices.flatMap { index in
                Board.peers(row: index / 9, column: index % 9)
            }
        )
        let sameNumberIndices: Set<Int>
        if inputs.numberHighlightEnabled, let number = inputs.highlightedNumber {
            sameNumberIndices = Set((0..<81).filter { inputs.values[$0] == number })
            pencilMarkHighlight = PencilMarkHighlight(
                number: number,
                cellIndices: Set(
                    (0..<81).filter {
                        inputs.values[$0] == nil && inputs.pencilMarks[$0].contains(number)
                    })
            )
        } else {
            sameNumberIndices = []
            pencilMarkHighlight = nil
        }
        renderStates = CellRenderState.resolveBoard(
            selectedIndices: inputs.selectedIndices,
            relatedIndices: relatedIndices,
            sameNumberIndices: sameNumberIndices,
            hintHighlight: inputs.hintHighlight,
            errorIndices: inputs.errorIndices
        )
    }

    private init(
        values: [Int?],
        isGiven: [Bool],
        pencilMarks: [Set<Int>],
        pencilMarkHighlight: PencilMarkHighlight?,
        renderStates: [CellRenderState],
        hintCandidatePreview: [Int: HintCandidatePreview]
    ) {
        self.values = values
        self.isGiven = isGiven
        self.pencilMarks = pencilMarks
        self.pencilMarkHighlight = pencilMarkHighlight
        self.renderStates = renderStates
        self.hintCandidatePreview = hintCandidatePreview
    }
}

/// 툴바와 숫자패드가 소비하는 불변 projection. 보드와 관찰 단위를 나눈 이유는
/// `GameBoardViewState` 참조.
struct GameControlsViewState: Equatable {
    /// projection을 만드는 입력. 의미는 `GameBoardViewState.Inputs`와 같다.
    struct Inputs: Equatable {
        let values: [Int?]
        let solutionBoard: [Int]
        let inputMode: InputMode
        let fixedMode: FixedNumberMode
        let canUndo: Bool
        let hintCount: Int
        let canUseHint: Bool

        init(state: GameState, canUndo: Bool, canUseHint: Bool) {
            values = state.values
            solutionBoard = state.solutionBoard
            inputMode = state.inputMode
            fixedMode = state.fixedMode
            self.canUndo = canUndo
            hintCount = state.remainingFreeHints
            self.canUseHint = canUseHint
        }
    }

    let inputMode: InputMode
    let fixedMode: FixedNumberMode
    let canUndo: Bool
    let hintCount: Int
    let canUseHint: Bool
    let remainingCounts: [Int: Int]
    let completedNumbers: Set<Int>

    static let empty = GameControlsViewState(
        inputMode: .normal,
        fixedMode: .inactive,
        canUndo: false,
        hintCount: 0,
        canUseHint: false,
        remainingCounts: Dictionary(uniqueKeysWithValues: (1...9).map { ($0, 9) }),
        completedNumbers: []
    )

    init(_ inputs: Inputs) {
        inputMode = inputs.inputMode
        fixedMode = inputs.fixedMode
        canUndo = inputs.canUndo
        hintCount = inputs.hintCount
        canUseHint = inputs.canUseHint

        // 놓인 개수와 정답 칸 미완성 숫자를 한 번의 81칸 순회로 함께 구한다.
        var placed = [Int: Int]()
        var incomplete = Set<Int>()
        for index in 0..<81 {
            if let value = inputs.values[index] { placed[value, default: 0] += 1 }
            if inputs.values[index] != inputs.solutionBoard[index] {
                incomplete.insert(inputs.solutionBoard[index])
            }
        }
        remainingCounts = Dictionary(
            uniqueKeysWithValues: (1...9).map { ($0, max(9 - (placed[$0] ?? 0), 0)) }
        )
        completedNumbers = Set(1...9).subtracting(incomplete)
    }

    private init(
        inputMode: InputMode,
        fixedMode: FixedNumberMode,
        canUndo: Bool,
        hintCount: Int,
        canUseHint: Bool,
        remainingCounts: [Int: Int],
        completedNumbers: Set<Int>
    ) {
        self.inputMode = inputMode
        self.fixedMode = fixedMode
        self.canUndo = canUndo
        self.hintCount = hintCount
        self.canUseHint = canUseHint
        self.remainingCounts = remainingCounts
        self.completedNumbers = completedNumbers
    }
}

/// 타이머와 누적 점수처럼 헤더만 소비하는 projection.
struct GameHeaderViewState: Equatable {
    let mistakeCount: Int
    let mistakeLimit: Int?
    let elapsedTimeText: String
    let score: Int

    static let empty = GameHeaderViewState(
        mistakeCount: 0,
        mistakeLimit: nil,
        elapsedTimeText: "00:00",
        score: 0
    )
}

/// 완료와 실패를 하나의 상호 배타적인 결과 화면 값으로 투영한다.
/// 저장 상태를 그대로 View에 노출하지 않고, 실패에는 점수가 존재하지 않게 타입으로 제한한다.
struct GameResultPresentation: Equatable, Identifiable {
    enum Outcome: Equatable {
        case completed(finalScore: Int)
        case failed
    }

    let id: String
    let outcome: Outcome
    let difficulty: Difficulty
    let elapsedTimeText: String
    let mistakeCount: Int
    let mistakeLimit: Int?
    let hintCount: Int
    /// 이번 완료에서 축하할 상위 성취(없으면 nil). 완료 결과에서만 의미가 있고 실패에는 항상 nil.
    /// GameState만으로는 알 수 없는 값(저장 시점 비교 결과)이라 ViewModel이 finalize 신호로 채운다.
    let celebration: Celebration?

    init(
        id: String,
        outcome: Outcome,
        difficulty: Difficulty,
        elapsedTimeText: String,
        mistakeCount: Int,
        mistakeLimit: Int?,
        hintCount: Int,
        celebration: Celebration? = nil
    ) {
        self.id = id
        self.outcome = outcome
        self.difficulty = difficulty
        self.elapsedTimeText = elapsedTimeText
        self.mistakeCount = mistakeCount
        self.mistakeLimit = mistakeLimit
        self.hintCount = hintCount
        self.celebration = celebration
    }

    init?(state: GameState, celebration: Celebration? = nil) {
        guard state.isCompleted != state.isFailed else { return nil }

        id = state.attemptID
        outcome =
            state.isCompleted
            ? .completed(finalScore: ScoreCalculator.score(for: state))
            : .failed
        difficulty = state.difficulty
        elapsedTimeText = ElapsedTimeFormatter.string(seconds: state.elapsedSeconds)
        mistakeCount = state.mistakeCount
        mistakeLimit = state.mistakeLimit
        hintCount = state.hintsUsed
        // 실패 결과에는 축하 개념이 없다. 완료일 때만 외부에서 받은 신호를 반영한다.
        self.celebration = state.isCompleted ? celebration : nil
    }

    var mistakeText: String {
        guard let mistakeLimit else { return "\(mistakeCount)" }
        return "\(mistakeCount)/\(mistakeLimit)"
    }
}
