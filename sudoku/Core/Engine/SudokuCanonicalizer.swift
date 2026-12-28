// SudokuCanonicalizer.swift
// sudoku
//
// 퍼즐 보드의 canonical 골격 식별자(skeletonID)를 계산한다.
//
// canonical form 대상은 6-3 상위 브리프 9-4절의 동일 변환군이다: 숫자 재라벨 · 밴드·스택 및
// 내부 행·열 순열 · 전치. `SudokuTransformation.coordinateTransformations()`가 좌표 변환
// 3,359,232가지를 열거하고, 숫자 재라벨은 별도 조합 로직 없이 "각 좌표 변환 결과에 첫 등장
// 순서로 숫자를 다시 매긴다"는 정규화로 흡수한다(9! 인수를 iterator에서 배제).
//
// skeletonID는 변환 후 정규화한 보드들 중 **사전식으로 가장 작은** 81바이트 표현의 SHA-256이다.
// 이 최솟값 선택이 canonical의 정의다 — 같은 동형 클래스의 모든 보드가 같은 하나의 대표를
// 가리키게 한다.
//
// 3,359,232개의 변환 계획과 Board를 물질화하면 오프라인 뱅크 생성이 지나치게 느려진다.
// 동일한 component 값 공간을 `SudokuTransformation.structuralLineOrders`의 index map으로 순회하고,
// 현재 best보다 사전식으로 커지는 순간 비교를 중단한다. 이는 후보를 생략하는 휴리스틱이 아니라
// 동일한 완전 열거의 표현·비교 최적화라 canonical 의미를 바꾸지 않는다.

import Foundation

nonisolated enum SudokuCanonicalizer {
    /// 퍼즐 보드의 canonical 골격 SHA-256 skeletonID를 계산한다.
    ///
    /// - Parameter puzzle: 빈 칸을 포함하는 81칸 퍼즐 보드.
    /// - Returns: 소문자 hex SHA-256 문자열.
    nonisolated static func skeletonID(of puzzle: Board) -> String {
        canonicalForm(of: puzzle).map { canonical in
            BoardIdentity.sha256Hex(of: canonical)
        } ?? BoardIdentity.sha256Hex(of: puzzle)
    }

    /// canonical 대표 보드 자체. `skeletonID`는 이 결과의 해시다.
    /// Board 자체가 81칸 불변식을 보장하므로 빈 칸은 0으로 유지하며 그대로 canonicalize한다.
    nonisolated static func canonicalForm(of puzzle: Board) -> Board? {
        guard puzzle.cells.count == 81 else { return nil }

        let source = BoardIdentity.bytes(of: puzzle)
        let orders = SudokuTransformation.structuralLineOrders
        var best: [UInt8]?
        var candidate = [UInt8](repeating: 0, count: 81)
        var digitMap = [UInt8](repeating: 0, count: 10)

        for transpose in [false, true] {
            for rowOrder in orders {
                for columnOrder in orders {
                    for index in digitMap.indices { digitMap[index] = 0 }
                    var nextLabel: UInt8 = 1
                    var comparison = 0
                    var didPrune = false

                    for index in 0..<81 {
                        let row = index / 9
                        let column = index % 9
                        let sourceIndex =
                            transpose
                            ? rowOrder[column] * 9 + columnOrder[row]
                            : rowOrder[row] * 9 + columnOrder[column]
                        let value = source[sourceIndex]
                        let normalized: UInt8
                        if value == 0 {
                            normalized = 0
                        } else if digitMap[Int(value)] != 0 {
                            normalized = digitMap[Int(value)]
                        } else {
                            normalized = nextLabel
                            digitMap[Int(value)] = nextLabel
                            nextLabel += 1
                        }
                        candidate[index] = normalized

                        if comparison == 0, let best {
                            if normalized < best[index] {
                                comparison = -1
                            } else if normalized > best[index] {
                                didPrune = true
                                break
                            }
                        }
                    }

                    if !didPrune, best == nil || comparison < 0 {
                        best = candidate
                    }
                }
            }
        }
        guard let best else { return nil }
        return Board(
            cells: best.map { byte in
                byte == 0 ? Cell() : Cell(value: Int(byte), isGiven: true)
            })
    }
}
