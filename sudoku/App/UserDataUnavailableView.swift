// UserDataUnavailableView.swift
// sudoku

import SwiftUI

/// 사용자 데이터 store를 열지 못했을 때의 전체 화면. 데이터가 삭제되지 않았음을 알리고 재시도를 제공한다.
struct UserDataUnavailableView: View {
    let onRetry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("storage.userData.unavailable.title", systemImage: "exclamationmark.triangle")
        } description: {
            Text("storage.userData.unavailable.message")
        } actions: {
            Button("common.retry", action: onRetry)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("user_data_retry")
        }
        .accessibilityIdentifier("user_data_unavailable")
    }
}

#Preview("사용자 데이터 열기 실패") {
    UserDataUnavailableView(onRetry: {})
}
