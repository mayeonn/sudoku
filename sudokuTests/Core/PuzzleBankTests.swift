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
        #expect(try container.mainContext.fetchCount(FetchDescriptor<PuzzleBankEntry>()) == 30)

        var corrupt = document
        corrupt.entries[1].skeletonID = corrupt.entries[0].skeletonID
        do {
            try PuzzleBankImporter.importIfNeeded(bundle: corrupt, context: container.mainContext)
            Issue.record("duplicate skeletonID 문서는 거부되어야 한다")
        } catch let error as PuzzleBankImportError {
            #expect(error == .duplicateSkeletonID(corrupt.entries[0].skeletonID))
        }
        #expect(try container.mainContext.fetchCount(FetchDescriptor<PuzzleBankEntry>()) == 30)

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
        #expect(try container.mainContext.fetchCount(FetchDescriptor<PuzzleBankEntry>()) == 30)

        let deleted = try #require(container.mainContext.fetch(FetchDescriptor<PuzzleBankEntry>()).first)
        container.mainContext.delete(deleted)
        try container.mainContext.save()
        try PuzzleBankImporter.importIfNeeded(bundle: document, context: container.mainContext)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<PuzzleBankEntry>()) == 29)
    }

    @Test func checkedInBundleHasExpectedShape() throws {
        let url = try #require(Bundle.main.url(forResource: "PuzzleBank", withExtension: "json"))
        let document = try JSONDecoder().decode(
            PuzzleBankBundleDocument.self,
            from: Data(contentsOf: url)
        )
        #expect(document.schemaVersion == PuzzleBankBundleDocument.currentSchemaVersion)
        #expect(document.entries.count == 30)
        for difficulty in Difficulty.allCases {
            #expect(document.entries.count(where: { $0.difficultyRaw == difficulty.rawValue }) == 10)
        }
        #expect(Set(document.entries.map(\.skeletonID)).count == 30)
        #expect(document.entries.allSatisfy { $0.decodedPuzzleValues() != nil })
        #expect(document.entries.allSatisfy { $0.decodedSolutionValues() != nil })
    }

    @Test func serveExcludesRecentSevenAndDeletesOnFifthClaim() throws {
        let repository = TrackingServeRepository(
            entries: (0..<10).map { makeEntry(id: "s-\($0)") }
        )
        let useCase = ServePuzzleUseCase(repository: repository, rng: { DeterministicRNG() })
        var servedIDs: [String] = []

        for _ in 0..<50 {
            let outcome = try useCase.execute(difficulty: .easy)
            guard case .served(let generated) = outcome else {
                Issue.record("10개 골격은 최근 7개 제외를 지키며 각 5회 공급되어야 한다")
                return
            }
            let id = try #require(generated.skeletonID)
            #expect(!servedIDs.suffix(PuzzleBankEntry.cooldownWindow).contains(id))
            servedIDs.append(id)
        }

        #expect(try useCase.execute(difficulty: .easy) == .temporarilyUnavailable)
        #expect(repository.entries.isEmpty)
        #expect(repository.claimCounts.values.allSatisfy { $0 == PuzzleBankEntry.lifetimeReuseLimit })
        #expect(repository.lastOrdinal == 50)
    }

    @Test func serveChoosesOnlyWithinThreeOldestEligibleEntries() throws {
        let entries = (0..<6).map { index in
            let entry = makeEntry(id: "s-\(index)")
            entry.lastServedOrdinal = index + 1
            return entry
        }
        let repository = TrackingServeRepository(entries: entries)
        let outcome = try ServePuzzleUseCase(repository: repository).execute(difficulty: .easy)
        guard case .served(let generated) = outcome else {
            Issue.record("공급 가능한 후보가 있어야 한다")
            return
        }
        let id = try #require(generated.skeletonID)
        #expect(["s-0", "s-1", "s-2"].contains(id))
    }

    @Test func missingEntryCannotBeClaimedAndFifthClaimDeletesStoredPayload() throws {
        let container = try makeContainer()
        let repository = SwiftDataPuzzleBankRepository(context: container.mainContext)
        #expect(try repository.claim(skeletonID: "missing") == false)

        let finalUse = makeEntry(id: "final", useCount: PuzzleBankEntry.lifetimeReuseLimit - 1)
        try repository.insert(finalUse)
        #expect(try repository.claim(skeletonID: "final"))
        #expect(try container.mainContext.fetchCount(FetchDescriptor<PuzzleBankEntry>()) == 0)
        let state = try #require(container.mainContext.fetch(FetchDescriptor<PuzzleBankState>()).first)
        #expect(state.lastServedOrdinal == 1)
        #expect(state.recentSkeletonIDs == ["final"])
    }

    @Test func claimStorageFailureIsPropagatedAndNeverReturnsPuzzle() {
        let repository = FailingClaimRepository(candidate: makeEntry(id: "candidate"))
        do {
            _ = try ServePuzzleUseCase(repository: repository, rng: { DeterministicRNG() })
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
        #expect(record.scoreFormulaVersion == .v3)
    }

    @Test func stagingProgressCoalescesBeforeUpdatingContextAndExplicitFlushIsImmediate() async throws {
        let container = try makeContainer()
        let repository = SwiftDataGameProgressRepository(
            context: container.mainContext,
            stagingDelayNanoseconds: 0
        )
        var state = makeState(attemptID: "staged")

        try repository.stageProgress(state)
        state.elapsedSeconds = 2
        try repository.stageProgress(state)

        await repository.waitForPendingStage()

        #expect(container.mainContext.hasChanges)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<PuzzleProgress>()) == 1)
        #expect(try repository.loadProgresses().active?.elapsedSeconds == 2)

        try repository.saveProgress(state)

        #expect(!container.mainContext.hasChanges)
    }

    @Test func replacingActiveProgressKeepsTerminalRowsAndRemovesEveryOlderActiveRow() throws {
        let container = try makeContainer()
        let repository = SwiftDataGameProgressRepository(context: container.mainContext)
        let first = makeState(attemptID: "active-a")
        let second = makeState(attemptID: "active-b")
        var terminal = makeState(attemptID: "terminal")
        terminal.isFailed = true

        try repository.saveProgress(first)
        try repository.saveProgress(second)
        try repository.saveProgress(terminal)

        let replacement = makeState(attemptID: "replacement")
        try repository.replaceActiveProgress(with: replacement)

        let rows = try container.mainContext.fetch(FetchDescriptor<PuzzleProgress>())
        #expect(Set(rows.map(\.id)) == ["replacement", "terminal"])
        #expect(try repository.loadProgresses().active?.attemptID == "replacement")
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
            for: PuzzleProgress.self, GameRecord.self, PuzzleBankEntry.self, PuzzleBankState.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    private func makeBundle() -> PuzzleBankBundleDocument {
        let puzzle = Self.puzzleValues.map { String($0 ?? 0) }.joined()
        let solution = Self.solutionValues.map(String.init).joined()
        var entries: [PuzzleBankBundleEntry] = []
        for difficulty in Difficulty.allCases {
            for index in 0..<10 {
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
        return PuzzleBankBundleDocument(
            schemaVersion: PuzzleBankBundleDocument.currentSchemaVersion,
            entries: entries
        )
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

private struct DeterministicRNG: RandomNumberGenerator {
    private var state: UInt64 = 0x9E37_79B9_7F4A_7C15

    mutating func next() -> UInt64 {
        // A constant source can leave Swift's bounded-random rejection sampling in an infinite loop.
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state
    }
}

private enum PuzzleBankTestError: Error {
    case forced
}

@MainActor
private final class TrackingServeRepository: PuzzleBankRepository {
    var entries: [PuzzleBankEntry]
    var recentIDs: [String] = []
    var lastOrdinal = 0
    var claimCounts: [String: Int] = [:]

    init(entries: [PuzzleBankEntry]) { self.entries = entries }

    func activeCount(difficulty: Difficulty) throws -> Int {
        entries.count { $0.difficultyRaw == difficulty.rawValue && $0.isActive }
    }

    func recentSkeletonIDs() throws -> [String] { recentIDs }

    func claimableCandidates(difficulty: Difficulty, excludingSkeletonIDs: Set<String>) throws -> [PuzzleBankEntry] {
        entries
            .filter {
                $0.difficultyRaw == difficulty.rawValue && $0.isActive
                    && !excludingSkeletonIDs.contains($0.skeletonID)
            }
            .sorted {
                let lhsOrdinal = $0.lastServedOrdinal ?? Int.min
                let rhsOrdinal = $1.lastServedOrdinal ?? Int.min
                if lhsOrdinal != rhsOrdinal { return lhsOrdinal < rhsOrdinal }
                return $0.skeletonID < $1.skeletonID
            }
    }

    func insert(_ entry: PuzzleBankEntry) throws { entries.append(entry) }

    func claim(skeletonID: String) throws -> Bool {
        guard let index = entries.firstIndex(where: { $0.skeletonID == skeletonID }),
            entries[index].isActive
        else {
            return false
        }
        let entry = entries[index]
        lastOrdinal += 1
        entry.useCount += 1
        entry.lastServedOrdinal = lastOrdinal
        claimCounts[skeletonID, default: 0] += 1
        recentIDs.append(skeletonID)
        if recentIDs.count > PuzzleBankEntry.cooldownWindow {
            recentIDs.removeFirst(recentIDs.count - PuzzleBankEntry.cooldownWindow)
        }
        if entry.useCount == PuzzleBankEntry.lifetimeReuseLimit {
            entries.remove(at: index)
        }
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
    func recentSkeletonIDs() throws -> [String] { [] }
    func claimableCandidates(difficulty: Difficulty, excludingSkeletonIDs: Set<String>) throws -> [PuzzleBankEntry] {
        [candidate]
    }
    func insert(_ entry: PuzzleBankEntry) throws {}
    func claim(skeletonID: String) throws -> Bool {
        throw PuzzleBankTestError.forced
    }
    func exists(skeletonID: String) throws -> Bool { true }
}

@MainActor
private final class RejectingRefillRepository: PuzzleBankRepository {
    var existsCallCount = 0
    var insertCallCount = 0

    func activeCount(difficulty: Difficulty) throws -> Int {
        difficulty == .easy ? 9 : PuzzleBankEntry.targetActiveCount
    }
    func recentSkeletonIDs() throws -> [String] { [] }
    func claimableCandidates(difficulty: Difficulty, excludingSkeletonIDs: Set<String>) throws -> [PuzzleBankEntry] {
        []
    }
    func insert(_ entry: PuzzleBankEntry) throws { insertCallCount += 1 }
    func claim(skeletonID: String) throws -> Bool { false }
    func exists(skeletonID: String) throws -> Bool {
        existsCallCount += 1
        return true
    }
}
