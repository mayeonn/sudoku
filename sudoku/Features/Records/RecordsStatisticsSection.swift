// RecordsStatisticsSection.swift
// sudoku

import SwiftUI

struct RecordsStatisticsSection: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let statistics: DifficultyStatistics

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RecordsSectionHeader(title: "전체 기록", subtitle: "누적")
            completionCard

            LazyVGrid(columns: metricColumns, spacing: 12) {
                statisticTile(
                    "평균 점수",
                    value: statistics.averageScore.map(averageScore) ?? "-",
                    systemImage: "chart.line.uptrend.xyaxis"
                )
                statisticTile(
                    "최고 점수",
                    value: statistics.highestScore.map { String($0) } ?? "-",
                    systemImage: "trophy.fill"
                )
                statisticTile(
                    "평균 시간",
                    value: statistics.averageElapsedSeconds.map {
                        ElapsedTimeFormatter.string(seconds: Int($0.rounded()))
                    } ?? "-",
                    systemImage: "clock"
                )
                statisticTile(
                    "최고 시간",
                    value: statistics.fastestElapsedSeconds.map {
                        ElapsedTimeFormatter.string(seconds: $0)
                    } ?? "-",
                    systemImage: "timer"
                )
            }
        }
    }

    private var metricColumns: [GridItem] {
        if dynamicTypeSize.isAccessibilitySize {
            [GridItem(.flexible())]
        } else {
            [GridItem(.flexible(), spacing: 12), GridItem(.flexible())]
        }
    }

    private var completionCard: some View {
        HStack(spacing: 14) {
            Image(systemName: statistics.difficulty.presentation.symbolName)
                .font(.title2.weight(.semibold))
                .foregroundStyle(AppPalette.accent)
                .frame(width: 48, height: 48)
                .background(AppPalette.relatedFill, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text("완료한 게임")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("\(statistics.completionCount)판")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .contentTransition(.numericText())
            }

            Spacer(minLength: 0)

            Text(statistics.difficulty.presentation.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppPalette.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(AppPalette.relatedFill, in: Capsule())
        }
        .appCard()
    }

    private func statisticTile(_ title: String, value: String, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppPalette.accent)
                .frame(width: 30, height: 30)
                .background(AppPalette.relatedFill, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
        .appCard(padding: 14)
    }

    private func averageScore(_ score: Double) -> String {
        score.formatted(.number.precision(.fractionLength(1)))
    }
}
