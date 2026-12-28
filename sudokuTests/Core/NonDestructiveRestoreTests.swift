// sudokuTests
//
// public v1 이후 비파괴 복원 정책: 지원하지 않는 버전의 저장 payload는 어떤 경로에서도 지우거나
// 덮어쓰지 않고, 현재 버전인데 실제로 손상된 payload만 정리한다.

import Foundation
import SwiftData
import Testing

@testable import sudoku

@MainActor
struct NonDestructiveRestoreTests {
    // MARK: - 분류

    @Test func currentVersionPayloadIsRestored() throws {
        let state = Self.activeState(attemptID: "valid")
        #expect(GameStateSnapshot.restore(from: try Self.payload(state)) == .restored(state))
    }

    @Test func unknownHigherAndLowerVersionsAreUnsupportedNotCorrupted() throws {
        let state = Self.activeState(attemptID: "versioned")
        let higher = GameStateSnapshot.currentVersion + 1
        let lower = GameStateSnapshot.publicV1Version - 1

        #expect(
            GameStateSnapshot.restore(from: try Self.payload(state) { $0["version"] = higher })
                == .unsupportedVersion(higher)
        )
        #expect(
            GameStateSnapshot.restore(from: try Self.payload(state) { $0["version"] = lower })
                == .unsupportedVersion(lower)
        )
        // 지원하지 않는 버전은 나머지 구조를 해석하지 않는다. 미래 포맷이 필드를 바꿔도 보존된다.
        #expect(
            GameStateSnapshot.restore(from: Data(#"{"version": \#(higher), "future": true}"#.utf8))
                == .unsupportedVersion(higher)
        )
    }

    @Test func missingOrNonIntegerVersionIsCorrupted() throws {
        let state = Self.activeState(attemptID: "envelope")
        #expect(GameStateSnapshot.restore(from: try Self.payload(state) { $0["version"] = nil }) == .corrupted)
        #expect(
            GameStateSnapshot.restore(from: try Self.payload(state) { $0["version"] = "\(GameStateSnapshot.currentVersion)" })
                == .corrupted
        )
    }

    @Test func brokenJSONAndCurrentVersionViolationsAreCorrupted() throws {
        let state = Self.activeState(attemptID: "broken")
        #expect(GameStateSnapshot.restore(from: Data("{".utf8)) == .corrupted)
        #expect(GameStateSnapshot.restore(from: try Self.payload(state) { $0["values"] = nil }) == .corrupted)
        #expect(GameStateSnapshot.restore(from: try Self.payload(state) { $0["selectedIndices"] = [81] }) == .corrupted)
    }

    // MARK: - 저장소 정책

    @Test func loadPreservesUnsupportedRowsAndDeletesOnlyCorruptedRows() throws {
        let container = try UserDataContainer.inMemory()
        let context = container.mainContext
        let future = GameStateSnapshot.currentVersion + 1
        let past = GameStateSnapshot.publicV1Version - 1
        // 미지원 행이 가장 최근이어도 이어하기 대상이 되지 않아야 한다.
        try insertRow("future", data: Self.payload(Self.activeState(attemptID: "future")) { $0["version"] = future }, age: 0, into: context)
        try insertRow("past", data: Self.payload(Self.activeState(attemptID: "past")) { $0["version"] = past }, age: 1, into: context)
        try insertRow("active", data: Self.payload(Self.activeState(attemptID: "active")), age: 2, into: context)
        try insertRow("broken", data: Data("{".utf8), age: 3, into: context)
        try insertRow("invalid", data: Self.payload(Self.activeState(attemptID: "invalid")) { $0["selectedIndices"] = [81] }, age: 4, into: context)
        try context.save()

        var membershipChanges = 0
        let store = SwiftDataGameProgressStore(context: context, onMembershipChange: { membershipChanges += 1 })

        let restored = try store.loadProgresses()
        #expect(restored.active?.attemptID == "active")
        #expect(restored.terminal.isEmpty)
        #expect(try rowIDs(in: context) == ["active", "future", "past"])
        #expect(membershipChanges == 1)

        // 보존만 하는 재조회는 행 구성을 바꾸지 않으므로 변경 신호를 내지 않는다.
        _ = try store.loadProgresses()
        #expect(try rowIDs(in: context) == ["active", "future", "past"])
        #expect(membershipChanges == 1)
    }

    @Test func replacingActiveProgressPreservesUnsupportedRowsIncludingTerminal() throws {
        let container = try UserDataContainer.inMemory()
        let context = container.mainContext
        try insertClearingFixtureRows(into: context)

        let store = SwiftDataGameProgressStore(context: context)
        try store.replaceActiveProgress(with: Self.activeState(attemptID: "replacement"))

        #expect(try rowIDs(in: context) == ["future-completed", "replacement", "terminal"])
    }

    @Test func discardingActiveProgressesPreservesUnsupportedRowsIncludingTerminal() throws {
        let container = try UserDataContainer.inMemory()
        let context = container.mainContext
        try insertClearingFixtureRows(into: context)

        let store = SwiftDataGameProgressStore(context: context)
        try store.discardActiveProgresses()

        #expect(try rowIDs(in: context) == ["future-completed", "terminal"])
    }

    // MARK: - 설정

    @Test func unsupportedSettingsVersionIsNeverOverwritten() throws {
        let stored = AppSettingsSnapshot(
            version: AppSettingsSnapshot.currentVersion + 1,
            themeRaw: "light",
            hapticEnabled: false,
            errorLimitEnabled: false,
            numberHighlightEnabled: false
        )
        let storage = TransientAppSettingsStorage(snapshot: stored)
        let settings = AppSettings(storage: storage)
        #expect(settings.theme == .system)

        settings.theme = .dark
        settings.hapticEnabled = false

        // 변경은 이번 실행의 메모리에만 반영되고 저장된 미지원 payload는 그대로다.
        #expect(settings.theme == .dark)
        #expect(try storage.load() == stored)
    }

    @Test func settingsWithoutVersionAreCorruptedAndReplacedOnNextChange() throws {
        let suiteName = "NonDestructiveRestoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(
            Data(#"{"themeRaw": "dark", "hapticEnabled": false}"#.utf8),
            forKey: UserDefaultsAppSettingsStorage.storageKey
        )
        let storage = UserDefaultsAppSettingsStorage(userDefaults: defaults)

        let settings = AppSettings(storage: storage)
        #expect(settings.theme == .system)
        #expect(settings.hapticEnabled)

        settings.numberHighlightEnabled = false
        let replaced = try #require(try storage.load())
        #expect(replaced.version == AppSettingsSnapshot.currentVersion)
        #expect(replaced.numberHighlightEnabled == false)
    }

    // MARK: - Fixtures

    /// 활성 진행 정리 경로용 행: 기존 활성, 복원 가능한 terminal, 미지원 버전의 완료 판, 손상 행.
    private func insertClearingFixtureRows(into context: ModelContext) throws {
        try insertRow("old-active", data: Self.payload(Self.activeState(attemptID: "old-active")), age: 0, into: context)
        try insertRow("terminal", data: Self.payload(Self.completedState(attemptID: "terminal")), age: 1, into: context)
        try insertRow(
            "future-completed",
            data: Self.payload(Self.completedState(attemptID: "future-completed")) {
                $0["version"] = GameStateSnapshot.currentVersion + 1
            },
            age: 2,
            into: context
        )
        try insertRow("broken", data: Data("not-json".utf8), age: 3, into: context)
        try context.save()
    }

    private func insertRow(_ id: String, data: Data, age: TimeInterval, into context: ModelContext) throws {
        let updatedAt = Date(timeIntervalSinceReferenceDate: 800_000_000 - age)
        context.insert(
            PuzzleProgress(
                id: id,
                puzzleID: "puzzle-\(id)",
                createdAt: updatedAt,
                updatedAt: updatedAt,
                difficultyRaw: 0,
                actualDifficultyRaw: 0,
                requiresGuessing: false,
                snapshotData: data
            )
        )
    }

    private func rowIDs(in context: ModelContext) throws -> [String] {
        try context.fetch(FetchDescriptor<PuzzleProgress>()).map(\.id).sorted()
    }

    private static func payload(
        _ state: GameState,
        mutate: (inout [String: Any]) -> Void = { _ in }
    ) throws -> Data {
        let encoded = try JSONEncoder().encode(GameStateSnapshot(state: state))
        var object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        mutate(&object)
        return try JSONSerialization.data(withJSONObject: object)
    }

    private static func activeState(attemptID: String) -> GameState {
        GameState(
            attemptID: attemptID,
            puzzleID: "puzzle-\(attemptID)",
            skeletonID: nil,
            requestedDifficulty: .easy,
            difficulty: .easy,
            puzzleBoard: puzzleValues,
            solutionBoard: solutionValues,
            isGiven: puzzleValues.map { $0 != nil },
            mistakeLimit: nil,
            requiresGuessing: false
        )
    }

    private static func completedState(attemptID: String) -> GameState {
        var state = activeState(attemptID: attemptID)
        state.values[2] = state.solutionBoard[2]
        state.cellScores[2] = 100
        state.markCompleted(at: Date(timeIntervalSinceReferenceDate: 800_000_000))
        return state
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
