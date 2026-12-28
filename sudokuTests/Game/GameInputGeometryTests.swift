// GameInputGeometryTests.swift
// sudokuTests
//
// GameInputGeometry의 순수 hit-test와 탭/드래그 분류 로직 테스트.
// hit-test: corners 0/4/8/72/80, 외부 nil, 셀 경계 일관성, point==gridSize off-by-one.
// 분류: 이동 거리 임계값 경계.

import CoreGraphics
import Testing
@testable import sudoku

struct GameInputGeometryTests {

    // 테스트용 그리드 크기: 셀당 정확히 10pt.
    private let gridSize: CGFloat = 90
    private let cellSize: CGFloat = 10

    // MARK: - Grid hit-test 코너

    @Test func hitTestCornerTopLeftIsZero() {
        // 좌상단(0,0) → index 0.
        #expect(GameInputGeometry.index(at: CGPoint(x: 1, y: 1), gridSize: gridSize) == 0)
    }

    @Test func hitTestTopRightCornerIsEight() {
        // 우상단 행 0, 열 8 → index 8.
        #expect(GameInputGeometry.index(at: CGPoint(x: 85, y: 1), gridSize: gridSize) == 8)
    }

    @Test func hitTestMiddleTopIsFour() {
        // 행 0, 열 4 → index 4.
        #expect(GameInputGeometry.index(at: CGPoint(x: 45, y: 1), gridSize: gridSize) == 4)
    }

    @Test func hitTestBottomLeftCornerIs72() {
        // 행 8, 열 0 → index 72.
        #expect(GameInputGeometry.index(at: CGPoint(x: 1, y: 85), gridSize: gridSize) == 72)
    }

    @Test func hitTestBottomRightCornerIs80() {
        // 행 8, 열 8 → index 80.
        #expect(GameInputGeometry.index(at: CGPoint(x: 85, y: 85), gridSize: gridSize) == 80)
    }

    // MARK: - 그리드 외부는 nil

    @Test func hitTestNegativeIsNil() {
        #expect(GameInputGeometry.index(at: CGPoint(x: -1, y: 5), gridSize: gridSize) == nil)
        #expect(GameInputGeometry.index(at: CGPoint(x: 5, y: -1), gridSize: gridSize) == nil)
    }

    @Test func hitTestBeyondGridIsNil() {
        #expect(GameInputGeometry.index(at: CGPoint(x: 91, y: 5), gridSize: gridSize) == nil)
        #expect(GameInputGeometry.index(at: CGPoint(x: 5, y: 200), gridSize: gridSize) == nil)
    }

    // MARK: - point == gridSize off-by-one 차단

    @Test func hitTestExactBottomRightBoundaryIsNil() {
        // 정확히 (gridSize, gridSize)는 범위 밖 → nil. index 80이나 81이 되면 안 된다.
        #expect(GameInputGeometry.index(at: CGPoint(x: gridSize, y: gridSize), gridSize: gridSize) == nil)
    }

    @Test func hitTestExactRightEdgeIsNil() {
        // x == gridSize 는 밖.
        #expect(GameInputGeometry.index(at: CGPoint(x: gridSize, y: 5), gridSize: gridSize) == nil)
    }

    @Test func hitTestExactBottomEdgeIsNil() {
        // y == gridSize 는 밖.
        #expect(GameInputGeometry.index(at: CGPoint(x: 5, y: gridSize), gridSize: gridSize) == nil)
    }

    @Test func hitTestNeverExceeds80() {
        // 그리드 내 모든 유효 좌표에서 index는 0...80 범위에 든다(81 off-by-one 없음).
        var x: CGFloat = 0
        while x < gridSize {
            var y: CGFloat = 0
            while y < gridSize {
                if let index = GameInputGeometry.index(at: CGPoint(x: x, y: y), gridSize: gridSize) {
                    #expect(index >= 0)
                    #expect(index <= 80)
                }
                y += 0.5
            }
            x += 0.5
        }
    }

    // MARK: - 셀 경계 일관성

    @Test func hitTestCellBoundaryConsistency() {
        // 첫 셀 경계 바로 앞(9.99)은 열 0, 경계값(10.0)은 열 1.
        #expect(GameInputGeometry.index(at: CGPoint(x: 9.99, y: 1), gridSize: gridSize) == 0)
        #expect(GameInputGeometry.index(at: CGPoint(x: cellSize, y: 1), gridSize: gridSize) == 1)
    }

