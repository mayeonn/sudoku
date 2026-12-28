// AdBannerPlaceholderView.swift
// sudoku
//
// 게임 화면 최하단 광고 배너 슬롯.
//
// 설계 경계:
// - SDK를 연동하지 않고 고정 높이(50pt)의 빈 슬롯만 확보한다.
// - 퍼즐 영역이 광고 위치에 따라 밀리지 않도록 항상 같은 높이를 차지한다(REQUIREMENTS 09).

import SwiftUI

// MARK: - AdBannerPlaceholderView

struct AdBannerPlaceholderView: View {

    /// 표준 배너 높이(pt).
    static let bannerHeight: CGFloat = 50

    var body: some View {
        Rectangle()
            .fill(Color(.secondarySystemBackground))
            .frame(height: Self.bannerHeight)
            .overlay(
                Text("광고")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            )
            .ignoresSafeArea(edges: .bottom)
    }
}

// MARK: - Preview

#Preview("광고 영역") {
    AdBannerPlaceholderView()
}
