// PuzzleBankImporter.swift
// sudoku
//
// 번들 뱅크 JSON의 저비용 구조 검증과 멱등 import(6-3b, 9-4절 합의).
//
// 검증 대상: schemaVersion 일치 · 난이도별 정확히 10개 · skeletonID 유일성 · 81칸 길이 ·
// 값 범위(puzzle 0...9, solution 1...9) · given(0이 아닌 자리)과 solution 대응(같은 값).
// canonical ID 재계산, solver 실행, 유일해 검사는 여기서 하지 않는다 — 오프라인 하네스가
// 이미 전수로 검증했고, 런타임 import는 그 결과를 신뢰한다.
//
// 이미 존재하는 skeletonID는 건너뛴다(멱등). 검증 실패 항목이 있으면 **문서 전체를 거부**하고
// 아무것도 insert하지 않는다 — 부분 import가 만드는 "난이도별 정확히 10개" 불변식 위반을
// 막기 위해서다. insert는 단일 save·rollback 경계에서 수행한다.

import Foundation
import SwiftData

nonisolated enum PuzzleBankImportError: Error, Equatable {
    case unsupportedSchemaVersion(Int)
    case wrongEntryCount(difficulty: Int, expected: Int, actual: Int)
    case duplicateSkeletonID(String)
    case existingEntryMismatch(String)
    case malformedEntry(skeletonID: String)
    case givenSolutionMismatch(skeletonID: String)
}

@MainActor
enum PuzzleBankImporter {
    static let expectedEntriesPerDifficulty = 10

    /// 문서를 검증하고, 아직 뱅크에 없는 골격만 삽입한다. 이미 스토어에 골격이 하나라도
    /// 있는 난이도가 있어도(예: 이전 실행에서 일부만 import) 문서 자체의 구조는 항상
    /// 전체 검증한다 — 신뢰 경계는 "번들 문서 하나"이지 "이번에 새로 넣을 부분집합"이 아니다.
    static func importIfNeeded(bundle: PuzzleBankBundleDocument, context: ModelContext) throws {
        guard bundle.schemaVersion == PuzzleBankBundleDocument.currentSchemaVersion else {
            throw PuzzleBankImportError.unsupportedSchemaVersion(bundle.schemaVersion)
        }

        var seenIDs: Set<String> = []
        var countsByDifficulty: [Int: Int] = [:]
        var decodedEntries: [(entry: PuzzleBankBundleEntry, puzzle: [Int?], solution: [Int])] = []

        for entry in bundle.entries {
            guard seenIDs.insert(entry.skeletonID).inserted else {
                throw PuzzleBankImportError.duplicateSkeletonID(entry.skeletonID)
            }
            guard Difficulty(rawValue: entry.difficultyRaw) != nil,
                let puzzleValues = entry.decodedPuzzleValues(),
                let solutionValues = entry.decodedSolutionValues()
            else {
                throw PuzzleBankImportError.malformedEntry(skeletonID: entry.skeletonID)
            }
            for i in 0..<81 {
                if let given = puzzleValues[i], given != solutionValues[i] {
                    throw PuzzleBankImportError.givenSolutionMismatch(skeletonID: entry.skeletonID)
                }
            }
            countsByDifficulty[entry.difficultyRaw, default: 0] += 1
            decodedEntries.append((entry, puzzleValues, solutionValues))
        }

        for difficulty in Difficulty.allCases {
            let actual = countsByDifficulty[difficulty.rawValue] ?? 0
            guard actual == expectedEntriesPerDifficulty else {
                throw PuzzleBankImportError.wrongEntryCount(
                    difficulty: difficulty.rawValue,
                    expected: expectedEntriesPerDifficulty,
                    actual: actual
                )
            }
        }

        let singletonID = PuzzleBankState.singletonID
        let stateDescriptor = FetchDescriptor<PuzzleBankState>(
            predicate: #Predicate { $0.id == singletonID }
        )
        let existingState = try context.fetch(stateDescriptor).first
        if existingState?.hasImportedBundle == true {
            // 순환 풀에서 삭제된 번들 원본은 다시 넣지 않는다. 아직 활성인 번들 ID만 내용이
            // 일치하는지 확인해 리소스 교체 실수를 조기에 드러낸다.
            for (entry, puzzleValues, solutionValues) in decodedEntries {
                let skeletonID = entry.skeletonID
                let descriptor = FetchDescriptor<PuzzleBankEntry>(
                    predicate: #Predicate { $0.skeletonID == skeletonID }
                )
                if let existing = try context.fetch(descriptor).first,
                    existing.difficultyRaw != entry.difficultyRaw
                        || existing.puzzleValues != puzzleValues
                        || existing.solutionValues != solutionValues
                {
                    throw PuzzleBankImportError.existingEntryMismatch(entry.skeletonID)
                }
            }
            return
        }

        var entriesToInsert: [(PuzzleBankBundleEntry, [Int?], [Int], Difficulty)] = []
        for (entry, puzzleValues, solutionValues) in decodedEntries {
            let skeletonID = entry.skeletonID
            let descriptor = FetchDescriptor<PuzzleBankEntry>(
                predicate: #Predicate { $0.skeletonID == skeletonID }
            )
            guard let difficulty = Difficulty(rawValue: entry.difficultyRaw) else { continue }
            if let existing = try context.fetch(descriptor).first {
                guard existing.difficultyRaw == entry.difficultyRaw,
                    existing.puzzleValues == puzzleValues,
                    existing.solutionValues == solutionValues
                else {
                    throw PuzzleBankImportError.existingEntryMismatch(entry.skeletonID)
                }
                continue
            }
            entriesToInsert.append((entry, puzzleValues, solutionValues, difficulty))
        }

        for (entry, puzzleValues, solutionValues, difficulty) in entriesToInsert {
            context.insert(
                PuzzleBankEntry(
                    skeletonID: entry.skeletonID,
                    difficulty: difficulty,
                    puzzleValues: puzzleValues,
                    solutionValues: solutionValues
                )
            )
        }
        let state = existingState ?? PuzzleBankState()
        if state.modelContext == nil { context.insert(state) }
        state.hasImportedBundle = true
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
