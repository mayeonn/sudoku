import SwiftUI

struct SettingsView: View {
    var body: some View {
        NavigationStack {
            Text("Settings")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(AppPalette.background.ignoresSafeArea())
                .navigationTitle("설정")
        }
    }
}

#Preview("설정") {
    SettingsView()
}
