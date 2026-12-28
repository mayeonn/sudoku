// sudoku

import SwiftUI

struct SettingsView: View {
    @Environment(LocalGameStores.self) private var localStores
    @Environment(AppSettings.self) private var settings
    @State private var viewModel = SettingsViewModel()

    var body: some View {
        @Bindable var settings = settings

        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("settings.section.display")

                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            SettingsRowLabel(
                                systemImage: "circle.lefthalf.filled",
                                title: "settings.theme"
                            )

                            Spacer(minLength: 12)

                            Picker("settings.theme", selection: $settings.theme) {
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

                        Divider()
                            .padding(.leading, 58)
                            .padding(.trailing, AppStyle.screenPadding)

                        Button(action: openSystemSettings) {
                            HStack(spacing: 12) {
                                SettingsRowLabel(
                                    systemImage: "globe",
                                    title: "settings.language",
                                    subtitle: "settings.language.subtitle"
                                )

                                Spacer(minLength: 12)

                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, AppStyle.screenPadding)
                        .padding(.vertical, 12)
                        .accessibilityIdentifier("settings_language_row")
                    }
                    .appCard(padding: 0)
                }

                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("settings.section.game")

                    VStack(spacing: 0) {
                        Toggle(isOn: errorLimitBinding) {
                            SettingsRowLabel(
                                systemImage: "xmark.circle.fill",
                                title: "settings.mistakeLimit",
                                subtitle: "settings.mistakeLimit.subtitle"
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
                                title: "settings.numberHighlight",
                                subtitle: "settings.numberHighlight.subtitle"
                            )
                        }
                        .padding(.horizontal, AppStyle.screenPadding)
                        .padding(.vertical, 12)
                        .accessibilityIdentifier("settings_number_highlight_toggle")
                    }
                    .appCard(padding: 0)
                }

                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("settings.section.feedback")

                    Toggle(isOn: $settings.hapticEnabled) {
                        SettingsRowLabel(
                            systemImage: "iphone.radiowaves.left.and.right",
                            title: "settings.haptic",
                            subtitle: "settings.haptic.subtitle"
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

                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("settings.section.information")

                    VStack(spacing: 0) {
                        informationLink(
                            systemImage: "questionmark.circle.fill",
                            title: "settings.support",
                            destination: Self.supportURL,
                            accessibilityIdentifier: "settings_support_link"
                        )

                        Divider()
                            .padding(.leading, 58)
                            .padding(.trailing, AppStyle.screenPadding)

                        informationLink(
                            systemImage: "hand.raised.fill",
                            title: "settings.privacyPolicy",
                            destination: Self.privacyPolicyURL,
                            accessibilityIdentifier: "settings_privacy_policy_link"
                        )

                        Divider()
                            .padding(.leading, 58)
                            .padding(.trailing, AppStyle.screenPadding)

                        HStack(spacing: 12) {
                            SettingsRowLabel(
                                systemImage: "info.circle.fill",
                                title: "settings.appVersion"
                            )

                            Spacer(minLength: 12)

                            Text(appVersion)
                                .font(.body.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, AppStyle.screenPadding)
                        .padding(.vertical, 12)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("settings_app_version")
                    }
                    .appCard(padding: 0)
                }
            }
            .padding(.horizontal, AppStyle.screenPadding)
            .padding(.top, 20)
            .padding(.bottom, 32)
            // 넓은 화면에서 설정 카드가 끝까지 늘어나지 않고 읽기 폭 컬럼으로 가운데 모인다.
            .readableContentWidth()
            .frame(maxWidth: .infinity)
        }
        .background(AppPalette.background.ignoresSafeArea())
        .accessibilityIdentifier("settings_screen")
        .navigationTitle("settings.title")
        .alert(item: presentedAlertBinding) { alert in
            switch alert {
            case .discardProgress(let requestedValue):
                return Alert(
                    title: Text("settings.discardProgress.title"),
                    message: Text("settings.discardProgress.message"),
                    primaryButton: .destructive(Text("settings.discardProgress.confirm")) {
                        viewModel.confirmErrorLimitChange(
                            to: requestedValue,
                            settings: settings,
                            progressStore: progressStore
                        )
                    },
                    secondaryButton: .cancel(Text("common.cancel"), action: viewModel.dismissAlert)
                )
            case .error(let message):
                return Alert(
                    title: Text("settings.error.title"),
                    message: Text(message),
                    dismissButton: .default(Text("common.ok"), action: viewModel.dismissAlert)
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
                    progressStore: progressStore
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

    private var progressStore: any LocalGameProgressStore {
        localStores.makeProgressStore()
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "–"
        guard let build = info?["CFBundleVersion"] as? String, !build.isEmpty else {
            return version
        }
        return "\(version) (\(build))"
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(AppTypography.sectionTitle)
    }

    private func informationLink(
        systemImage: String,
        title: LocalizedStringKey,
        destination: URL,
        accessibilityIdentifier: String
    ) -> some View {
        Link(destination: destination) {
            HStack(spacing: 12) {
                SettingsRowLabel(systemImage: systemImage, title: title)

                Spacer(minLength: 12)

                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, AppStyle.screenPadding)
        .padding(.vertical, 12)
        .accessibilityIdentifier(accessibilityIdentifier)
    }

    /// 언어는 iOS가 소유한다(10-4 (C) 결정). 앱은 자체 언어 상태를 두지 않고,
    /// iOS 설정의 앱별 언어 화면으로 보내 사용자가 거기서 바꾸게 한다.
    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private static let supportURL = externalURL("https://mayeonnsudoku-support.vercel.app/")
    private static let privacyPolicyURL = externalURL("https://mayeonnsudoku-support.vercel.app/privacy")

    /// 출시 정보 URL은 앱에 내장된 구성 값이다. 잘못된 값이면 링크를 조용히 숨기지 않고 개발 단계에서 실패시킨다.
    private static func externalURL(_ value: String) -> URL {
        guard let url = URL(string: value), url.scheme == "https", url.host != nil else {
            preconditionFailure("Invalid external HTTPS URL: \(value)")
        }
        return url
    }
}

private struct SettingsRowLabel: View {
    let systemImage: String
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey?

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
    .localGameStores(.preview())
}
