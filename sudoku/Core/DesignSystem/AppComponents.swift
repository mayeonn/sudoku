// AppComponents.swift
// sudoku

import SwiftUI

extension View {
    /// 콘텐츠를 읽기 좋은 폭(`AppStyle.contentMaxWidth`)으로 제한하고 가로 중앙에 모은다.
    /// iPhone에서는 화면이 더 좁아 사실상 full-width 그대로이고, iPad처럼 넓은 화면에서만
    /// 끝까지 늘어나지 않게 하는 iPad 대응의 단일 지점이다. 각 화면이 매직넘버로
    /// 폭을 반복 지정하지 않도록 이 modifier를 공유한다.
    /// - Parameter maxWidth: 상한 폭. 기본은 공유 기준값이며, 플레이 영역처럼 더 넓게
    ///   허용해야 하는 경우에만 호출부가 바꾼다.
    func readableContentWidth(_ maxWidth: CGFloat = AppStyle.contentMaxWidth) -> some View {
        frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
    }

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
