// HintPage.swift
// sudoku
//
// 힌트 바텀 시트의 페이지 단계.
//
// 이 타입을 View 파일에서 분리해 둔 이유:
// 페이지 전이 규칙은 `GameViewModel.HintSession`이 소유하고 `HintBottomSheetView`는
// 값으로 받아 그리기만 한다(3단계 이후 Game 하위 뷰의 공통 관례). 타입 선언이 View 파일에
// 있으면 ViewModel이 View 파일에 의존하는 방향 역전이 생기므로, 두 계층이 공유하는
// 이 값 타입만 독립 파일로 둔다.
//
// 페이지가 3개 이상으로 늘어나면 `next`/`previous` 전이를 이 타입의 메서드로 옮기는 것이
// 자연스럽다. 지금은 두 단계뿐이라 ViewModel의 두 콜백(handleHintNext/Back)으로 충분하다.

/// 힌트 시트의 페이지 단계.
/// - principle: 1페이지. 기법 이름 + 원리 설명 + "다음".
/// - conclusion: 2페이지. 정답 설명 + "적용" / "이전".
enum HintPage: Sendable, Equatable {
    case principle
    case conclusion
}
