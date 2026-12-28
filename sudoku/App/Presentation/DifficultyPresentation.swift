// DifficultyPresentation.swift
// sudoku

import Foundation

/// 도메인 난이도에 대응하는 앱 표시 정보.
/// 엔진 타입이 사용자 문구나 SF Symbol을 알지 않도록 presentation 경계에서 변환한다.
struct DifficultyPresentation: Equatable {
    let title: String
    let symbolName: String
}

extension Difficulty {
    var presentation: DifficultyPresentation {
        switch self {
        case .easy:
            DifficultyPresentation(title: "Easy", symbolName: "leaf.fill")
        case .normal:
            DifficultyPresentation(title: "Normal", symbolName: "bolt.fill")
        case .hard:
            DifficultyPresentation(title: "Hard", symbolName: "flame.fill")
        }
    }
}
