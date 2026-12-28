// DifficultyRecordsPage.swift
// sudoku

import SwiftUI

struct DifficultyRecordsPage: View {
    let projection: DifficultyRecordsProjection

    var body: some View {
        let difficulty = projection.statistics.difficulty

        VStack(alignment: .leading, spacing: 24) {
            RecordsStatisticsSection(statistics: projection.statistics)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("records_statistics_\(difficulty.rawValue)")

            WeeklyRecordsSection(
                records: projection.weeklyRecords,
                difficulty: difficulty
            )
        }
        .padding(.top, 20)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("records_difficulty_content_\(difficulty.rawValue)")
    }
}

struct RecordsSectionHeader: View {
    let title: String
    var subtitle: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(AppTypography.sectionTitle)

            Spacer()

            if let subtitle {
                Text(subtitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
