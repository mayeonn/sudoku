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
            Group {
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
        VStack(spacing: 12) {
            Picker("난이도", selection: $selectedDifficulty) {
                ForEach(Difficulty.allCases) { difficulty in
                    Text(difficulty.displayName)
                        .tag(difficulty)
                        .accessibilityIdentifier("records_difficulty_tab_\(difficulty.rawValue)")
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("records_difficulty_picker")
            .padding(.horizontal)

            TabView(selection: $selectedDifficulty) {
                ForEach(Difficulty.allCases) { difficulty in
                    ScrollView {
                        difficultyPage(summary.projection(for: difficulty))
                            .padding(.horizontal)
                            .padding(.bottom)
                    }
                    .tag(difficulty)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .padding(.top)
    }

    private func difficultyPage(_ projection: DifficultyRecordsProjection) -> some View {
        let difficulty = projection.statistics.difficulty

        return VStack(alignment: .leading, spacing: 16) {
            Text("전체 누적 통계")
                .font(.headline)

            VStack(alignment: .leading, spacing: 10) {
                Text(difficulty.displayName)
                    .font(.title3.bold())
                metric("완료 개수", "\(projection.statistics.completionCount)")
                metric("평균 점수", projection.statistics.averageScore.map { String(format: "%.1f", $0) } ?? "-")
                metric(
                    "평균 시간",
                    projection.statistics.averageElapsedSeconds.map { duration(Int($0.rounded())) } ?? "-")
                metric("최고 점수", projection.statistics.highestScore.map { String($0) } ?? "-")
                metric("최고 시간", projection.statistics.fastestElapsedSeconds.map(duration) ?? "-")
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityIdentifier("records_statistics_\(difficulty.rawValue)")

            Text("이번주 게임")
                .font(.headline)
                .padding(.top, 8)

            if projection.weeklyRecords.isEmpty {
                ContentUnavailableView("이번주 완료한 게임이 없습니다", systemImage: "calendar")
                    .accessibilityIdentifier("weekly_records_empty_\(difficulty.rawValue)")
            } else {
                ForEach(projection.weeklyRecords) { record in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(record.completedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.subheadline)
                        HStack {
                            Text(record.difficulty.displayName)
                            Spacer()
                            Text("\(record.score)점")
                            Text(duration(record.elapsedSeconds))
                        }
                        .font(.body)
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("records_difficulty_content_\(difficulty.rawValue)")
    }

    private func metric(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
        }
    }

    private func duration(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func start() {
        viewModel.start(repository: SwiftDataGameRecordRepository(context: modelContext))
    }
}

#Preview {
    RecordsView()
        .modelContainer(
            for: [PuzzleProgress.self, GameRecord.self, PuzzleBankEntry.self, PuzzleBankState.self],
            inMemory: true
        )
}
