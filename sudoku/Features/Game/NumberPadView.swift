// NumberPadView.swift
// sudoku
//
// 1~9 숫자 입력 패드.
//
// 설계 경계(UI-only):
// - 고정 모드 전이/게임 규칙을 알지 않는다. onTap/onLongPress로 숫자만 콜백한다.
// - 각 숫자의 "남은 개수"는 값으로 주입받아 표시만 한다.
// - 현재 고정된 숫자(pinnedNumber)도 값으로 주입받아 강조 표시만 한다.
//   어떤 숫자가 고정되는지 판단하는 책임은 상위(GameView)에 있다.
// - 완성된 숫자(completedNumbers)는 dimmed 처리하고 제스처를 붙이지 않아
//   tap/LongPress 콜백 자체가 발생하지 않게 한다.
//   **표시 개수와 완성 여부는 별도 입력이다.** 개수에서 완성을 파생시키면 오답이 섞여
//   표시가 0이 될 때 정답 칸이 남아 있는데도 입력이 막힌다(버그 픽스로 분리).
// - Long Press는 이 패드에만 존재한다(그리드에는 없음).
//
// 탭 / Long Press 분리(회귀 방지):
// - 숫자 버튼을 SwiftUI Button으로 만들고 LongPressGesture를 따로 붙이면,
//   Button의 tap 처리와 별도 recognizer가 경쟁해 동작이 불안정하다.
//   (Long Press가 성립한 뒤 tap까지 실행되거나, 반대로 Long Press가 아예 인식되지 않는다.)
//   두 콜백이 한 번의 누름에서 같이 올라가면 상위에서 afterLongPress(고정 진입) 직후
//   afterTap(고정 해제)이 적용되어 고정 모드가 즉시 풀린다.
// - 따라서 Button을 쓰지 않고, 하나의 배타 제스처(LongPress 우선, 실패 시 Tap)로
//   한 번의 누름에서 정확히 한 콜백만 발생하도록 보장한다.

import SwiftUI
import os

// MARK: - NumberPadView

struct NumberPadView: View {

    /// 각 숫자(1~9)의 남은 입력 가능 개수. 키가 없으면 0으로 간주. **표시 전용이다.**
    let remainingCounts: [Int: Int]

    /// 더 입력할 곳이 없는 숫자. dimmed + 입력 비활성 대상이다.
    /// `remainingCounts`에서 파생시키지 않고 따로 받는 이유는 파일 상단 주석 참조.
    var completedNumbers: Set<Int> = []

    /// 현재 고정 입력 모드로 선택된 숫자. nil이면 고정 모드가 아니다.
    /// 표시 전용이며 이 View는 전이 규칙을 알지 않는다.
    var pinnedNumber: Int?

    /// 숫자 탭 콜백(미완료 숫자에서만 발동).
    var onTap: (Int) -> Void = { _ in }

    /// 숫자 Long Press 콜백(미완료 숫자에서만 발동).
    var onLongPress: (Int) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...9, id: \.self) { number in
                NumberPadButton(
                    number: number,
                    remaining: remainingCounts[number] ?? 0,
                    isCompleted: completedNumbers.contains(number),
                    isPinned: pinnedNumber == number,
                    onTap: onTap,
                    onLongPress: onLongPress
                )
            }
        }
        .padding(.horizontal, 8)
    }
}

// MARK: - NumberPadButton

/// 숫자 버튼 하나. 한 번의 누름을 탭 또는 Long Press 중 하나로만 해석한다.
private struct NumberPadButton: View {

    /// Long Press 성립 기준 시간.
    private static let longPressDuration: TimeInterval = 0.3

    let number: Int
    let remaining: Int
    let isCompleted: Bool
    let isPinned: Bool
    let onTap: (Int) -> Void
    let onLongPress: (Int) -> Void

    /// 누르고 있는 중인지. 누름이 끝나거나 취소되면 `@GestureState`가 초기값(false)으로
    /// **자동 복귀**하므로 해제 처리를 따로 두지 않는다.
    @GestureState private var isPressing = false
    @State private var isTouchActive = false
    @Environment(\.gameTypography) private var typography
    @State private var touchToPressedInterval: OSSignpostIntervalState?

