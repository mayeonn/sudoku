// GameTypography.swift
// sudoku

import SwiftUI

/// 게임 화면 문안 크기. 보드 숫자·메모는 칸 크기에 비례하므로 여기 두지 않는다.
///
/// regular 폭(iPad)에서는 헤더·툴바·숫자패드 컨테이너가 iPhone의 두 배 가까이 넓어져 같은 텍스트
/// 스타일이 작아 보이므로 한 단계 큰 스타일을 쓴다. 시스템 텍스트 스타일이라 Dynamic Type 비율은 유지된다.
/// `GameView`가 폭 등급으로 한 번 고르고, 조작부는 environment로, 힌트 표면은 값으로 받는다.
/// popover·시트 내부는 iPad에서도 compact 폭으로 보고되어 그 안에서 폭 등급을 다시 읽을 수 없다.
struct GameTypography {
    let headerTitle: Font
    let headerValue: Font
    let toolIcon: Font
    /// 아이콘 정렬용 고정 프레임. 아이콘 스타일을 키우면 함께 키워야 잘리지 않는다.
    let toolIconFrame: CGSize
    let toolLabel: Font
    let padDigit: Font
    let padCount: Font
    let hint: HintTypography

    static let compact = GameTypography(
        headerTitle: .caption2,
        headerValue: .headline.monospacedDigit(),
        toolIcon: .title3.weight(.medium),
        toolIconFrame: CGSize(width: 28, height: 24),
        toolLabel: .caption2.weight(.medium),
        padDigit: .title2.weight(.semibold),
        padCount: .caption2,
        hint: .compact
    )

    static let regular = GameTypography(
        headerTitle: .footnote,
        headerValue: .title3.weight(.semibold).monospacedDigit(),
        toolIcon: .title2.weight(.medium),
        toolIconFrame: CGSize(width: 36, height: 30),
        toolLabel: .footnote.weight(.medium),
        padDigit: .title.weight(.semibold),
        padCount: .footnote,
        hint: .regular
    )

    static func forWidth(_ horizontalSizeClass: UserInterfaceSizeClass?) -> GameTypography {
        horizontalSizeClass == .regular ? .regular : .compact
    }
}

extension EnvironmentValues {
    @Entry var gameTypography = GameTypography.compact
}
