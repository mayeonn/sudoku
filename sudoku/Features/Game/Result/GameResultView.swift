import SwiftUI

struct GameResultView: View {
    let result: GameResultPresentation
    let persistenceErrorMessage: String?
    let onExit: () -> Void
    let onStartNewGame: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Spacer(minLength: 24)

                VStack(spacing: 12) {
                    Image(systemName: iconName)
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .foregroundStyle(accentColor)
                        .frame(width: 72, height: 72)
                        .background(iconBackground, in: Circle())
                        .accessibilityHidden(true)

                    VStack(spacing: 6) {
                        Text(title)
                            .font(.title2.bold())
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier(outcomeIdentifier)

                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if case .completed(let finalScore) = result.outcome {
                    VStack(spacing: 6) {
                        Text("result.finalScore")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(String(localized: "score.value \(finalScore)"))
                            .font(.largeTitle.bold().monospacedDigit())
                            .foregroundStyle(AppPalette.accent)
                            .accessibilityIdentifier("game_result_score")
                    }
                    .frame(maxWidth: .infinity)
                    .appCard()
                }

                VStack(spacing: 0) {
                    summaryRow(
                        title: "result.difficulty",
                        value: result.difficulty.presentation.title,
                        identifier: "game_result_difficulty"
                    )
                    Divider().padding(.leading, 16)
                    summaryRow(
                        title: "result.time",
                        value: result.elapsedTimeText,
                        identifier: "game_result_time"
                    )
                    Divider().padding(.leading, 16)
                    summaryRow(
                        title: "result.mistakes",
                        value: result.mistakeText,
                        identifier: "game_result_mistakes"
                    )
                    if case .completed = result.outcome {
                        Divider().padding(.leading, 16)
                        summaryRow(
                            title: "result.hints",
                            value: "\(result.hintCount)",
                            identifier: "game_result_hints"
                        )
                    }
                }
                .appCard(padding: 0)

                if let persistenceErrorMessage {
                    Text(persistenceErrorMessage)
                        .font(.footnote)
                        .foregroundStyle(AppPalette.errorText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("game_result_save_error")
                }

                Button(action: onExit) {
                    Text("result.goHome")
                        .font(AppTypography.primaryAction)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: AppStyle.controlCornerRadius))
                .accessibilityIdentifier("game_result_close")

                if case .completed = result.outcome {
                    Button(action: onStartNewGame) {
                        Text("result.newGame")
                            .font(AppTypography.primaryAction)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.roundedRectangle(radius: AppStyle.controlCornerRadius))
                    .accessibilityIdentifier("game_result_new_game")
                }

                Spacer(minLength: 24)
            }
            .padding(.horizontal, AppStyle.screenPadding)
            .containerRelativeFrame(.vertical, alignment: .center)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(AppPalette.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .accessibilityIdentifier("game_result")
    }

    private var title: LocalizedStringResource {
        switch result.outcome {
        case .completed:
            return "result.title.completed"
        case .failed:
            return "result.title.failed"
        }
    }

    private var message: LocalizedStringResource {
        switch result.outcome {
        case .completed:
            return "result.message.completed"
        case .failed:
            if let mistakeLimit = result.mistakeLimit {
                return "result.message.failed.limit \(mistakeLimit)"
            }
            return "result.message.failed.generic"
        }
    }

    private var iconName: String {
        switch result.outcome {
        case .completed: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        }
    }

    private var accentColor: Color {
        switch result.outcome {
        case .completed: return AppPalette.accent
        case .failed: return AppPalette.errorText
        }
    }

    private var iconBackground: Color {
        switch result.outcome {
        case .completed: return AppPalette.relatedFill
        case .failed: return AppPalette.errorFill
        }
    }

    private var outcomeIdentifier: String {
        switch result.outcome {
        case .completed: return "game_result_completed"
        case .failed: return "game_result_failed"
        }
    }

    private func summaryRow(title: LocalizedStringKey, value: String, identifier: String) -> some View {
        HStack(spacing: 16) {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 16)
            Text(value)
                .fontWeight(.semibold)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .accessibilityIdentifier(identifier)
        }
        .font(.body)
        .padding(.horizontal, AppStyle.screenPadding)
        .padding(.vertical, 14)
    }
}

#if DEBUG
    #Preview("완료 결과") {
        GameResultView(
            result: GameResultPresentation(
                id: "completed",
                outcome: .completed(finalScore: 1_234),
                difficulty: .normal,
                elapsedTimeText: "08:42",
                mistakeCount: 1,
                mistakeLimit: 3,
                hintCount: 1
            ),
            persistenceErrorMessage: nil,
            onExit: {},
            onStartNewGame: {}
        )
    }

    #Preview("실패 결과") {
        GameResultView(
            result: GameResultPresentation(
                id: "failed",
                outcome: .failed,
                difficulty: .hard,
                elapsedTimeText: "12:18",
                mistakeCount: 3,
                mistakeLimit: 3,
                hintCount: 0
            ),
            persistenceErrorMessage: nil,
            onExit: {},
            onStartNewGame: {}
        )
    }
#endif
