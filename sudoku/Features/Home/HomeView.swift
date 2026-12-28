import SwiftUI

struct HomeView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()

                // 3단계 검증용 게임 진입점. 4단계에서 난이도 선택/이어하기 흐름으로 대체 예정.
                NavigationLink {
                    GameView()
                } label: {
                    Text("게임 시작")
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .padding(.horizontal, 40)
                // UI 테스트가 게임 화면으로 진입하는 경로.
                .accessibilityIdentifier("start_game")

                Spacer()
            }
            .navigationTitle("Sudoku")
        }
    }
}

#Preview {
    HomeView()
}
