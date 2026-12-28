// Celebration.swift
// sudoku

/// 완료 한 판에서 축하할 상위 성취. 여러 조건이 동시에 성립해도 가장 높은 하나만 고른다
/// (연출·배지가 겹쳐 특별함이 희석되는 것을 막는다). `rawValue`가 클수록 우선순위가 높다.
enum Celebration: Int, Equatable, Sendable, CaseIterable {
    case bestTime = 1
    case bestScore = 2

    /// 성립한 축하들 중 우선순위가 가장 높은 하나. 없으면 nil.
    static func highest(from candidates: [Celebration]) -> Celebration? {
        candidates.max(by: { $0.rawValue < $1.rawValue })
    }
}
