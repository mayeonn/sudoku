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
/// error > selected > hintTarget > hintEvidence > sameNumber > related > normal
///
/// - normal: 기본 상태.
/// - related: 선택된 셀과 같은 행/열/박스에 속해 강조되는 셀.
/// - sameNumber: 현재 강조 중인 숫자와 같은 값을 가진 셀.
/// - hintEvidence: 힌트 판정의 **근거**가 되는 셀(5-1단계).
/// - hintTarget: 힌트가 지목한 **대상** 셀.
/// - selected: 사용자가 현재 선택한 셀.
/// - error: 규칙 위반(오답) 셀.
enum CellRenderState: Sendable, Equatable {
    case normal
    case related
    case sameNumber
    case hintEvidence
    case hintTarget
    case selected
    case error

    /// 우선순위 값. 클수록 높은 우선순위이며 최종 상태로 선택된다.
    /// error(6) > selected(5) > hintTarget(4) > hintEvidence(3) > sameNumber(2) > related(1) > normal(0)
    ///
    /// `hintEvidence`를 `hintTarget`과 `sameNumber` **사이에** 끼운다. 기존 쌍의 상대 순서는
    /// 하나도 바꾸지 않는다.
    ///
    /// - `hintTarget > hintEvidence`가 필요한 이유: Hidden Pair는 제거 대상이 패턴 칸 자신이라
    ///   두 집합이 완전히 겹친다(`Solver.findHiddenPairInHouse`). 겹칠 때는 "어디가 답인지"가
    ///   이겨야 하고, 이 우선순위 기구가 겹침을 처리하므로 기법별 특수 코드가 필요 없다.
    /// - `hintEvidence > sameNumber`가 필요한 이유: 힌트 오픈은 `highlightedNumber`를 의도적으로
    ///   유지한다(`GameViewModel.finishHintResolution`). 근거 칸은 정의상 **값이 놓인 칸**이므로
    ///   강조 중인 숫자와 겹칠 확률이 높고, `sameNumber`가 이기면 근거 강조가 조용히 사라진다.
    var priority: Int {
        switch self {
        case .normal: return 0
        case .related: return 1
        case .sameNumber: return 2
        case .hintEvidence: return 3
        case .hintTarget: return 4
        case .selected: return 5
        case .error: return 6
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
    ///   - hintHighlight: 힌트 강조(대상 / 근거). 두 집합이 겹칠 수 있고 우선순위가 해소한다.
    ///   - errorIndices: 규칙 위반(오답) 셀 index 집합.
    /// - Returns: 우선순위에 따라 결정된 단일 렌더 상태.
    ///
    /// 우선순위(error > selected > hintTarget > hintEvidence > sameNumber > related > normal)는
    /// 이 함수 안에서만 결정되며, SudokuGridView는 결과만 스타일로 매핑한다.
    ///
    /// `hintHighlight`를 두 파라미터가 아니라 한 값 타입으로 받는 이유: 역할이 늘 때마다
    /// 이 함수와 `resolveBoard`, 그리고 두 호출부의 시그니처가 함께 늘어나는 것을 막는다.
    static func resolve(
        index: Int,
        selectedIndices: Set<Int>,
        relatedIndices: Set<Int>,
        sameNumberIndices: Set<Int>,
        hintHighlight: HintHighlight,
        errorIndices: Set<Int>
    ) -> CellRenderState {
        var candidates: [CellRenderState] = [.normal]
        if relatedIndices.contains(index) { candidates.append(.related) }
        if sameNumberIndices.contains(index) { candidates.append(.sameNumber) }
        if hintHighlight.evidenceIndices.contains(index) { candidates.append(.hintEvidence) }
        if hintHighlight.targetIndices.contains(index) { candidates.append(.hintTarget) }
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
        hintHighlight: HintHighlight,
        errorIndices: Set<Int>
    ) -> [CellRenderState] {
        (0..<81).map { index in
            resolve(
                index: index,
                selectedIndices: selectedIndices,
                relatedIndices: relatedIndices,
                sameNumberIndices: sameNumberIndices,
                hintHighlight: hintHighlight,
                errorIndices: errorIndices
            )
        }
    }
}