    var body: some View {
        let base =
            label
            // 배경 여백까지 눌리도록 히트 영역을 사각형 전체로 넓힌다.
            .contentShape(Rectangle())
            .opacity(isCompleted ? 0.3 : 1.0)
            // UI 테스트용 식별자. 남은 개수 텍스트는 별도 식별자를 갖도록 children: .contain을 쓴다.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("number_\(number)")
            .disabled(isCompleted)

        // 완성 숫자에는 제스처를 붙이지 않아 콜백 경로를 완전히 막는다.
        if isCompleted {
            base
        } else {
            base
                .gesture(pressGesture)
                // 누름 시작만 관측하는 별도 제스처.
                //
                // 왜 위 배타 제스처를 고치지 않는가: `LongPressGesture`의 Value는 "성립했는지"라서
                // 기준 시간이 지난 **뒤에야** 값이 바뀐다. 누름 시작 시점을 그 제스처에서 얻을 수 없다.
                //
                // 왜 `.simultaneousGesture`인가: 파일 상단 주석이 경고하는 것은 **콜백을 내는**
                // recognizer가 둘이어서 한 번의 누름에 onTap과 onLongPress가 같이 올라가는 상황이다.
                // 이 제스처는 콜백을 내지 않고 로컬 `@GestureState`만 갱신하므로 그 경쟁을 만들지
                // 않는다. `.gesture`가 아니라 `.simultaneousGesture`인 것이 핵심이다 —
                // 배타 제스처의 인식을 가로막지 않는다.
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .updating($isPressing) { _, pressing, _ in pressing = true }
                        .onChanged { _ in
                            guard !isTouchActive else { return }
                            isTouchActive = true
                            touchToPressedInterval = SudokuPerformanceSignposts.inputSignposter.beginInterval(
                                "NumberTouchDownToPressed",
                                "number=\(number)"
                            )
                        }
                        .onEnded { _ in
                            isTouchActive = false
                        }
                )
                .onChange(of: isPressing) { _, pressing in
                    guard pressing, let touchToPressedInterval else { return }
                    SudokuPerformanceSignposts.inputSignposter.endInterval(
                        "NumberTouchDownToPressed",
                        touchToPressedInterval
                    )
                    self.touchToPressedInterval = nil
                }
        }
    }

    /// Long Press를 먼저 판정하고, 실패한 경우에만 Tap으로 처리하는 배타 제스처.
    /// - 누름이 기준 시간을 넘기면 Long Press만 성립하고 Tap은 전달되지 않는다.
    /// - 기준 시간 전에 손을 떼면 Long Press가 실패하고 Tap이 성립한다.
    /// 따라서 한 번의 누름에서 onTap과 onLongPress가 함께 발생하지 않는다.
    private var pressGesture: some Gesture {
        LongPressGesture(minimumDuration: Self.longPressDuration)
            .onEnded { _ in
                onLongPress(number)
            }
            .exclusively(
                before: TapGesture()
                    .onEnded {
                        onTap(number)
                    }
            )
    }

    /// 숫자와 남은 개수를 담은 버튼 내용. 고정된 숫자는 테두리로 강조한다.
    private var label: some View {
        VStack(spacing: 2) {
            // iPad 가로 배치처럼 조작부 컬럼이 좁으면 큰 스타일이 버튼 폭을 넘으므로 줄여 맞춘다.
            Text(verbatim: String(number))
                .font(typography.padDigit)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(verbatim: String(max(remaining, 0)))
                .font(typography.padCount)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(.secondary)
                // UI 테스트가 입력 반영을 이 값의 변화로 확인한다.
                .accessibilityIdentifier("remaining_\(number)")
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(
            isPinned || isPressing ? AppPalette.selectionFill : AppPalette.controlSurface,
            in: RoundedRectangle(cornerRadius: AppStyle.controlCornerRadius)
        )
        // 고정 숫자 강조 테두리.
        //
        // `isPressing`을 함께 보는 이유: 고정 강조가 `isPinned`만 따르면 Long Press가 **성립한
        // 뒤에야**(0.3초 경과 후) 켜진다. 누르는 동안 아무 반응이 없어 눌리고 있는지 알 수 없다.
        // 누름 시작부터 같은 테두리를 켜면 성립 시 `isPinned`가 이어받아 표시가 끊기지 않는다.
        // 짧은 탭에서는 테두리가 잠깐 보이고 사라진다 — 일반적인 누름 피드백이다.
        .overlay {
            RoundedRectangle(cornerRadius: AppStyle.controlCornerRadius)
                .strokeBorder(AppPalette.accent, lineWidth: isPinned || isPressing ? 2.5 : 0)
        }
    }
}

// MARK: - Preview

#Preview("숫자 패드") {
    VStack(spacing: 24) {
        // 고정 숫자 없음. 2와 5는 완성.
        NumberPadView(
            remainingCounts: [1: 3, 2: 0, 3: 5, 4: 1, 5: 0, 6: 9, 7: 2, 8: 4, 9: 6],
            completedNumbers: [2, 5]
        )
        // 4가 고정된 상태.
        NumberPadView(
            remainingCounts: [1: 3, 2: 0, 3: 5, 4: 1, 5: 0, 6: 9, 7: 2, 8: 4, 9: 6],
            completedNumbers: [2, 5],
            pinnedNumber: 4
        )
        // 표시 개수는 0인데 정답 칸이 남은 5(오답 2개 섞임) — 비활성이 아니어야 한다.
        NumberPadView(
            remainingCounts: [1: 3, 2: 0, 3: 5, 4: 1, 5: 0, 6: 9, 7: 2, 8: 4, 9: 6],
            completedNumbers: [2]
        )
    }
    .padding()
}
