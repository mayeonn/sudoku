// DifficultyPresentation.swift
// sudoku

import Foundation

/// 도메인 난이도에 대응하는 앱 표시 정보.
/// 엔진 타입이 사용자 문구나 SF Symbol을 알지 않도록 presentation 경계에서 변환한다.
struct DifficultyPresentation: Equatable {
    /// 현지화된 난이도 이름. `Text`·`Label`·문자열 소비자(접근성 라벨 조립 등)가 모두 쓰도록
    /// 해석된 `String`을 들고 있다. 해석은 `Difficulty.presentation`이 현재 locale로 1회 수행한다.
    let title: String
    let symbolName: String
}

extension Difficulty {
    var presentation: DifficultyPresentation {
        switch self {
        case .easy:
            DifficultyPresentation(title: String(localized: "difficulty.easy"), symbolName: "leaf.fill")
        case .normal:
            DifficultyPresentation(title: String(localized: "difficulty.normal"), symbolName: "bolt.fill")
        case .hard:
            DifficultyPresentation(title: String(localized: "difficulty.hard"), symbolName: "flame.fill")
        }
    }
}
