// sudokuTests
//
// 명시적 진행 저장(background 전환·화면 이탈·닫기)의 실패를 버리지 않고 재시도·안내·확인으로
// 회복하는지 검증한다(v1 launch scope 4.6). 입력 중 보조 저장(stage)의 실패는 다음 명시적 저장이
// 덮으므로 안내 대상이 아니다.

import Foundation
import Testing

@testable import sudoku

@MainActor
struct GameProgressDurabilityTests {
    @Test func stageFailureDuringInputIsNotReportedAsUnsaved() {
        let store = DurabilityTestStore()
        store.stageError = DurabilityTestError.forced
        let model = GameViewModel(initialState: Self.state(emptyIndices: [2, 3]), progressStore: store, recordStore: store)

        model.handleTap(index: 3)
        model.handleNumberTap(number: Self.solution[3])

        #expect(store.stageCallCount > 0)
        #expect(!model.hasUnsavedProgress)
    }

    @Test func backgroundSaveFailureIsKeptAndRetriedWhenSceneBecomesActive() {
        let store = DurabilityTestStore()
        let model = GameViewModel(initialState: Self.state(emptyIndices: [2, 3]), progressStore: store, recordStore: store)

        store.saveError = DurabilityTestError.forced
        model.pauseTimerAndSave()
        #expect(model.hasUnsavedProgress)

        // 원인이 남아 있으면 활성화 재시도도 실패하고 안내가 유지된다.
        model.handleSceneActivated()
        #expect(model.hasUnsavedProgress)

        store.saveError = nil
        model.handleSceneActivated()
        #expect(!model.hasUnsavedProgress)
        #expect(store.savedStates.last?.attemptID == model.state.attemptID)
    }

    @Test func unsavedProgressIsRetriedWithExplicitSaveOnTheTenSecondTick() {
        let store = DurabilityTestStore()
        let model = GameViewModel(initialState: Self.state(emptyIndices: [2, 3]), progressStore: store, recordStore: store)

        store.saveError = DurabilityTestError.forced
        model.pauseTimerAndSave()
        store.saveError = nil
        let savesBefore = store.saveCallCount
        let stagesBefore = store.stageCallCount

        for _ in 0..<10 { model.tick() }

        #expect(store.saveCallCount == savesBefore + 1)
        #expect(store.stageCallCount == stagesBefore)
        #expect(!model.hasUnsavedProgress)

        // 저장이 회복된 뒤의 주기 저장은 다시 stage 경로를 쓴다.
        for _ in 0..<10 { model.tick() }
        #expect(store.saveCallCount == savesBefore + 1)
        #expect(store.stageCallCount == stagesBefore + 1)
    }

    @Test func exitWithFailedSaveRequestsConfirmationAndRetryCanSucceed() {
        let store = DurabilityTestStore()
        let model = GameViewModel(initialState: Self.state(emptyIndices: [2, 3]), progressStore: store, recordStore: store)

        store.saveError = DurabilityTestError.forced
        #expect(!model.prepareForUserExit())
        #expect(model.isExitSaveFailurePresented)
        #expect(model.hasUnsavedProgress)

        model.dismissExitSaveFailure()
        #expect(!model.isExitSaveFailurePresented)

        store.saveError = nil
        #expect(model.prepareForUserExit())
        #expect(!model.isExitSaveFailurePresented)
        #expect(!model.hasUnsavedProgress)
    }

    @Test func successfulExitSavesTheLatestState() {
        let store = DurabilityTestStore()
        let model = GameViewModel(initialState: Self.state(emptyIndices: [2, 3]), progressStore: store, recordStore: store)
        model.handleTap(index: 3)
        model.handleNumberTap(number: Self.solution[3])

        #expect(model.prepareForUserExit())
        #expect(store.savedStates.last?.values[3] == Self.solution[3])
    }

    /// 종료된 판의 내구성은 terminal checkpoint가 소유한다. 진행 중 저장 실패 안내는 내리고,
    /// 닫기는 진행 저장을 다시 요구하지 않는다.
    @Test func terminalGameClearsUnsavedWarningAndExitsWithoutProgressSave() {
        let store = DurabilityTestStore()
        let model = GameViewModel(initialState: Self.state(emptyIndices: [2]), progressStore: store, recordStore: store)

        store.saveError = DurabilityTestError.forced
        model.pauseTimerAndSave()
        #expect(model.hasUnsavedProgress)

        store.saveError = nil
        model.handleTap(index: 2)
        model.handleNumberTap(number: Self.solution[2])
        #expect(model.state.isCompleted)
        #expect(!model.hasUnsavedProgress)

        store.saveError = DurabilityTestError.forced
        let savesBefore = store.saveCallCount
        #expect(model.prepareForUserExit())
        #expect(store.saveCallCount == savesBefore)
        #expect(!model.isExitSaveFailurePresented)
    }

    // MARK: - Fixtures

    private static let solution: [Int] = (0..<81).map { index in
        let row = index / 9
        let column = index % 9
        return ((row * 3 + row / 3 + column) % 9) + 1
    }

    private static func state(emptyIndices: Set<Int>) -> GameState {
        let puzzle: [Int?] = solution.enumerated().map { emptyIndices.contains($0.offset) ? nil : $0.element }
        return GameState(
            attemptID: "durability",
            puzzleID: "durability-puzzle",
            skeletonID: nil,
            requestedDifficulty: .easy,
            difficulty: .easy,
            puzzleBoard: puzzle,
            solutionBoard: solution,
            isGiven: puzzle.map { $0 != nil },
            mistakeLimit: 3,
            requiresGuessing: false
        )
    }
}

private enum DurabilityTestError: Error {
    case forced
}

@MainActor
private final class DurabilityTestStore: LocalGameProgressStore, LocalGameRecordStore {
    var stageError: Error?
    var saveError: Error?
    private(set) var savedStates: [GameState] = []
    private(set) var records: [CompletedGameRecord] = []
    private(set) var stageCallCount = 0
    private(set) var saveCallCount = 0

    func loadProgresses() throws -> RestoredGameProgresses {
        RestoredGameProgresses(active: nil, terminal: [])
    }

    func stageProgress(_ state: GameState) throws {
        stageCallCount += 1
        if let stageError { throw stageError }
    }

    func saveProgress(_ state: GameState) throws {
        saveCallCount += 1
        if let saveError { throw saveError }
        savedStates.append(state)
    }

    func discardActiveProgresses() throws {}
    func deleteProgress(attemptID: String) throws {}
    func save(_ record: CompletedGameRecord) throws { records.append(record) }
    func fetchAll() throws -> [CompletedGameRecord] { records }
}
