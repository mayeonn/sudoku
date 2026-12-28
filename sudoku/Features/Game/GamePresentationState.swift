// GamePresentationState.swift
// sudoku

import Foundation

/// 강조 숫자와 그 숫자를 연필 메모로 포함한 칸은 같은 계산에서 함께 바뀐다.
/// optional 하나로 표현해 숫자 없이 칸만 남는 불가능한 표시 상태를 만들 수 없게 한다.
struct PencilMarkHighlight: Equatable {
    let number: Int
    let cellIndices: Set<Int>
}

/// 게임 보드와 입력 컨트롤이 함께 소비하는 불변 projection.
/// 도메인 `GameState`의 저장 구조와 View의 관찰 구조를 분리해, 새 필드가 추가돼도 호출자가
/// revision 신호를 수동으로 고르는 대신 이 projection의 값 변화가 갱신 범위를 결정한다.
struct GameBoardViewState: Equatable {
    let values: [Int?]
    let isGiven: [Bool]
    let pencilMarks: [Set<Int>]
    let inputMode: InputMode
    let fixedMode: FixedNumberMode
    let canUndo: Bool
    let hintCount: Int
    let remainingCounts: [Int: Int]
    let completedNumbers: Set<Int>
    let pencilMarkHighlight: PencilMarkHighlight?
    let renderStates: [CellRenderState]
    let canUseHint: Bool
    /// 활성 후보 제거 힌트의 칸별 미리보기(메모 없어도 제거 대상을 보드에 표시, 5-2).
    /// 세션 표시 상태이며 영속 메모와 섞지 않는다.
    let hintCandidatePreview: [Int: HintCandidatePreview]

    static let empty = GameBoardViewState(
        values: Array(repeating: nil, count: 81),
        isGiven: Array(repeating: false, count: 81),
        pencilMarks: Array(repeating: [], count: 81),
        inputMode: .normal,
        fixedMode: .inactive,
        canUndo: false,
        hintCount: 0,
        remainingCounts: Dictionary(uniqueKeysWithValues: (1...9).map { ($0, 9) }),
        completedNumbers: [],
        pencilMarkHighlight: nil,
        renderStates: Array(repeating: .normal, count: 81),
        canUseHint: false,
        hintCandidatePreview: [:]
    )

    init(
        state: GameState?,
        canUndo: Bool,
        canUseHint: Bool,
        numberHighlightEnabled: Bool,
        hintCandidatePreview: [Int: HintCandidatePreview] = [:]
    ) {
        guard let state else {
            self = .empty
            return
        }
        self.hintCandidatePreview = hintCandidatePreview

        values = state.values
        isGiven = state.isGiven
        pencilMarks = state.pencilMarks
        inputMode = state.inputMode
        fixedMode = state.fixedMode
        self.canUndo = canUndo
        hintCount = state.remainingFreeHints

        var placed = [Int: Int]()
        for value in state.values {
            if let value { placed[value, default: 0] += 1 }
        }
        remainingCounts = Dictionary(
            uniqueKeysWithValues: (1...9).map { ($0, max(9 - (placed[$0] ?? 0), 0)) }
        )
        completedNumbers = Set(
            (1...9).filter { number in
                (0..<81).filter { state.solutionBoard[$0] == number }.allSatisfy {
                    state.values[$0] == number
                }
            })
        let relatedIndices = Set(
            state.selectedIndices.flatMap { index in
                Board.peers(row: index / 9, column: index % 9)
            }
        )
        let sameNumberIndices: Set<Int>
        if numberHighlightEnabled, let number = state.highlightedNumber {
            sameNumberIndices = Set((0..<81).filter { state.values[$0] == number })
            pencilMarkHighlight = PencilMarkHighlight(
                number: number,
                cellIndices: Set(
                    (0..<81).filter {
                        state.values[$0] == nil && state.pencilMarks[$0].contains(number)
                    })
            )
        } else {
            sameNumberIndices = []
            pencilMarkHighlight = nil
        }
        renderStates = CellRenderState.resolveBoard(
            selectedIndices: state.selectedIndices,
            relatedIndices: relatedIndices,
            sameNumberIndices: sameNumberIndices,
            hintHighlight: state.hintHighlight,
            errorIndices: state.errorIndices
        )
        self.canUseHint = canUseHint
    }

    private init(
        values: [Int?],
        isGiven: [Bool],
        pencilMarks: [Set<Int>],
        inputMode: InputMode,
        fixedMode: FixedNumberMode,
        canUndo: Bool,
        hintCount: Int,
        remainingCounts: [Int: Int],
        completedNumbers: Set<Int>,
        pencilMarkHighlight: PencilMarkHighlight?,
        renderStates: [CellRenderState],
        canUseHint: Bool,
        hintCandidatePreview: [Int: HintCandidatePreview]
    ) {
        self.values = values
        self.isGiven = isGiven
        self.pencilMarks = pencilMarks
        self.inputMode = inputMode
        self.fixedMode = fixedMode
        self.canUndo = canUndo
        self.hintCount = hintCount
        self.remainingCounts = remainingCounts
        self.completedNumbers = completedNumbers
        self.pencilMarkHighlight = pencilMarkHighlight
        self.renderStates = renderStates
        self.canUseHint = canUseHint
        self.hintCandidatePreview = hintCandidatePreview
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
