// GameHeaderView.swift
// sudoku
//
// 게임 상단 헤더: 점수 / 실수(오답 수) / 타이머.
//
// 설계 경계(UI-only):
// - 표시용 값(점수, 실수 수, 경과 시간 문자열)만 값으로 받아 표시한다.
// - 타이머 측정/점수 계산 등은 4단계 책임이며 여기서 선점하지 않는다.

import SwiftUI

// MARK: - GameHeaderView

struct GameHeaderView: View {

    /// 현재 점수(표시용).
    let score: Int

    /// 실수(오답) 횟수(표시용).
    let mistakeCount: Int

    /// 실수 허용 한도(표시용). nil이면 제한 없음 모드로 횟수만 표시한다.
    /// 한도 판정과 게임 종료 처리는 4단계 책임이며 여기서는 표시만 한다.
    var mistakeLimit: Int?

    /// 경과 시간 표시 문자열(예: "01:23"). 계산은 상위 책임.
    let elapsedTimeText: String

    @Environment(\.gameTypography) private var typography

    var body: some View {
        HStack {
            headerItem(title: "game.header.score", value: "\(score)")
            Spacer()
            headerItem(title: "game.header.mistakes", value: mistakeText)
            Spacer()
            headerItem(title: "game.header.time", value: elapsedTimeText)
        }
        .padding(.horizontal, 16)
        .padding(.top, 0)
        .padding(.bottom, 8)
    }

    /// 제한이 있으면 "2/3", 없으면 "2"로 표시한다.
    private var mistakeText: String {
        guard let mistakeLimit else { return "\(mistakeCount)" }
        return "\(mistakeCount)/\(mistakeLimit)"
    }

    /// 제목 + 값 세로 배치.
    private func headerItem(title: LocalizedStringKey, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(typography.headerTitle)
                .foregroundStyle(.secondary)
            Text(value)
                .font(typography.headerValue)
        }
    }
}

// MARK: - Preview

#Preview("게임 헤더") {
    VStack(spacing: 24) {
        // 실수 제한이 있는 Header.
        GameHeaderView(
            score: 1250,
            mistakeCount: 2,
            mistakeLimit: 3,
            elapsedTimeText: "03:41"
        )
        // 실수 제한이 없는 Header.
        GameHeaderView(
            score: 1250,
            mistakeCount: 2,
            elapsedTimeText: "03:41"
        )
    }
    .padding()
}
