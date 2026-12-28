// RecordsView.swift
// sudoku

import SwiftData
import SwiftUI

struct RecordsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel = RecordsViewModel()
    @State private var selectedDifficulty = Difficulty.easy

    var body: some View {
        NavigationStack {
            ZStack {
                AppPalette.background.ignoresSafeArea()

                switch viewModel.loadState {
                case .loading:
                    ProgressView("기록 불러오는 중")
                case .failed(let message):
                    ContentUnavailableView {
                        Label("기록을 불러올 수 없습니다", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("다시 시도", action: viewModel.refresh)
                    }
                case .loaded(let summary):
                    recordsContent(summary)
                }
            }
            .navigationTitle("내 기록")
            .task { start() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { viewModel.sceneBecameActive() }
            }
        }
    }

    private func recordsContent(_ summary: PersonalRecordsSummary) -> some View {
        VStack(spacing: 0) {
            Picker("난이도", selection: $selectedDifficulty) {
                ForEach(Difficulty.allCases) { difficulty in
                    Text(difficulty.presentation.title)
                        .tag(difficulty)
                        .accessibilityIdentifier("records_difficulty_tab_\(difficulty.rawValue)")
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("records_difficulty_picker")
            .padding(.horizontal, AppStyle.screenPadding)
            .padding(.vertical, 10)

            Divider()

            TabView(selection: $selectedDifficulty) {
                ForEach(Difficulty.allCases) { difficulty in
                    ScrollView {
                        DifficultyRecordsPage(projection: summary.projection(for: difficulty))
                            .padding(.horizontal, AppStyle.screenPadding)
                    }
                    .tag(difficulty)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(AppPalette.background)
    }

    private func start() {
        viewModel.start(repository: SwiftDataGameRecordRepository(context: modelContext))
    }
}

#Preview("기록") {
    RecordsView()
        .modelContainer(
            for: [PuzzleProgress.self, GameRecord.self, PuzzleBankEntry.self, PuzzleBankState.self],
            inMemory: true
        )
}
