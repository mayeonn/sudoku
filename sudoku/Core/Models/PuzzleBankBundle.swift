// PuzzleBankBundle.swift
// sudoku
//
// 번들 JSON 뱅크 시드 포맷(6-3b, 9-4절 합의). 오프라인 하네스가 생성하고 앱은 최초 실행 시
// 멱등 import만 한다. `schemaVersion`과 오프라인 하네스가 계산한 `skeletonID`를 포함한다.

import Foundation

/// 번들 JSON 최상위 문서.
struct PuzzleBankBundleDocument: Codable, Equatable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var entries: [PuzzleBankBundleEntry]
}

/// 번들 JSON의 골격 하나. puzzle·solution은 81자 문자열(빈 칸은 "0", 값은 "1"…"9")로
/// 직렬화한다 — `BoardIdentity`가 쓰는 81바이트 표현과 동일한 순서·의미다.
struct PuzzleBankBundleEntry: Codable, Equatable {
    var skeletonID: String
    var difficultyRaw: Int
    var puzzle: String
    var solution: String
}

/// 검증 없이 메모리에 올라온 문서. `PuzzleBankImporter`가 구조 검증을 거쳐 SwiftData로 옮긴다.
typealias PuzzleBankBundle = PuzzleBankBundleDocument

extension PuzzleBankBundleEntry {
    /// 81자 문자열을 `[Int?]`(0은 nil)로 변환한다. 형식이 맞지 않으면 nil.
    func decodedPuzzleValues() -> [Int?]? {
        Self.decodeDigitString(puzzle, allowZero: true)?.map { $0 == 0 ? nil : $0 }
    }

    /// 81자 문자열을 `[Int]`(1...9)로 변환한다. 0이 섞여 있으면 nil(완성 보드는 빈 칸 불허).
    func decodedSolutionValues() -> [Int]? {
        guard let values = Self.decodeDigitString(solution, allowZero: false) else { return nil }
        return values
    }

    private static func decodeDigitString(_ string: String, allowZero: Bool) -> [Int]? {
        guard string.count == 81 else { return nil }
        var result: [Int] = []
        result.reserveCapacity(81)
        for character in string {
            guard let digit = character.wholeNumberValue, digit >= 0, digit <= 9 else { return nil }
            guard allowZero || digit != 0 else { return nil }
            result.append(digit)
        }
        return result
    }
}
