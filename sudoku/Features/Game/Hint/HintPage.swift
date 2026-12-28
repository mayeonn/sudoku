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
// 5-1단계에서 근거 페이지가 추가되어 3단계가 되었으므로, 원래 주석이 예고한 대로
// `next`/`previous` 전이를 이 타입의 메서드로 옮겼다. 전이 **상태**(현재 페이지)의 소유는
// 여전히 `GameViewModel.HintSession`이다 — 이 타입은 전이 **규칙**만 갖는다.

/// 힌트 시트의 페이지 단계.
/// - principle: 1페이지. 기법 이름 + 원리(일반론) + "다음".
/// - evidence: 2페이지. **이 보드에서** 기법이 성립하는 근거 + "이전" / "다음".
/// - conclusion: 3페이지. 결론 + "적용" / "이전".
enum HintPage: Sendable, Equatable, CaseIterable {
    case principle
    case evidence
    case conclusion

    /// 다음 페이지. 마지막 페이지에서는 nil이다.
    ///
    /// `hasEvidence`를 인자로 받는 이유: 근거 페이지의 존재는 `HintResolution`의 파생값이고
    /// (정답 공개 경로에는 기법 근거가 없다), 두 호출자(`GameViewModel.handleHintNext`/`Back`)가
    /// 모두 resolution을 이미 손에 쥐고 있다. 즉 배선되는 플래그가 아니라 그 자리에서 읽는
    /// 파생값이다. 별도 흐름 타입을 만들지 않는 이유가 여기 있다 — 같은 전이표를 두 번 쓰게 된다.
    ///
    /// 버튼 표시 조건도 이 메서드에서 나온다(`next(hasEvidence:) != nil`).
    func next(hasEvidence: Bool) -> HintPage? {
        switch self {
        case .principle: return hasEvidence ? .evidence : .conclusion
        case .evidence: return .conclusion
        case .conclusion: return nil
        }
    }

    /// 이전 페이지. 첫 페이지에서는 nil이다.
    func previous(hasEvidence: Bool) -> HintPage? {
        switch self {
        case .principle: return nil
        case .evidence: return .principle
        case .conclusion: return hasEvidence ? .evidence : .principle
        }
    }
}
