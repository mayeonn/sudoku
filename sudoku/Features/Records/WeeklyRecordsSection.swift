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
                title: "이번 주 게임",
                subtitle: records.isEmpty ? nil : "\(records.count)개"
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
                Text("이번 주 기록이 아직 없어요")
                    .font(.headline)
                Text("게임을 완료하면 점수와 시간이 여기에 표시됩니다.")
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
                Label("실수 \(record.mistakeCount)", systemImage: "xmark.circle")
                Label("힌트 \(record.hintsUsed)", systemImage: "lightbulb")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
        }
        .appCard(padding: 14)
        .accessibilityElement(children: .combine)
    }

    private var scoreMetric: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("점수")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(record.score)")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .monospacedDigit()
                Text("점")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var elapsedTimeMetric: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("플레이 시간")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(ElapsedTimeFormatter.string(seconds: record.elapsedSeconds))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
        }
    }
}

private enum RecordDisplayFormatter {
    static func completedAt(_ date: Date) -> String {
        completedAtFormatter.string(from: date)
    }

    private static let completedAtFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy.MM.dd hh:mm"
        return formatter
    }()
}
