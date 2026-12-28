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
        // 넓은 화면에서 통계·주간 기록이 끝까지 벌어지지 않도록 읽기 폭으로 모은다.
        // 내부 섹션의 좌측 정렬은 그대로 유지되고, 컬럼 전체가 가운데로 배치된다.
        .readableContentWidth()
    }
}

struct RecordsSectionHeader: View {
    let title: LocalizedStringKey
    /// 부제는 이미 완성된 문자열이다. 복수형 수치("3 games")는 호출부가 `String(localized:)`로
    /// 개수를 넣어 만들고, 누적 같은 고정 라벨은 키를 넘기지 않고 완성 문자열로 전달한다.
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
