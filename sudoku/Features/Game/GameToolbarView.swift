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

    /// 남은 힌트 개수(배지 표시용).
    /// 힌트 지급/소모 정책은 5단계 책임이며 여기서는 주입값으로 표시만 한다.
    var hintCount: Int = 0

    /// 힌트 버튼 활성 여부(표시용). 상위(`GameViewModel.canUseHint`)가 판단한 결과를 그대로 받는다.
    ///
    /// 잔여 개수(`hintCount`)로 직접 판단하지 않는 이유: 잔여가 남아 있어도 열 수 없는 상태
    /// (해석 중, 시트가 이미 열림, 판 종료)가 있다. 개수만 보면 그 상태에서 버튼이 활성인데
    /// 탭이 조용히 삼켜진다. 게이트와 버튼 상태를 한 값에 묶어 어긋날 수 없게 한다.
    var isHintEnabled: Bool = true

    /// 힌트를 열 수 없었음을 알리는 틱(`unavailable` 경로). 증가할 때마다 힌트 아이콘이 한 번 튄다.
    ///
    /// 이 경로는 힌트를 소모하지 않아 버튼이 계속 활성이고 시트도 강조도 뜨지 않으므로,
    /// 신호가 없으면 "버튼이 고장났다"로 읽힌다. 상위가 경고 햅틱도 울리지만 햅틱은 설정에서
    /// 끌 수 있어 그 설정에서는 관측 가능한 반응이 0이 된다. 새 UI 배관(토스트·안내 문구)을
    /// 만들지 않고 기존 아이콘에 심볼 효과만 얹어 시각 신호를 확보한다.
    var hintUnavailableTick: Int = 0

    var onUndo: () -> Void = {}
    var onErase: () -> Void = {}
    var onTogglePencil: () -> Void = {}
    var onHint: () -> Void = {}

    var body: some View {
        HStack(spacing: 12) {
            GameToolButton(
                label: Text("game.tool.undo"),
                systemImage: "arrow.uturn.backward",
                identifier: "tool_undo",
                isActive: false,
                action: onUndo
            )
            .disabled(!canUndo)

            GameToolButton(
                label: Text("game.tool.erase"),
                systemImage: "eraser",
                identifier: "tool_erase",
                isActive: false,
                action: onErase
            )

            GameToolButton(
                label: Text("game.tool.pencil"),
                systemImage: "pencil.and.scribble",
                identifier: "tool_pencil",
                isActive: isPencilMode,
                action: onTogglePencil
            )

            GameToolButton(
                label: Text(String(localized: "game.tool.hint \(max(hintCount, 0))")),
                systemImage: "bolt",
                identifier: "tool_hint",
                isActive: false,
                symbolBounceTrigger: hintUnavailableTick,
                action: onHint
            )
            .disabled(!isHintEnabled)
        }
        .padding(.horizontal, 8)
    }
}

/// 네 도구가 같은 아이콘 크기·라벨 위계·활성 표현을 공유하게 하는 게임 전용 컴포넌트.
private struct GameToolButton: View {
    /// 라벨은 이미 조립된 `Text`로 받는다. 힌트 버튼은 잔여 개수를 끼운 복수형 문안이 필요한데,
    /// 그 조립을 호출부가 현지화 키로 처리하고 여기선 그릴 뿐이다(개수 포매팅을 뷰에 넣지 않는다).
    let label: Text
    let systemImage: String
    let identifier: String
    let isActive: Bool
    var symbolBounceTrigger = 0
    let action: () -> Void

    @Environment(\.gameTypography) private var typography

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(typography.toolIcon)
                    .symbolRenderingMode(.monochrome)
                    .frame(width: typography.toolIconFrame.width, height: typography.toolIconFrame.height)
                    .symbolEffect(.bounce, options: .nonRepeating, value: symbolBounceTrigger)
                label
                    .font(typography.toolLabel)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .foregroundStyle(isActive ? AppPalette.accent : Color.primary)
            .background(
                isActive ? AppPalette.selectionFill : Color.clear,
                in: RoundedRectangle(cornerRadius: AppStyle.controlCornerRadius)
            )
            .overlay {
                RoundedRectangle(cornerRadius: AppStyle.controlCornerRadius)
                    .stroke(isActive ? AppPalette.accent : Color.clear, lineWidth: 1.5)
            }
        }
        .buttonStyle(GameToolbarPressStyle())
        .accessibilityIdentifier(identifier)
    }
}

/// `.plain`이 제거하던 버튼 외형은 유지하면서 touch-down 피드백만 명시한다.
/// 실제 action은 시스템 Button 계약대로 release에서 한 번 실행된다.
private struct GameToolbarPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

// MARK: - Preview

#Preview("게임 도구") {
    VStack(spacing: 24) {
        // undo 가능 + 힌트 있음.
        GameToolbarView(isPencilMode: false, canUndo: true, hintCount: 3, isHintEnabled: true)
        // undo 불가 + 힌트 없음(둘 다 disabled) + 연필 모드 on.
        GameToolbarView(isPencilMode: true, canUndo: false, hintCount: 0, isHintEnabled: false)
    }
    .padding()
}
