// PuzzleBankState.swift
// sudoku
//
// 소진된 퍼즐 행을 삭제해도 전역 claim 순번과 최근 7개 이력을 보존하는 단일 메타데이터 행.
// 퍼즐·정답이나 tombstone은 보관하지 않는다.

import Foundation
import SwiftData

@Model
final class PuzzleBankState {
    @Attribute(.unique) var id: String
    var lastServedOrdinal: Int
    var recentSkeletonIDs: [String]
    var hasImportedBundle: Bool

    init(
        id: String = PuzzleBankState.singletonID,
        lastServedOrdinal: Int = 0,
        recentSkeletonIDs: [String] = [],
        hasImportedBundle: Bool = false
    ) {
        self.id = id
        self.lastServedOrdinal = lastServedOrdinal
        self.recentSkeletonIDs = recentSkeletonIDs
        self.hasImportedBundle = hasImportedBundle
    }

    static let singletonID = "puzzle-bank-state"
}
