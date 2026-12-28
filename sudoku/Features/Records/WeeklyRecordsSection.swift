// WeeklyRecordsSection.swift
// sudoku

import Foundation
import SwiftUI

struct WeeklyRecordsSection: View {
    let records: [CompletedGameRecord]
    let difficulty: Difficulty

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RecordsSectionHeader(
                title: "records.weekly.title",
                subtitle: records.isEmpty
                    ? nil
                    : String(localized: "records.weekly.count \(records.count)")
            )

            if records.isEmpty {
                emptyState
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(records) { record in
                        WeeklyRecordCard(record: record)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "calendar.badge.plus")
                .font(.title2)
                .foregroundStyle(AppPalette.accent)
                .frame(width: 52, height: 52)
                .background(AppPalette.relatedFill, in: Circle())

            VStack(spacing: 4) {
                Text("records.weekly.empty.title")
                    .font(.headline)
                Text("records.weekly.empty.subtitle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .appCard()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("weekly_records_empty_\(difficulty.rawValue)")
    }
}

private struct WeeklyRecordCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let record: CompletedGameRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(RecordDisplayFormatter.completedAt(record.completedAt))
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

                Spacer()

                Image(systemName: "checkmark.circle.fill")
                    .font(.body)
                    .foregroundStyle(AppPalette.accent)
                    .accessibilityHidden(true)
            }

            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    scoreMetric
                    elapsedTimeMetric
                }
            } else {
                HStack(alignment: .center, spacing: 16) {
                    scoreMetric
                    Spacer(minLength: 0)
                    Divider().frame(height: 36)
                    elapsedTimeMetric
                }
            }

            Divider()

            HStack(spacing: 18) {
                Label("records.weekly.mistakes \(record.mistakeCount)", systemImage: "xmark.circle")
                Label("records.weekly.hints \(record.hintsUsed)", systemImage: "lightbulb")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
        }
        .appCard(padding: 14)
        .accessibilityElement(children: .combine)
    }

    private var scoreMetric: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("records.weekly.score")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: String(record.score))
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .monospacedDigit()
                Text("records.weekly.scoreUnit")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var elapsedTimeMetric: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("records.weekly.playTime")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(ElapsedTimeFormatter.string(seconds: record.elapsedSeconds))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
        }
    }
}

private enum RecordDisplayFormatter {
    /// 완료 시각은 사용자 locale의 관례를 따른다(날짜 순서·구분자·12/24시간제가 지역마다 다름).
    /// 고정 포맷(`yyyy.MM.dd`)을 쓰지 않고 locale이 결정하게 둔다.
    static func completedAt(_ date: Date) -> String {
        date.formatted(
            .dateTime
                .year().month(.twoDigits).day(.twoDigits)
                .hour().minute()
        )
    }
}
