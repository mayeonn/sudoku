// AppTypography.swift
// sudoku

import SwiftUI

/// 시스템 Dynamic Type 역할을 유지하면서 앱에서 반복되는 위계만 이름으로 고정한다.
enum AppTypography {
    static let primaryAction = Font.title3.weight(.semibold)
    static let sectionTitle = Font.headline
    static let metadata = Font.footnote.weight(.medium)
    static let toolIcon = Font.title3.weight(.medium)
    static let toolLabel = Font.caption2.weight(.medium)
}
