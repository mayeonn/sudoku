// BoardEdit.swift
// sudoku
//
// undo(취소)로 되돌릴 수 있는 부분집합만 담는 값 타입.
//
// 왜 GameState 전체가 아니라 별도 타입인가:
// GameState 하나에 (a) 되돌릴 수 있는 보드/선택 상태와 (b) 판 단위 누적값
// (mistakeCount, elapsedSeconds, hintsUsed, isCompleted, isFailed,
// hasRecordedCompletion, mistakeLimit, puzzleID, 보드 정의)이 섞여 있다.
// undo가 `state = 전체 스냅샷`으로 교체하면 누적값까지 과거로 돌아가므로
// - 오답 제한을 undo로 우회할 수 있고(입력 시 스냅샷이 mistakeCount 증가보다 먼저 쌓인다)
// - undo마다 경과 시간이 되돌아가는
// 결함이 생긴다. 필드마다 max() 보정을 넣는 대신 되돌릴 대상 자체를 타입으로
// 좁혀서, 누적값이 undo 경로에서 아예 접근 불가능하게 만든다.
//
// 추가 이점: 이 타입은 Codable이 아니고 저장 포맷(GameStateSnapshot)과 무관하다.
// 따라서 undo가 영속화용 검증(restoreState()의 version·값 범위 검사)에 결합되지 않고,
// apply(to:)가 옵셔널을 반환하지 않으므로 "검증 실패로 undo가 조용히 무동작"이 되는
// 경로가 타입 수준에서 사라진다. 저장 포맷 버전이 올라가도 undo는 함께 깨지지 않는다.
//
// 필드 추가 기준: **되돌릴 수 있는 값만 추가한다.** 판당 한 번만 증가하거나
// 시간에 따라 단조 증가하는 값, 종료 상태, 퍼즐 정의는 여기에 넣지 않는다.
//
// cellScores(6-5)는 여기에 들어간다. 칸 점수는 values와 생사를 같이하는 **보드층 소유물**
// 이라 되돌려야 정합이 맞는다(값은 비었는데 점수는 남는 중간 상태가 없어야 한다). 오답 감산을
// 거는 mistakeCount는 "되돌리면 안 되는 누적값"이라 그대로 BoardEdit 밖에 있다 — 두 상태가
// 서로 다른 범주에 올바르게 배치된다.
//
// appliedHintSteps도 보드층이다. 후보 제거 힌트 Apply가 메모와 같은 트랜잭션으로
// 기록하고, undo가 메모만 되돌리면 솔버는 이미 지운 후보를 본 채로 다음 기법을 찾는다.

import Foundation

/// undo 스택 한 칸에 저장되는 되돌림 단위.
/// 이름에 Snapshot을 쓰지 않는다 — 저장 포맷(GameStateSnapshot)과 되돌림 단위를
/// 분리하는 것이 이 타입의 존재 목적이기 때문이다.
struct BoardEdit: Equatable {
    private let values: [Int?]
    private let pencilMarks: [Set<Int>]
    private let appliedHintSteps: [AppliedHintStep]
    private let cellScores: [Int?]
    private let errorIndices: Set<Int>
    private let selectedIndices: Set<Int>
    private let highlightedNumber: Int?
    private let fixedMode: FixedNumberMode
    private let inputMode: InputMode

    /// 현재 상태에서 되돌림 대상 필드만 복사한다.
    init(state: GameState) {
        values = state.values
        pencilMarks = state.pencilMarks
        appliedHintSteps = state.appliedHintSteps
        cellScores = state.cellScores
        errorIndices = state.errorIndices
        selectedIndices = state.selectedIndices
        highlightedNumber = state.highlightedNumber
        fixedMode = state.fixedMode
        inputMode = state.inputMode
    }

    /// 되돌림 대상 필드만 상태에 덮어쓴다.
    /// 이 타입에 존재하지 않는 누적값·종료 상태·퍼즐 정의는 그대로 유지된다.
    /// hintHighlight도 대상이 아니다 — 힌트 강조는 시트 세션이 소유하며
    /// 시트를 닫을 때 비워지므로 undo가 되살릴 값이 아니다.
    func apply(to state: inout GameState) {
        state.values = values
        state.pencilMarks = pencilMarks
        state.appliedHintSteps = appliedHintSteps
        state.cellScores = cellScores
        state.errorIndices = errorIndices
        state.selectedIndices = selectedIndices
        state.highlightedNumber = highlightedNumber
        state.fixedMode = fixedMode
        state.inputMode = inputMode
    }
}
