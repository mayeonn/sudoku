// GameToolbarView.swift
// sudoku
//
// 게임 하단 툴바: 취소(undo) / 지우기 / 연필 / 힌트.
//
// 설계 경계(UI-only):
// - 표시용 상태(연필 모드 on/off, undo 가능 여부 등)만 값으로 받고,
//   각 동작을 개별 콜백으로 상위에 올린다. 게임 규칙은 알지 않는다.

import SwiftUI

// MARK: - GameToolbarView

struct GameToolbarView: View {

    /// 연필 모드 활성 여부(표시용).
    let isPencilMode: Bool

    /// undo 가능 여부(표시용). false면 취소 버튼 비활성.
    let canUndo: Bool

    /// 남은 힌트 개수(표시용). 0이면 힌트 버튼 비활성.
    /// 힌트 지급/소모 정책은 5단계 책임이며 여기서는 주입값으로 표시만 한다.
    var hintCount: Int = 0

    var onUndo: () -> Void = {}
    var onErase: () -> Void = {}
    var onTogglePencil: () -> Void = {}
    var onHint: () -> Void = {}

    var body: some View {
        HStack(spacing: 12) {
            toolbarButton(
                title: "취소",
                systemImage: "arrow.uturn.backward",
                identifier: "tool_undo",
                isActive: false,
                action: onUndo
            )
            .disabled(!canUndo)

            toolbarButton(
                title: "지우기",
                systemImage: "eraser",
                identifier: "tool_erase",
                isActive: false,
                action: onErase
            )

            toolbarButton(
                title: "연필",
                systemImage: isPencilMode ? "pencil.circle.fill" : "pencil",
                identifier: "tool_pencil",
                isActive: isPencilMode,
                action: onTogglePencil
            )

            toolbarButton(
                title: "힌트",
                systemImage: "lightbulb",
                identifier: "tool_hint",
                isActive: false,
                badge: "\(max(hintCount, 0))",
                action: onHint
            )
            .disabled(hintCount <= 0)
        }
        .padding(.horizontal, 8)
    }

    /// 아이콘 + 라벨 툴바 버튼. badge가 있으면 개수를 함께 표시한다.
    private func toolbarButton(
        title: String,
        systemImage: String,
        identifier: String,
        isActive: Bool,
        badge: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.title3)
                Text(badge.map { "\(title) \($0)" } ?? title)
                    .font(.caption2)
            }
            .frame(maxWidth: .infinity)
            .foregroundStyle(isActive ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.plain)
        // UI 테스트용 식별자.
        .accessibilityIdentifier(identifier)
    }
}

// MARK: - Preview

#Preview {
    VStack(spacing: 24) {
        // undo 가능 + 힌트 있음.
        GameToolbarView(isPencilMode: false, canUndo: true, hintCount: 3)
        // undo 불가 + 힌트 없음(둘 다 disabled) + 연필 모드 on.
        GameToolbarView(isPencilMode: true, canUndo: false, hintCount: 0)
    }
    .padding()
}
