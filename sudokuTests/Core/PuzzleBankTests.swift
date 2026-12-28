import Foundation
import SwiftData
import Testing

@testable import sudoku

@MainActor
struct PuzzleBankTests {
    @Test func bundledDocumentImportsIdempotentlyAndRejectsWholeCorruptDocument() throws {
        let container = try makeContainer()
        let document = makeBundle()

        try PuzzleBankImporter.importIfNeeded(bundle: document, context: container.mainContext)
        try PuzzleBankImporter.importIfNeeded(bundle: document, context: container.mainContext)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<PuzzleBankEntry>()) == 75)

        var corrupt = document
        corrupt.entries[1].skeletonID = corrupt.entries[0].skeletonID
        do {
            try PuzzleBankImporter.importIfNeeded(bundle: corrupt, context: container.mainContext)
            Issue.record("duplicate skeletonID 문서는 거부되어야 한다")
        } catch let error as PuzzleBankImportError {
            #expect(error == .duplicateSkeletonID(corrupt.entries[0].skeletonID))
        }
        #expect(try container.mainContext.fetchCount(FetchDescriptor<PuzzleBankEntry>()) == 75)

        var mismatched = document
        mismatched.entries[0].puzzle.replaceSubrange(
            mismatched.entries[0].puzzle.startIndex...mismatched.entries[0].puzzle.startIndex,
            with: "0"
        )
        do {
            try PuzzleBankImporter.importIfNeeded(bundle: mismatched, context: container.mainContext)
            Issue.record("기존 skeletonID와 내용이 다른 문서는 거부되어야 한다")
        } catch let error as PuzzleBankImportError {
            #expect(error == .existingEntryMismatch(mismatched.entries[0].skeletonID))
        }
        #expect(try container.mainContext.fetchCount(FetchDescriptor<PuzzleBankEntry>()) == 75)
    }

    @Test func checkedInBundleHasExpectedShape() throws {
        let url = try #require(Bundle.main.url(forResource: "PuzzleBank", withExtension: "json"))
        let document = try JSONDecoder().decode(
            PuzzleBankBundleDocument.self,
            from: Data(contentsOf: url)
        )
        #expect(document.schemaVersion == PuzzleBankBundleDocument.currentSchemaVersion)
        #expect(document.entries.count == 75)
        for difficulty in Difficulty.allCases {
            #expect(document.entries.count(where: { $0.difficultyRaw == difficulty.rawValue }) == 25)
        }
        #expect(Set(document.entries.map(\.skeletonID)).count == 75)
        #expect(document.entries.allSatisfy { $0.decodedPuzzleValues() != nil })
        #expect(document.entries.allSatisfy { $0.decodedSolutionValues() != nil })
    }

    @Test func serveEnforcesGlobalCooldownAndFiveUseLifetime() throws {
        let repository = TrackingServeRepository(
            entries: (0..<20).map { makeEntry(id: "s-\($0)") }
        )
        let useCase = ServePuzzleUseCase(repository: repository, rng: { ZeroRNG() })
        var servedIDs: [String] = []

        for _ in 0..<100 {
            let outcome = try useCase.execute(difficulty: .easy)
            guard case .served(let generated) = outcome else {
                Issue.record("20개 골격은 최근 15판 쿨다운을 지키며 100회를 공급해야 한다")
                return
            }
            let id = try #require(generated.skeletonID)
            #expect(!servedIDs.suffix(PuzzleBankEntry.cooldownWindow).contains(id))
            servedIDs.append(id)
        }

        #expect(try useCase.execute(difficulty: .easy) == .temporarilyUnavailable)
        #expect(repository.entries.allSatisfy { $0.useCount == PuzzleBankEntry.lifetimeReuseLimit })
        #expect(try repository.currentMaxOrdinal() == 100)
    }

    @Test func missingOrExhaustedEntryCannotBeMarkedServed() throws {
        let container = try makeContainer()
        let repository = SwiftDataPuzzleBankRepository(context: container.mainContext)
        #expect(try repository.markServed(skeletonID: "missing", newOrdinal: 1) == false)

        let exhausted = makeEntry(id: "done", useCount: PuzzleBankEntry.lifetimeReuseLimit)
        try repository.insert(exhausted)
        #expect(try repository.markServed(skeletonID: "done", newOrdinal: 1) == false)
        #expect(exhausted.lastServedOrdinal == nil)
    }

    @Test func claimStorageFailureIsPropagatedAndNeverReturnsPuzzle() {
        let repository = FailingClaimRepository(candidate: makeEntry(id: "candidate"))
        do {
            _ = try ServePuzzleUseCase(repository: repository, rng: { ZeroRNG() })
                .execute(difficulty: .easy)
            Issue.record("claim 저장 실패는 temporarilyUnavailable로 숨기면 안 된다")
        } catch {
            #expect(error is PuzzleBankTestError)
        }
    }

    @Test func samePuzzleCanHaveIndependentAttemptProgressAndRecords() throws {
        let container = try makeContainer()
        let progress = SwiftDataGameProgressRepository(context: container.mainContext)
        var first = makeState(attemptID: "attempt-a")
        let second = makeState(attemptID: "attempt-b")
        try progress.saveProgress(first)
        try progress.saveProgress(second)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<PuzzleProgress>()) == 2)

        try progress.deleteProgress(attemptID: first.attemptID)
        let remaining = try container.mainContext.fetch(FetchDescriptor<PuzzleProgress>())
        #expect(remaining.map(\.id) == [second.attemptID])

        first.values[2] = first.solutionBoard[2]
        first.markCompleted(at: Date(timeIntervalSince1970: 1))
        let record = try #require(CompletedGameRecord(state: first, userID: "user", score: 10))
        #expect(record.id == first.attemptID)
        #expect(record.puzzleID == first.puzzleID)
        #expect(record.errorMode == .manual)
        #expect(record.mistakeLimit == nil)
        #expect(record.scoreFormulaVersion == .v1)
        #expect(record.isConditionKnown)
    }

    @Test func legacyProgressRewritePreservesAttemptAndRecomputesPuzzleHash() throws {
        let container = try makeContainer()
        let repository = SwiftDataGameProgressRepository(context: container.mainContext)
        let state = makeState(attemptID: "unused-new-attempt")
        var snapshot = GameStateSnapshot(state: state)
        snapshot.version = 4
        snapshot.puzzleID = "legacy-attempt"
        let row = PuzzleProgress(state: state, snapshotData: try JSONEncoder().encode(snapshot))
        row.id = "legacy-attempt"
        row.puzzleID = "legacy-attempt"
        container.mainContext.insert(row)
        try container.mainContext.save()

        let restored = try #require(
            try repository.loadProgresses(legacyErrorMode: .manual).active
        )
        let expectedPuzzleID = BoardIdentity.sha256Hex(
            of: Board(cells: Self.puzzleValues.map { Cell(value: $0, isGiven: $0 != nil) })
        )
        #expect(restored.attemptID == "legacy-attempt")
        #expect(restored.puzzleID == expectedPuzzleID)
        #expect(restored.errorMode == .manual)

        let rewritten = try #require(
            try container.mainContext.fetch(FetchDescriptor<PuzzleProgress>()).first
        )
        #expect(rewritten.id == "legacy-attempt")
        #expect(rewritten.puzzleID == expectedPuzzleID)
        let rewrittenSnapshot = try JSONDecoder().decode(
            GameStateSnapshot.self,
            from: rewritten.snapshotData
        )
        #expect(rewrittenSnapshot.version == 5)
    }

    @Test func refillStopsAfterBoundedConsecutiveRejections() async throws {
        let repository = RejectingRefillRepository()
        let generated = makeGeneratedPuzzle()
        let useCase = RefillPuzzleBankUseCase(
            repository: repository,
            generate: { _ in generated },
            makeSkeletonID: { _ in "duplicate" }
        )

        #expect(try await useCase.execute() == 0)
        #expect(repository.existsCallCount == RefillPuzzleBankUseCase.maxConsecutiveRejections)
        #expect(repository.insertCallCount == 0)
    }

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: PuzzleProgress.self, GameRecord.self, PuzzleBankEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    private func makeBundle() -> PuzzleBankBundleDocument {
        let puzzle = Self.puzzleValues.map { String($0 ?? 0) }.joined()
        let solution = Self.solutionValues.map(String.init).joined()
        var entries: [PuzzleBankBundleEntry] = []
        for difficulty in Difficulty.allCases {
            for index in 0..<25 {
                entries.append(
                    PuzzleBankBundleEntry(
                        skeletonID: "\(difficulty.rawValue)-\(index)",
                        difficultyRaw: difficulty.rawValue,
                        puzzle: puzzle,
                        solution: solution
                    )
                )
            }
        }
        return PuzzleBankBundleDocument(schemaVersion: 1, entries: entries)
    }

    private func makeEntry(id: String, useCount: Int = 0) -> PuzzleBankEntry {
        PuzzleBankEntry(
            skeletonID: id,
            difficulty: .easy,
            puzzleValues: Self.puzzleValues,
            solutionValues: Self.solutionValues,
            useCount: useCount
        )
    }

    private func makeState(attemptID: String) -> GameState {
        GameState(
            attemptID: attemptID,
            puzzleID: "shared-puzzle",
            skeletonID: "shared-skeleton",
            requestedDifficulty: .easy,
            difficulty: .easy,
            puzzleBoard: Self.puzzleValues,
            solutionBoard: Self.solutionValues,
            isGiven: Self.puzzleValues.map { $0 != nil },
            mistakeLimit: nil,
            errorMode: .manual,
            requiresGuessing: false
        )
    }

    private func makeGeneratedPuzzle() -> GeneratedPuzzle {
        GeneratedPuzzle(
            puzzle: Board(cells: Self.puzzleValues.map { Cell(value: $0, isGiven: $0 != nil) }),
            solution: Board(cells: Self.solutionValues.map { Cell(value: $0, isGiven: true) }),
            difficulty: .easy,
            analysis: DifficultyAnalysis(
                difficulty: .easy,
                techniqueCounts: [:],
                totalSteps: 1,
                highestTechnique: .nakedSingle,
                outcome: .solvedLogically
            )
        )
    }

    private static let solutionValues: [Int] = (0..<81).map { index in
        let row = index / 9
        let column = index % 9
        return ((row * 3 + row / 3 + column) % 9) + 1
    }
    private static let puzzleValues: [Int?] = solutionValues.enumerated().map {
        $0.offset == 2 ? nil : Optional($0.element)
    }
}

