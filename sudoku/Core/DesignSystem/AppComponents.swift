// AppComponents.swift
// sudoku

import SwiftUI

extension View {
    /// 홈·기록처럼 같은 정보 묶음을 보여 주는 표면. 도메인 상태는 알지 않는다.
    func appCard(padding: CGFloat = AppStyle.screenPadding) -> some View {
        self
            .padding(padding)
            .background(AppPalette.cardSurface, in: RoundedRectangle(cornerRadius: AppStyle.cardCornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: AppStyle.cardCornerRadius)
                    .stroke(AppPalette.divider, lineWidth: 0.75)
            }
    }
}
