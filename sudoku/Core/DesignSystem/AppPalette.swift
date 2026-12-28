// AppPalette.swift
// sudoku

import SwiftUI
import UIKit

/// Accent asset과 iOS 의미색을 조합한 앱 팔레트.
/// 고정 의미색의 반투명 상태는 대비 증가 환경에서 alpha를 함께 올린다.
/// https://developer.apple.com/design/human-interface-guidelines/color
enum AppPalette {
    static let background = Color(uiColor: .systemBackground)
    static let cardSurface = Color(uiColor: .secondarySystemBackground)
    static let controlSurface = Color(uiColor: .secondarySystemFill)
    static let divider = Color(uiColor: .separator)

    /// 앱 accent의 단일 원천은 Asset Catalog의 AccentColor다.
    static let accent = Color.accentColor

    static let relatedFill = accent.opacity(0.08)
    static let sameNumberFill = adaptiveFill(
        base: { _ in .systemTeal },
        lightAlpha: 0.36,
        darkAlpha: 0.46,
        highContrastAlpha: 0.40
    )
    static let selectionFill = accent.opacity(0.24)
    static let errorFill = adaptiveFill(
        base: { _ in .systemRed },
        lightAlpha: 0.18,
        darkAlpha: 0.22,
        highContrastAlpha: 0.34
    )
    static let errorText = Color(uiColor: .systemRed)
    static let hintEvidenceFill = adaptiveFill(
        base: { _ in .systemYellow },
        lightAlpha: 0.15,
        darkAlpha: 0.18,
        highContrastAlpha: 0.28
    )
    static let hintTargetFill = adaptiveFill(
        base: { _ in .systemOrange },
        lightAlpha: 0.30,
        darkAlpha: 0.34,
        highContrastAlpha: 0.46
    )
    static let hintBorder = Color(uiColor: .systemOrange)

    static let pencilMarkHighlight = Color(
        uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor.cyan.resolvedColor(with: traits)
            }
            return UIColor(Color.accentColor).resolvedColor(with: traits)
        }
    )
    static let gridLine = Color(uiColor: .separator)
    static let gridBoxLine = adaptiveFill(
        base: { _ in .label },
        lightAlpha: 0.78,
        darkAlpha: 0.78,
        highContrastAlpha: 1
    )

    private static func adaptiveFill(
        base: @escaping (UITraitCollection) -> UIColor,
        lightAlpha: CGFloat,
        darkAlpha: CGFloat,
        highContrastAlpha: CGFloat
    ) -> Color {
        Color(
            uiColor: UIColor { traits in
                let alpha: CGFloat
                if traits.accessibilityContrast == .high {
                    alpha = highContrastAlpha
                } else {
                    alpha = traits.userInterfaceStyle == .dark ? darkAlpha : lightAlpha
                }
                return base(traits).resolvedColor(with: traits).withAlphaComponent(alpha)
            }
        )
    }
}
