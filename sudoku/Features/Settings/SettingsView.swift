// sudoku

import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings
    @State private var viewModel = SettingsViewModel()

    var body: some View {
        @Bindable var settings = settings

        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("화면")

                    HStack(spacing: 12) {
                        SettingsRowLabel(
                            systemImage: "circle.lefthalf.filled",
                            title: "테마"
                        )

                        Spacer(minLength: 12)

                        Picker("테마", selection: $settings.theme) {
                            ForEach(AppSettings.Theme.allCases, id: \.self) { theme in
                                Text(theme.title)
                                    .tag(theme)
                                    .accessibilityIdentifier("settings_theme_\(theme.rawValue)")
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("settings_theme_picker")
                    }
                    .padding(.horizontal, AppStyle.screenPadding)
                    .padding(.vertical, 12)
                    .appCard(padding: 0)
                }

                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("게임")

                    VStack(spacing: 0) {
                        Toggle(isOn: errorLimitBinding) {
                            SettingsRowLabel(
                                systemImage: "xmark.circle.fill",
                                title: "오답 횟수 제한",
                                subtitle: "3번의 실수 후 게임이 종료됩니다. 변경 시 진행 중인 게임이 삭제될 수 있습니다."
                            )
                        }
                        .padding(.horizontal, AppStyle.screenPadding)
                        .padding(.vertical, 12)
                        .accessibilityIdentifier("settings_mistake_limit_toggle")

                        Divider()
                            .padding(.leading, 58)
                            .padding(.trailing, AppStyle.screenPadding)

                        Toggle(isOn: $settings.numberHighlightEnabled) {
                            SettingsRowLabel(
                                systemImage: "number.square.fill",
                                title: "같은 숫자 강조",
                                subtitle: "선택한 숫자와 같은 숫자를 함께 표시합니다."
                            )
                        }
                        .padding(.horizontal, AppStyle.screenPadding)
                        .padding(.vertical, 12)
                        .accessibilityIdentifier("settings_number_highlight_toggle")
                    }
                    .appCard(padding: 0)
                }

                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("피드백")

                    Toggle(isOn: $settings.hapticEnabled) {
                        SettingsRowLabel(
                            systemImage: "iphone.radiowaves.left.and.right",
                            title: "햅틱",
                            subtitle: "오답과 실행할 수 없는 동작을 진동으로 알려줍니다."
                        )
                    }
                    .padding(.horizontal, AppStyle.screenPadding)
                    .padding(.vertical, 12)
                    .appCard(padding: 0)
                    .accessibilityIdentifier("settings_haptic_toggle")
                    // 켜는 순간 짧게 미리 들려 실제 기기에서 설정 동작을 바로 확인할 수 있다.
                    .sensoryFeedback(.selection, trigger: settings.hapticEnabled) {
                        wasEnabled, isEnabled in
                        !wasEnabled && isEnabled
                    }
                }
            }
            .padding(.horizontal, AppStyle.screenPadding)
            .padding(.top, 20)
            .padding(.bottom, 32)
        }
        .background(AppPalette.background.ignoresSafeArea())
        .accessibilityIdentifier("settings_screen")
        .navigationTitle("설정")
        .alert(item: presentedAlertBinding) { alert in
            switch alert {
            case .discardProgress(let requestedValue):
                return Alert(
                    title: Text("진행 중인 게임을 삭제할까요?"),
                    message: Text("이 설정을 변경하면 진행 중인 게임이 삭제되며 복구할 수 없습니다."),
                    primaryButton: .destructive(Text("게임 삭제 후 변경")) {
                        viewModel.confirmErrorLimitChange(
                            to: requestedValue,
                            settings: settings,
                            progressRepository: progressRepository
                        )
                    },
                    secondaryButton: .cancel(Text("취소"), action: viewModel.dismissAlert)
                )
            case .error(let message):
                return Alert(
                    title: Text("설정을 변경하지 못했습니다"),
                    message: Text(message),
                    dismissButton: .default(Text("확인"), action: viewModel.dismissAlert)
                )
            }
        }
    }

    private var errorLimitBinding: Binding<Bool> {
        Binding(
            get: { settings.errorLimitEnabled },
            set: { requestedValue in
                viewModel.requestErrorLimitChange(
                    to: requestedValue,
                    settings: settings,
                    progressRepository: progressRepository
                )
            }
        )
    }

    private var presentedAlertBinding: Binding<SettingsViewModel.PresentedAlert?> {
        Binding(
            get: { viewModel.presentedAlert },
            set: { alert in
                if alert == nil {
                    viewModel.dismissAlert()
                }
            }
        )
    }

    private var progressRepository: SwiftDataGameProgressRepository {
        SwiftDataGameProgressRepository(context: modelContext)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(AppTypography.sectionTitle)
    }
}

private struct SettingsRowLabel: View {
    let systemImage: String
    let title: String
    var subtitle: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppPalette.accent)
                .frame(width: 30, height: 30)
                .background(AppPalette.relatedFill, in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)

                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

#Preview("설정") {
    NavigationStack {
        SettingsView()
    }
    .environment(AppSettings.transient())
}
