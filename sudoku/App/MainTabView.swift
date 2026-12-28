import SwiftData
import SwiftUI

struct MainTabView: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("홈", systemImage: "house") }
            RecordsView()
                .tabItem { Label("내 기록", systemImage: "chart.bar") }
                .accessibilityIdentifier("records_tab")
            SettingsView()
                .tabItem { Label("설정", systemImage: "gearshape") }
        }
        .tint(AppPalette.accent)
    }
}

#Preview("메인 탭") {
    MainTabView()
        .environment(AppSession())
        .environment(AppSettings())
        .modelContainer(
            for: [PuzzleProgress.self, GameRecord.self, PuzzleBankEntry.self, PuzzleBankState.self],
            inMemory: true
        )
}
