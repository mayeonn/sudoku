// CellRenderStatePriorityTests.swift
// sudokuTests
//
// CellRenderState 우선순위 결정 순수 함수 테스트.
// 우선순위: error > selected > hintTarget > sameNumber > related > normal

import Testing
@testable import sudoku

struct CellRenderStatePriorityTests {

    // MARK: - priority 값 순서

    @Test func priorityOrderIsStrictlyDescending() {
        #expect(CellRenderState.error.priority > CellRenderState.selected.priority)
        #expect(CellRenderState.selected.priority > CellRenderState.hintTarget.priority)
        #expect(CellRenderState.hintTarget.priority > CellRenderState.sameNumber.priority)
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
    }

    @Test func errorBeatsEverything() {
        let all: [CellRenderState] = [.normal, .related, .sameNumber, .hintTarget, .selected, .error]
        #expect(CellRenderState.resolve(all) == .error)
    }

    // MARK: - resolve(index:...) 6단계 우선순위 전부

    @Test func resolveNormalWhenNoSetContainsIndex() {
        let state = CellRenderState.resolve(
            index: 0,
            selectedIndices: [],
            relatedIndices: [],
            sameNumberIndices: [],
            hintTargetIndices: [],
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
            hintTargetIndices: [],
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
            hintTargetIndices: [],
            errorIndices: []
        )
        #expect(state == .sameNumber)
    }

    @Test func resolveHintTargetBeatsSameNumber() {
        let state = CellRenderState.resolve(
            index: 5,
            selectedIndices: [],
            relatedIndices: [5],
            sameNumberIndices: [5],
            hintTargetIndices: [5],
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
            hintTargetIndices: [5],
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
            hintTargetIndices: [5],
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
            hintTargetIndices: [],
            errorIndices: []
        )
        #expect(states.count == 81)
        #expect(states[10] == .selected)
        #expect(states[11] == .related)
        #expect(states[0] == .normal)
    }
}
