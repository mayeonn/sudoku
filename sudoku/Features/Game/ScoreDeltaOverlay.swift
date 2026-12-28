// ScoreDeltaOverlay.swift
// sudoku
//
// 정답 칸 확정("+N")과 오답 감산("−N")을 머리 위에 띄우는 플로팅 피드백(6-5).
//
// ViewModel의 메모리 전용 `GameplayFeedbackEvent`를 트리거로만 쓴다 — 저장·undo·복원에서
// 재생되지 않는 성질을 그대로 상속한다. 셀 좌표를 쓰지 않고 헤더 아래 중앙에서 위로 사라지는
// 단일 라벨로 둔다(v1). 셀 위 정확한 위치 표시는 셀 geometry 배관이 필요해 범위를 넘는다.

import SwiftUI

/// 한 번의 점수 변화 연출. sequence로 같은 값이 연속해도 다시 발화한다.
private struct ScoreDelta: Equatable {
    let amount: Int  // 양수 = 득점, 음수 = 감산
    let sequence: Int
}

struct ScoreDeltaOverlay: View {
    let event: GameViewModel.GameplayFeedbackEvent

    @State private var active: ScoreDelta?
    @State private var visible = false

    var body: some View {
        ZStack {
            if let active {
                Text(label(for: active.amount))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(active.amount >= 0 ? AppPalette.accent : AppPalette.errorText)
                    .offset(y: visible ? -28 : 0)
                    .opacity(visible ? 0 : 1)
                    .id(active.sequence)
            }
        }
        .allowsHitTesting(false)
        .onChange(of: event) { _, newEvent in
            guard let delta = Self.delta(from: newEvent) else { return }
            active = delta
            visible = false
            withAnimation(.easeOut(duration: 0.7)) {
                visible = true
            }
        }
    }

    private func label(for amount: Int) -> String {
        amount >= 0 ? "+\(amount)" : "−\(abs(amount))"
    }

    /// 피드백 이벤트에서 점수 델타를 뽑는다. 득점·오답만 연출하고 나머지 kind는 무시한다.
    private static func delta(from event: GameViewModel.GameplayFeedbackEvent) -> ScoreDelta? {
        switch event.kind {
        case .scoreGain(let points):
            return ScoreDelta(amount: points, sequence: event.sequence)
        case .incorrectEntry(let penalty), .mistakeLimitReached(let penalty):
            return ScoreDelta(amount: -penalty, sequence: event.sequence)
        case .invalidAction:
            return nil
        }
    }
}
