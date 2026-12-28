// CellRenderStatePriorityTests.swift
// sudokuTests
//
// CellRenderState 우선순위 결정 순수 함수 테스트.
// 우선순위: error > selected > hintTarget > hintEvidence > sameNumber > related > normal

import Testing

@testable import sudoku

struct CellRenderStatePriorityTests {

    // MARK: - priority 값 순서

    @Test func priorityOrderIsStrictlyDescending() {
        #expect(CellRenderState.error.priority > CellRenderState.selected.priority)
        #expect(CellRenderState.selected.priority > CellRenderState.hintTarget.priority)
        // hintEvidence는 hintTarget과 sameNumber **사이**에 들어간다.
        // 기존 쌍의 상대 순서는 하나도 바뀌지 않는다.
        #expect(CellRenderState.hintTarget.priority > CellRenderState.hintEvidence.priority)
        #expect(CellRenderState.hintEvidence.priority > CellRenderState.sameNumber.priority)
        #expect(CellRenderState.sameNumber.priority > CellRenderState.related.priority)
        #expect(CellRenderState.related.priority > CellRenderState.normal.priority)
    }

    // MARK: - resolve(candidates:)

    @Test func resolveEmptyReturnsNormal() {
        #expect(CellRenderState.resolve([]) == .normal)
    }

    @Test func resolvePicksHighestPriority() {
        #expect(CellRenderState.resolve([.normal, .related, .selected]) == .selected)
        #expect(CellRenderState.resolve([.related, .sameNumber]) == .sameNumber)
        #expect(CellRenderState.resolve([.hintTarget, .related, .sameNumber]) == .hintTarget)
        #expect(CellRenderState.resolve([.hintEvidence, .sameNumber, .related]) == .hintEvidence)
    }

    @Test func errorBeatsEverything() {
        let all: [CellRenderState] = [
            .normal, .related, .sameNumber, .hintEvidence, .hintTarget, .selected, .error,
        ]
        #expect(CellRenderState.resolve(all) == .error)
    }

    // MARK: - resolve(index:...) 7단계 우선순위 전부

    @Test func resolveNormalWhenNoSetContainsIndex() {
        let state = CellRenderState.resolve(
            index: 0,
            selectedIndices: [],
            relatedIndices: [],
            sameNumberIndices: [],
            hintHighlight: .empty,
            errorIndices: []
        )
        #expect(state == .normal)
    }

    @Test func resolveRelated() {
        let state = CellRenderState.resolve(
            index: 5,
            selectedIndices: [],
            relatedIndices: [5],
            sameNumberIndices: [],
            hintHighlight: .empty,
            errorIndices: []
        )
        #expect(state == .related)
    }

    @Test func resolveSameNumberBeatsRelated() {
        let state = CellRenderState.resolve(
            index: 5,
            selectedIndices: [],
            relatedIndices: [5],
            sameNumberIndices: [5],
            hintHighlight: .empty,
            errorIndices: []
        )
        #expect(state == .sameNumber)
    }

    /// **필수 순서**: 힌트 오픈은 `highlightedNumber`를 유지하고 근거 칸은 정의상 값이 놓인
    /// 칸이므로 `sameNumberIndices`와 겹칠 확률이 높다. `sameNumber`가 이기면 근거 강조가
    /// 조용히 사라진다.
    @Test func resolveHintEvidenceBeatsSameNumber() {
        let state = CellRenderState.resolve(
            index: 5,
            selectedIndices: [],
            relatedIndices: [5],
            sameNumberIndices: [5],
            hintHighlight: HintHighlight(targetIndices: [], evidenceIndices: [5]),
            errorIndices: []
        )
        #expect(state == .hintEvidence)
    }

    /// **필수 순서**: Hidden Pair는 제거 대상이 패턴 칸 자신이라 두 집합이 완전히 겹친다.
    /// 겹칠 때는 "어디가 답인지"가 이겨야 하고, 이 우선순위 기구가 그것을 처리하므로
    /// 기법별 특수 코드가 필요 없다.
    @Test func resolveHintTargetBeatsHintEvidence() {
        let state = CellRenderState.resolve(
            index: 5,
            selectedIndices: [],
            relatedIndices: [5],
            sameNumberIndices: [5],
            hintHighlight: HintHighlight(targetIndices: [5], evidenceIndices: [5]),
            errorIndices: []
        )
        #expect(state == .hintTarget)
    }

    @Test func resolveSelectedBeatsHintTarget() {
        let state = CellRenderState.resolve(
            index: 5,
            selectedIndices: [5],
            relatedIndices: [5],
            sameNumberIndices: [5],
            hintHighlight: HintHighlight(targetIndices: [5], evidenceIndices: [5]),
            errorIndices: []
        )
        #expect(state == .selected)
    }

    @Test func resolveErrorBeatsSelected() {
        let state = CellRenderState.resolve(
            index: 5,
            selectedIndices: [5],
            relatedIndices: [5],
            sameNumberIndices: [5],
            hintHighlight: HintHighlight(targetIndices: [5], evidenceIndices: [5]),
            errorIndices: [5]
        )
        #expect(state == .error)
    }

    // MARK: - resolveBoard

    @Test func resolveBoardReturns81States() {
        let states = CellRenderState.resolveBoard(
            selectedIndices: [10],
            relatedIndices: [11],
            sameNumberIndices: [],
            hintHighlight: .empty,
            errorIndices: []
        )
        #expect(states.count == 81)
        #expect(states[10] == .selected)
        #expect(states[11] == .related)
        #expect(states[0] == .normal)
    }

    /// 대상과 근거가 한 보드에 함께 그려진다(요구 결과 2의 렌더 쪽 단정).
    @Test func resolveBoardSeparatesHintTargetAndEvidence() {
        let states = CellRenderState.resolveBoard(
            selectedIndices: [],
            relatedIndices: [],
            sameNumberIndices: [],
            hintHighlight: HintHighlight(targetIndices: [0], evidenceIndices: [9, 18]),
            errorIndices: []
        )
        #expect(states[0] == .hintTarget)
        #expect(states[9] == .hintEvidence)
        #expect(states[18] == .hintEvidence)
        #expect(states[1] == .normal)
    }
}