    @Test func hitTestZeroGridSizeIsNil() {
        #expect(GameInputGeometry.index(at: CGPoint(x: 0, y: 0), gridSize: 0) == nil)
    }

    // MARK: - 탭/드래그 분류

    @Test func classifyShortMovementIsTap() {
        let kind = GameInputGeometry.classifyGesture(
            start: CGPoint(x: 0, y: 0),
            current: CGPoint(x: 3, y: 3)  // 거리 ≈ 4.24 < 10
        )
        #expect(kind == .tap)
    }

    @Test func classifyLongMovementIsDrag() {
        let kind = GameInputGeometry.classifyGesture(
            start: CGPoint(x: 0, y: 0),
            current: CGPoint(x: 20, y: 0)  // 거리 20 >= 10
        )
        #expect(kind == .drag)
    }

    @Test func classifyExactThresholdIsDrag() {
        // 정확히 임계값(10)은 drag로 판정한다.
        let kind = GameInputGeometry.classifyGesture(
            start: CGPoint(x: 0, y: 0),
            current: CGPoint(x: 10, y: 0)
        )
        #expect(kind == .drag)
    }

    @Test func classifyJustBelowThresholdIsTap() {
        let kind = GameInputGeometry.classifyGesture(
            start: CGPoint(x: 0, y: 0),
            current: CGPoint(x: 9.9, y: 0)
        )
        #expect(kind == .tap)
    }

    @Test func classifyZeroMovementIsTap() {
        let kind = GameInputGeometry.classifyGesture(
            start: CGPoint(x: 5, y: 5),
            current: CGPoint(x: 5, y: 5)
        )
        #expect(kind == .tap)
    }

    // MARK: - 선택 집합 갱신(회귀 방지)

    @Test func tapReplacesSelection() {
        // 탭은 이전 선택을 버리고 단일 셀로 교체한다.
        let next = GameInputGeometry.updatedSelection(
            current: [10, 20, 30],
            action: .tap,
            index: 5
        )
        #expect(next == [5])
    }

    @Test func dragBeginReplacesSelection() {
        // 새 드래그의 첫 셀은 이전 선택을 버리고 그 셀로 새로 시작한다.
        let next = GameInputGeometry.updatedSelection(
            current: [10, 20],
            action: .dragBegin,
            index: 3
        )
        #expect(next == [3])
    }

    @Test func dragMoveAccumulatesSelection() {
        // 드래그가 이어지는 동안의 진입 셀은 기존 선택에 누적한다.
        let next = GameInputGeometry.updatedSelection(
            current: [3],
            action: .dragMove,
            index: 4
        )
        #expect(next == [3, 4])
    }

    @Test func tapThenSeparateDragDoesNotAccumulate() {
        // 회귀 재현 시나리오 1: 셀 A 탭 후, A와 무관한 B→C→D 드래그.
        // 결과 선택은 {B, C, D}여야 하며 A는 포함되지 않는다.
        var selection: Set<Int> = []
        selection = GameInputGeometry.updatedSelection(current: selection, action: .tap, index: 0)  // A
        #expect(selection == [0])

        // 새 드래그 시작(첫 셀 B) → 교체.
        selection = GameInputGeometry.updatedSelection(current: selection, action: .dragBegin, index: 40)  // B
        selection = GameInputGeometry.updatedSelection(current: selection, action: .dragMove, index: 41)   // C
        selection = GameInputGeometry.updatedSelection(current: selection, action: .dragMove, index: 42)   // D
        #expect(selection == [40, 41, 42])
        #expect(!selection.contains(0))
    }

    @Test func twoConsecutiveDragsDoNotAccumulate() {
        // 회귀 재현 시나리오 2: 첫 드래그(1,2) 후 두 번째 드래그(50,51).
        // 두 번째 드래그 결과는 이전 드래그 선택을 버리고 {50,51}이어야 한다.
        var selection: Set<Int> = []
        selection = GameInputGeometry.updatedSelection(current: selection, action: .dragBegin, index: 1)
        selection = GameInputGeometry.updatedSelection(current: selection, action: .dragMove, index: 2)
        #expect(selection == [1, 2])

        selection = GameInputGeometry.updatedSelection(current: selection, action: .dragBegin, index: 50)
        selection = GameInputGeometry.updatedSelection(current: selection, action: .dragMove, index: 51)
        #expect(selection == [50, 51])
    }
}
