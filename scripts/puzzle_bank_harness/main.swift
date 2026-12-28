// generate_puzzle_bank.swift
// scripts
//
// 오프라인 하네스(6-3b, 9-4절 합의): 난이도별 25골격(합계 75)을 재현 가능하게 생성해
// `sudoku/Resources/PuzzleBank.json`으로 체크인한다. Debug 유닛 테스트의 900초 상한을
// 피하려고 이 생성·전수 검증은 앱 빌드/테스트 파이프라인 밖에서 별도로 실행한다
// (`scripts/generate_puzzle_bank.sh`).
//
// 전수 검증: 각 골격이 requiresGuessing == false, countSolutions(upTo: 2) == .one,
// canonical 중복이 없음(skeletonID 유일성)을 생성 즉시 확인한다.
//
// 재현성: SeededRandomNumberGenerator를 고정 시드로 사용한다. 시드나 엔진 로직이 바뀌지
// 않으면 항상 같은 75골격이 나온다.
//
// 이 파일은 `sudoku` 타겟에 포함되지 않는다(Xcode 프로젝트 밖). engine 소스 파일들과
// 함께 `swiftc`로 별도 컴파일해서 실행한다 — 이 파일들이 Foundation/CryptoKit 외
// 의존성이 없어(UIKit·SwiftUI 없음) 가능하다.

import Foundation

// MARK: - 고정 시드 RNG (sudokuTests/Engine/TestSupport/SeededRandomNumberGenerator.swift와 동일 알고리즘)
// 테스트 타겟에 있는 타입을 이 스탠드얼론 하네스가 import할 수 없으므로 알고리즘을 그대로 복제한다.
// 두 구현이 갈라지면 재현성 계약이 깨지므로, 이 알고리즘을 바꿀 때는 두 파일을 함께 바꿔야 한다.
struct SeededRandomNumberGenerator: RandomNumberGenerator {
    private var state: (UInt64, UInt64, UInt64, UInt64)

    init(seed: UInt64) {
        var s = seed
        func next() -> UInt64 {
            s &+= 0x9e3779b97f4a7c15
            var z = s
            z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
            z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
            return z ^ (z >> 31)
        }
        state = (next(), next(), next(), next())
    }

    mutating func next() -> UInt64 {
        let result = rotl(state.1 &* 5, 7) &* 9
        let t = state.1 << 17
        state.2 ^= state.0
        state.3 ^= state.1
        state.1 ^= state.2
        state.0 ^= state.3
        state.2 ^= t
        state.3 = rotl(state.3, 45)
        return result
    }

    private func rotl(_ x: UInt64, _ k: Int) -> UInt64 {
        (x << k) | (x >> (64 - k))
    }
}

// MARK: - 실행

let seed: UInt64 = 6_003_002_001
var rng = SeededRandomNumberGenerator(seed: seed)

let entriesPerDifficulty = 25
var seenSkeletonIDs: Set<String> = []
var bundleEntries: [PuzzleBankBundleEntryHarness] = []

func digitString(_ values: [Int?]) -> String {
    values.map { value -> String in
        guard let value else { return "0" }
        return String(value)
    }.joined()
}

func digitString(_ values: [Int]) -> String {
    values.map { String($0) }.joined()
}

struct PuzzleBankBundleEntryHarness: Codable {
    var skeletonID: String
    var difficultyRaw: Int
    var puzzle: String
    var solution: String
}

struct PuzzleBankBundleDocumentHarness: Codable {
    var schemaVersion: Int
    var entries: [PuzzleBankBundleEntryHarness]
}

var totalRejections = 0
let maxRejectionsPerDifficulty = 5000

for difficulty in Difficulty.allCases {
    var collected = 0
    var rejections = 0
    print("Generating \(entriesPerDifficulty) skeletons for \(difficulty.displayName)...")
    while collected < entriesPerDifficulty {
        guard rejections < maxRejectionsPerDifficulty else {
            FileHandle.standardError.write("FATAL: exceeded rejection limit for \(difficulty.displayName)\n".data(using: .utf8)!)
            exit(1)
        }
        let generated: GeneratedPuzzle
        do {
            generated = try PuzzleGenerator.generate(difficulty: difficulty, rng: &rng)
        } catch {
            rejections += 1
            totalRejections += 1
            continue
        }
        guard !generated.analysis.requiresGuessing, generated.difficulty == difficulty else {
            rejections += 1
            totalRejections += 1
            continue
        }

        // 전수 검증: 유일해 재확인(생성기가 이미 보장하지만 하네스가 독립적으로 재검증한다).
        let solutionCount = try! Solver.countSolutions(board: generated.puzzle, upTo: 2)
        guard solutionCount == .one else {
            rejections += 1
            totalRejections += 1
            continue
        }

        let skeletonID = SudokuCanonicalizer.skeletonID(of: generated.puzzle)
        guard seenSkeletonIDs.insert(skeletonID).inserted else {
            rejections += 1
            totalRejections += 1
            continue
        }

        bundleEntries.append(
            PuzzleBankBundleEntryHarness(
                skeletonID: skeletonID,
                difficultyRaw: difficulty.rawValue,
                puzzle: digitString(generated.puzzle.cells.map(\.value)),
                solution: digitString(generated.solution.cells.map { $0.value! })
            ))
        collected += 1
        rejections = 0
        if collected % 5 == 0 {
            print("  \(difficulty.displayName): \(collected)/\(entriesPerDifficulty)")
        }
    }
}

let document = PuzzleBankBundleDocumentHarness(schemaVersion: 1, entries: bundleEntries)
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
let data = try! encoder.encode(document)

let outputPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "sudoku/Resources/PuzzleBank.json"
try! data.write(to: URL(fileURLWithPath: outputPath))

print("Wrote \(bundleEntries.count) entries to \(outputPath). Total rejections: \(totalRejections).")
