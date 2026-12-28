// AppStyle.swift
// sudoku

import SwiftUI

/// 화면 사이에서 실제로 반복되는 형태 값만 공유한다.
enum AppStyle {
    static let screenPadding: CGFloat = 16
    static let cardCornerRadius: CGFloat = 14
    static let controlCornerRadius: CGFloat = 10

    /// 콘텐츠가 읽기 좋게 유지되는 가로 폭 상한.
    /// iPhone 폭에서는 화면이 더 좁아 영향이 없고, iPad처럼 넓은 화면에서만
    /// 콘텐츠가 끝까지 늘어나지 않고 가운데로 모이도록 하는 단일 기준값이다.
    /// 플레이 영역(정사각 보드 + 숫자패드)과 카드형 화면이 공통으로 쓴다.
    static let contentMaxWidth: CGFloat = 560
}