private struct ZeroRNG: RandomNumberGenerator {
    mutating func next() -> UInt64 { 0 }
}

private enum PuzzleBankTestError: Error {
    case forced
}

@MainActor
private final class TrackingServeRepository: PuzzleBankRepository {
    var entries: [PuzzleBankEntry]

    init(entries: [PuzzleBankEntry]) { self.entries = entries }

    func activeCount(difficulty: Difficulty) throws -> Int {
        entries.count { $0.difficultyRaw == difficulty.rawValue && $0.isActive }
    }

    func claimableCandidates(difficulty: Difficulty, cooldownFloor: Int) throws -> [PuzzleBankEntry] {
        entries
            .filter {
                $0.difficultyRaw == difficulty.rawValue && $0.isActive
                    && ($0.lastServedOrdinal == nil || $0.lastServedOrdinal! < cooldownFloor)
            }
            .sorted {
                if $0.useCount != $1.useCount { return $0.useCount < $1.useCount }
                let lhsOrdinal = $0.lastServedOrdinal ?? Int.min
                let rhsOrdinal = $1.lastServedOrdinal ?? Int.min
                if lhsOrdinal != rhsOrdinal { return lhsOrdinal < rhsOrdinal }
                return $0.skeletonID < $1.skeletonID
            }
    }

