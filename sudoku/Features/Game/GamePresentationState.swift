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
        canUseHint: false
    )

    init(
        state: GameState?,
        canUndo: Bool,
        canUseHint: Bool
    ) {
        guard let state else {
            self = .empty
            return
        }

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
        if let number = state.highlightedNumber {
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
        canUseHint: Bool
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
