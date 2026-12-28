// UnsavedProgressBanner.swift
// sudoku
//
// 명시적 진행 저장이 실패한 동안 게임 화면 상단에 표시하는 비차단 안내. 저장이 성공하면
// `GameViewModel.hasUnsavedProgress`가 false가 되어 사라진다. 색상만으로 의미를 전달하지 않도록
// 아이콘과 문장을 함께 쓴다.

import SwiftUI

struct UnsavedProgressBanner: View {
    var body: some View {
        Label {
            Text("game.save.warning")
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppPalette.errorText)
        }
        .font(.footnote.weight(.medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, AppStyle.screenPadding)
        .padding(.vertical, 10)
        .background(AppPalette.cardSurface)
        .overlay(alignment: .bottom) {
            AppPalette.divider.frame(height: 0.5)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("unsaved_progress_banner")
    }
}

#Preview("저장 실패 안내") {
    UnsavedProgressBanner()
}