    func currentMaxOrdinal() throws -> Int {
        entries.compactMap(\.lastServedOrdinal).max() ?? 0
    }

    func insert(_ entry: PuzzleBankEntry) throws { entries.append(entry) }

    func markServed(skeletonID: String, newOrdinal: Int) throws -> Bool {
        guard let entry = entries.first(where: { $0.skeletonID == skeletonID }), entry.isActive else {
            return false
        }
        entry.useCount += 1
        entry.lastServedOrdinal = newOrdinal
        return true
    }

    func exists(skeletonID: String) throws -> Bool {
        entries.contains { $0.skeletonID == skeletonID }
    }
}

@MainActor
private final class FailingClaimRepository: PuzzleBankRepository {
    let candidate: PuzzleBankEntry

    init(candidate: PuzzleBankEntry) { self.candidate = candidate }

    func activeCount(difficulty: Difficulty) throws -> Int { 1 }
    func claimableCandidates(difficulty: Difficulty, cooldownFloor: Int) throws -> [PuzzleBankEntry] {
        [candidate]
    }
    func currentMaxOrdinal() throws -> Int { 0 }
    func insert(_ entry: PuzzleBankEntry) throws {}
    func markServed(skeletonID: String, newOrdinal: Int) throws -> Bool {
        throw PuzzleBankTestError.forced
    }
    func exists(skeletonID: String) throws -> Bool { true }
}

@MainActor
private final class RejectingRefillRepository: PuzzleBankRepository {
    var existsCallCount = 0
    var insertCallCount = 0

    func activeCount(difficulty: Difficulty) throws -> Int {
        difficulty == .easy ? 19 : PuzzleBankEntry.targetActiveCount
    }
    func claimableCandidates(difficulty: Difficulty, cooldownFloor: Int) throws -> [PuzzleBankEntry] { [] }
    func currentMaxOrdinal() throws -> Int { 0 }
    func insert(_ entry: PuzzleBankEntry) throws { insertCallCount += 1 }
    func markServed(skeletonID: String, newOrdinal: Int) throws -> Bool { false }
    func exists(skeletonID: String) throws -> Bool {
        existsCallCount += 1
        return true
    }
}
