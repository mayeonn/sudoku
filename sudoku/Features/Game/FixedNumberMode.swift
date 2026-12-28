// FixedNumberMode.swift
// sudoku
//
// REQUIREMENTS 02의 "Long Press 고정 입력 모드" 상태를 표현하는 순수 값 타입.
//
// 설계 경계:
// - 이 타입은 UI를 그리지 않고 게임 규칙(보드 배치)도 알지 않는다.
// - 상태 전이는 부수효과 없는 순수 함수로만 이뤄지며 GameView가 소유·호출한다.
// - NumberPadView는 이 전이를 알지 못하고 onTap/onLongPress 콜백만 올린다.
//   전이 해석은 상위(GameView)의 책임이다.
//
// REQUIREMENTS 02의 전이 표(5개):
//   | 액션               | 결과                          |
//   | 숫자 Long Press    | 해당 숫자 고정 모드 진입      |
//   | 같은 숫자 Long Press| 고정 모드 유지                |
//   | 같은 숫자 탭       | 고정 모드 해제                |
//   | 다른 숫자 탭       | 고정 모드 해제 + 그 숫자로 전환|
//   | 다른 숫자 Long Press| 고정 모드 유지 + 그 숫자로 전환|

// MARK: - InputMode

/// 숫자 입력이 확정 숫자인지 연필(메모)인지를 나타내는 모드.
/// 고정 숫자(FixedNumberMode)와 독립적으로 조합할 수 있어 별도 타입으로 둔다.
enum InputMode: Sendable, Equatable {
    case normal
    case pencil

    /// 연필 모드 여부. UI 컴포넌트에는 이 Bool만 주입한다.
    var isPencil: Bool { self == .pencil }

    /// normal ↔ pencil 토글.
    func toggled() -> InputMode {
        self == .pencil ? .normal : .pencil
    }
}

// MARK: - FixedNumberMode

/// 숫자 패드 고정 입력 모드의 상태.
/// - inactive: 고정 모드가 아님.
/// - active(number): number(1~9)가 고정된 상태.
enum FixedNumberMode: Sendable, Equatable {
    case inactive
    case active(number: Int)

    /// 현재 고정된 숫자. 비활성 상태면 nil.
    var fixedNumber: Int? {
        switch self {
        case .inactive: return nil
        case .active(let number): return number
        }
    }

    /// 고정 모드 활성 여부.
    var isActive: Bool {
        if case .active = self { return true }
        return false
    }
}

// MARK: - 순수 전이 함수

extension FixedNumberMode {

    /// 숫자 버튼 탭에 대한 전이.
    ///
    /// - 같은 숫자 탭: 고정 모드 해제(inactive).
    /// - 다른 숫자 탭: 고정 모드 해제(inactive). (그 숫자로 "입력"은 상위가 처리하며 모드는 해제된다.)
    /// - 비활성에서 탭: 전이 없음(inactive 유지). 단순 숫자 입력이므로 모드는 그대로.
    ///
    /// - Parameter number: 탭된 숫자(1~9).
    /// - Returns: 전이 후 모드.
    func afterTap(number: Int) -> FixedNumberMode {
        switch self {
        case .inactive:
            // 비활성 상태에서의 탭은 일반 입력이며 모드에 영향을 주지 않는다.
            return .inactive
        case .active(let current):
            // 같은 숫자든 다른 숫자든, 탭은 고정 모드를 해제한다.
            // "다른 숫자로 전환"은 해제된 결과(inactive)이며 실제 입력 숫자는 상위가 사용한다.
            _ = current
            return .inactive
        }
    }

    /// 숫자 버튼 Long Press에 대한 전이.
    ///
    /// - 비활성에서 Long Press: 해당 숫자 고정 모드 진입.
    /// - 같은 숫자 Long Press: 고정 모드 유지(active 그대로).
    /// - 다른 숫자 Long Press: 고정 모드 유지 + 그 숫자로 전환(active(number)).
    ///
    /// - Parameter number: Long Press된 숫자(1~9).
    /// - Returns: 전이 후 모드.
    func afterLongPress(number: Int) -> FixedNumberMode {
        // 어떤 경우든 결과는 그 숫자로 고정된 active 상태이다.
        // (진입/유지/전환이 모두 active(number)로 수렴한다.)
        .active(number: number)
    }
}
