// CellRenderState.swift
// sudoku
//
// 스도쿠 그리드의 각 셀이 "어떤 스타일로 그려질지"를 나타내는 순수 렌더 상태.
//
// 설계 경계:
// - 이 타입은 UI 렌더링에만 사용되며 입력 모드/게임 규칙/고정 숫자를 알지 않는다.
// - 최종 상태 배열은 GameView가 `resolve(...)` 순수 함수로 계산해 SudokuGridView에 값으로 주입한다.
// - SudokuGridView는 이 enum을 스타일(색상 등)로 매핑만 하며 우선순위 판단을 하지 않는다.
//
// 3단계에서는 4단계 GameState/GameViewModel 책임을 선점하지 않기 위해
// 상태 결정에 필요한 입력을 값 타입으로만 받는다.

import SwiftUI

// MARK: - CellRenderState

/// 한 셀의 렌더 상태. 우선순위가 높은 순서대로 case를 나열하지는 않지만,
/// 실제 우선순위 판단은 `resolve(...)`가 담당한다.
///
/// 우선순위(합의된 디자인 결정):
/// error > selected > hintTarget > sameNumber > related > normal
///
/// - normal: 기본 상태.
/// - related: 선택된 셀과 같은 행/열/박스에 속해 강조되는 셀.
/// - sameNumber: 현재 강조 중인 숫자와 같은 값을 가진 셀.
/// - hintTarget: 힌트가 지목한 대상 셀.
/// - selected: 사용자가 현재 선택한 셀.
/// - error: 규칙 위반(오답) 셀.
enum CellRenderState: Sendable, Equatable {
    case normal
    case related
    case sameNumber
    case hintTarget
    case selected
    case error

    /// 우선순위 값. 클수록 높은 우선순위이며 최종 상태로 선택된다.
    /// error(5) > selected(4) > hintTarget(3) > sameNumber(2) > related(1) > normal(0)
    var priority: Int {
        switch self {
        case .normal: return 0
        case .related: return 1
        case .sameNumber: return 2
        case .hintTarget: return 3
        case .selected: return 4
        case .error: return 5
        }
    }
}

// MARK: - 우선순위 결정 순수 함수

extension CellRenderState {

    /// 한 셀의 여러 후보 상태 중 우선순위가 가장 높은 상태를 반환한다.
    /// 후보가 비어 있으면 `.normal`을 반환한다.
    ///
    /// 이 함수는 부수효과가 없는 순수 함수이므로 단독으로 테스트할 수 있다.
    static func resolve(_ candidates: [CellRenderState]) -> CellRenderState {
        candidates.max(by: { $0.priority < $1.priority }) ?? .normal
    }

    /// 게임 화면의 값들로부터 셀 하나의 최종 렌더 상태를 계산한다.
    ///
    /// - Parameters:
    ///   - index: 대상 셀의 flat index (0..<81, row-major).
    ///   - selectedIndices: 현재 선택된 셀 index 집합.
    ///   - relatedIndices: 선택 셀들과 같은 행/열/박스에 속해 강조할 index 집합.
    ///   - sameNumberIndices: 현재 강조 숫자와 같은 값을 가진 셀 index 집합.
    ///   - hintTargetIndices: 힌트 대상 셀 index 집합.
    ///   - errorIndices: 규칙 위반(오답) 셀 index 집합.
    /// - Returns: 우선순위에 따라 결정된 단일 렌더 상태.
    ///
    /// 우선순위(error > selected > hintTarget > sameNumber > related > normal)는
    /// 이 함수 안에서만 결정되며, SudokuGridView는 결과만 스타일로 매핑한다.
    static func resolve(
        index: Int,
        selectedIndices: Set<Int>,
        relatedIndices: Set<Int>,
        sameNumberIndices: Set<Int>,
        hintTargetIndices: Set<Int>,
        errorIndices: Set<Int>
    ) -> CellRenderState {
        var candidates: [CellRenderState] = [.normal]
        if relatedIndices.contains(index) { candidates.append(.related) }
        if sameNumberIndices.contains(index) { candidates.append(.sameNumber) }
        if hintTargetIndices.contains(index) { candidates.append(.hintTarget) }
        if selectedIndices.contains(index) { candidates.append(.selected) }
        if errorIndices.contains(index) { candidates.append(.error) }
        return resolve(candidates)
    }

    /// 81개 셀 전체의 렌더 상태 배열을 계산한다(row-major).
    /// SudokuGridView에 그대로 주입되는 값이다.
    static func resolveBoard(
        selectedIndices: Set<Int>,
        relatedIndices: Set<Int>,
        sameNumberIndices: Set<Int>,
        hintTargetIndices: Set<Int>,
        errorIndices: Set<Int>
    ) -> [CellRenderState] {
        (0..<81).map { index in
            resolve(
                index: index,
                selectedIndices: selectedIndices,
                relatedIndices: relatedIndices,
                sameNumberIndices: sameNumberIndices,
                hintTargetIndices: hintTargetIndices,
                errorIndices: errorIndices
            )
        }
    }
}
