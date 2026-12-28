// HintToastOverlay.swift
// sudoku
//
// 힌트를 제공할 수 없을 때(unavailable) 띄우는 중립 토스트(5-2).
//
// 트리거는 ViewModel의 `hintUnavailableTick`(메모리 전용 카운터)이다. ScoreDeltaOverlay와 같은
// "값 변화로 재생하는 플로팅 피드백" 패턴을 따른다 — 저장·undo·복원에서 재생되지 않는다.
//
// 문안은 **오답의 존재나 위치를 지목하지 않는다.** unavailable은 사실상 보드에 오답이 있을 때만
// 발생하지만, 그 사실을 노출하면 즉시 오답 모드를 끈 플레이어의 설정을 우회하게 되므로(5단계
// 불변식) 중립적으로 "지금은 제공할 수 없다 + 차감되지 않았다"만 말한다.

import SwiftUI

struct HintToastOverlay: View {
    /// unavailable이 발생할 때마다 증가하는 카운터. 0에서는 표시하지 않는다.
    let tick: Int

    @State private var shownTick = 0
    @State private var visible = false
    @State private var dismissTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            if visible {
                Text("hint.unavailable.toast")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        Capsule().fill(Color.black.opacity(0.82))
                    )
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .accessibilityIdentifier("hint_unavailable_toast")
            }
        }
        .allowsHitTesting(false)
        .onChange(of: tick) { _, newTick in
            guard newTick > 0, newTick != shownTick else { return }
            shownTick = newTick
            dismissTask?.cancel()
            withAnimation(.easeOut(duration: 0.25)) { visible = true }
            dismissTask = Task {
                try? await Task.sleep(for: .seconds(2.2))
                guard !Task.isCancelled else { return }
                withAnimation(.easeIn(duration: 0.25)) { visible = false }
            }
        }
    }
}
