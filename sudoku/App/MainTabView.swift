import SwiftData
import SwiftUI

struct MainTabView: View {
    @State private var selectedTab = AppTab.home
    private let puzzleFactory: PuzzleFactory?
    private let bankSetupErrorMessage: String?
    private let onRetryBankSetup: (() -> Void)?

    init(
        puzzleFactory: PuzzleFactory? = nil,
        bankSetupErrorMessage: String? = nil,
        onRetryBankSetup: (() -> Void)? = nil
    ) {
        self.puzzleFactory = puzzleFactory
        self.bankSetupErrorMessage = bankSetupErrorMessage
        self.onRetryBankSetup = onRetryBankSetup
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("tab.home", systemImage: "house", value: AppTab.home) {
                NavigationStack {
                    HomeView(
                        puzzleFactory: puzzleFactory,
                        bankSetupErrorMessage: bankSetupErrorMessage,
                        onRetryBankSetup: onRetryBankSetup
                    )
                }
            }

            Tab("tab.records", systemImage: "chart.bar", value: AppTab.records) {
                NavigationStack {
                    RecordsView()
                }
                .accessibilityIdentifier("records_tab")
            }

            Tab("tab.settings", systemImage: "gearshape", value: AppTab.settings) {
                NavigationStack {
                    SettingsView()
                }
                .accessibilityIdentifier("settings_tab")
            }
        }
        .tint(AppPalette.accent)
    }
}

private enum AppTab: Hashable {
    case home
    case records
    case settings
}

#Preview("메인 탭") {
    MainTabView(
        puzzleFactory: { difficulty in AppPuzzleFixtures.make(difficulty: difficulty) }
    )
    .environment(AppSession())
    .environment(AppSettings.transient())
    .modelContainer(
        for: [PuzzleProgress.self, GameRecord.self, PuzzleBankEntry.self, PuzzleBankState.self],
        inMemory: true
    )
}
