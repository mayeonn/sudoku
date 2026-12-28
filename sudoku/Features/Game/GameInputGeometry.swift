// GameInputGeometry.swift
// sudoku
//
// SudokuGridView의 입력(탭/드래그)을 해석하는 데 필요한 순수 기하 로직을 모은 네임스페이스.
//
// 설계 경계:
// - 좌표/거리 기반의 부수효과 없는 순수 함수만 담는다. SwiftUI/View에 의존하지 않는다.
// - hit-test와 탭/드래그 분류는 둘 다 geometry/거리 기반이고 동일한 제스처 핸들러에서
//   함께 쓰이므로 응집도를 위해 한 파일로 통합한다.
// - 이 로직은 SudokuGridView가 호출해 flat index/제스처 종류만 상위로 콜백하도록 돕는다.
//   게임 규칙/입력 모드는 알지 않는다.

import CoreGraphics

// MARK: - GameInputGeometry

enum GameInputGeometry {

    /// 그리드 한 변의 셀 개수(9×9).
    static let cellCount = 9

    // MARK: - Grid hit-test

    /// 정사각형 그리드 안의 한 점(point)이 속한 셀의 flat index(0..<81, row-major)를 반환한다.
    /// 그리드 영역 밖이면 nil을 반환한다.
    ///
    /// off-by-one 방지 계약:
    /// - 유효 영역은 각 축에서 반열린 구간 `0..<gridSize`이다.
    /// - `point == gridSize`(정확히 하단/우측 경계)는 범위 밖으로 간주해 nil을 반환하며,
    ///   clamp하지 않는다. 따라서 row/column이 9가 되어 index가 81이 되는 off-by-one이 생기지 않는다.
    /// - 음수 좌표도 범위 밖(nil)이다.
    ///
    /// - Parameters:
    ///   - point: 그리드 로컬 좌표(원점은 그리드 좌상단).
    ///   - gridSize: 그리드 한 변의 픽셀 길이(정사각형). 0 이하이면 nil.
    /// - Returns: 셀 flat index 또는 nil.
    static func index(at point: CGPoint, gridSize: CGFloat) -> Int? {
        guard gridSize > 0 else { return nil }
        // 반열린 구간 [0, gridSize) 밖이면 nil. 경계값(gridSize)도 밖으로 처리.
        guard point.x >= 0, point.x < gridSize,
            point.y >= 0, point.y < gridSize
        else {
            return nil
        }

        let cellSize = gridSize / CGFloat(cellCount)
        // floor 결과는 [0, gridSize) 보장으로 인해 0...8 범위에 든다.
        let column = Int(point.x / cellSize)
        let row = Int(point.y / cellSize)

        // 부동소수 오차에 대한 방어적 상한 클램프: point.x/y < gridSize 가드가 있어도
        // gridSize가 9로 정확히 나누어지지 않는 부동소수일 때 근사 오차로 floor 결과가
        // 9가 될 여지를 완전히 배제하지 못하므로, 8로 고정해 index 81을 원천 차단한다.
        let safeRow = min(row, cellCount - 1)
        let safeColumn = min(column, cellCount - 1)

        return safeRow * cellCount + safeColumn
    }

    // MARK: - 탭/드래그 분류

    /// 제스처 판정 결과.
    /// - tap: 이동 거리가 임계값 미만.
    /// - drag: 이동 거리가 임계값 이상.
    enum GestureKind: Sendable, Equatable {
        case tap
        case drag
    }

    /// 탭/드래그를 나누는 이동 거리 임계값(pt). 구현 시작값으로 10pt를 고정한다.
    static let dragThreshold: CGFloat = 10

    /// 드래그 시작점(start)과 현재점(current) 사이의 이동 거리로 제스처 종류를 분류한다.
    ///
    /// - 이동 거리 < 임계값: `.tap`
    /// - 이동 거리 >= 임계값: `.drag`
    ///
    /// 임계값 경계(정확히 threshold)는 `.drag`로 판정한다.
    static func classifyGesture(
        start: CGPoint,
        current: CGPoint,
        threshold: CGFloat = dragThreshold
    ) -> GestureKind {
        let dx = current.x - start.x
        let dy = current.y - start.y
        let distance = (dx * dx + dy * dy).squareRoot()
        return distance >= threshold ? .drag : .tap
    }

    // MARK: - 선택 집합 갱신(순수)

    /// 셀 선택을 유발한 사용자 동작의 종류.
    /// - tap: 단일 셀 탭. 선택을 그 셀 하나로 교체한다.
    /// - dragBegin: 새 드래그의 첫 진입 셀. 이전 선택을 버리고 그 셀로 새로 시작한다.
    /// - dragMove: 드래그가 이어지는 동안의 추가 진입 셀. 기존 선택에 누적한다.
    enum SelectionAction: Sendable, Equatable {
        case tap
        case dragBegin
        case dragMove
    }

    /// 현재 선택 집합에 사용자 동작을 적용해 다음 선택 집합을 계산한다(순수 함수).
    ///
    /// 회귀 방지 계약:
    /// - `.tap`과 `.dragBegin`은 이전 선택을 버리고 대상 index 하나로 새로 시작한다.
    ///   따라서 (탭 후 별도 드래그) 또는 (연속된 두 드래그)에서 이전 선택이 잘못 누적되지 않는다.
    /// - `.dragMove`만 기존 선택에 누적한다.
    ///
    /// - Parameters:
    ///   - current: 현재 선택 집합.
    ///   - action: 적용할 동작.
    ///   - index: 동작 대상 셀 flat index.
    /// - Returns: 다음 선택 집합.
    static func updatedSelection(
        current: Set<Int>,
        action: SelectionAction,
        index: Int
    ) -> Set<Int> {
        switch action {
        case .tap, .dragBegin:
            return [index]
        case .dragMove:
            var next = current
            next.insert(index)
            return next
        }
    }
}
