// BoardIdentity.swift
// sudoku
//
// 보드의 안정적 identity 해시. `puzzleID`(변형 보드)와 `skeletonID`(canonical 골격)가
// 공유하는 직렬화·해시 규칙을 한 곳에 고정한다(6-3b 합의).
//
// 해시 입력은 JSON이나 locale 의존 인코딩이 아니라, 81바이트 고정 표현이다:
// 빈 칸은 0, 값이 있으면 1...9 그 값. Board는 항상 81칸이므로 길이 검증이 필요 없다.

import CryptoKit
import Foundation

nonisolated enum BoardIdentity {
    /// 보드를 81바이트로 직렬화한다. 인덱스 순서(row-major, `Board.cells`와 동일)를 그대로 쓴다.
    nonisolated static func bytes(of board: Board) -> [UInt8] {
        board.cells.map { UInt8($0.value ?? 0) }
    }

    /// 81바이트 표현의 SHA-256을 소문자 hex 문자열로 반환한다.
    nonisolated static func sha256Hex(of board: Board) -> String {
        let digest = SHA256.hash(data: Data(bytes(of: board)))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
