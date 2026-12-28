// ElapsedTimeFormatter.swift
// sudoku

import Foundation

/// 게임 경과 시간을 화면마다 같은 `MM:SS` 규칙으로 표시한다.
nonisolated enum ElapsedTimeFormatter {
    static func string(seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}
