// sudokuTests
//
// v1 launch scope 6.3: 앱 루트가 조립한 로컬 store factory가 주입된 UserData container만 사용하고,
// 화면별로 새로 만든 store끼리 같은 로컬 기록·진행을 관찰하고, View에는 SwiftData 모델 대신
// 행 구성 변경 신호만 제공하는지 검증한다.

import Foundation
import Testing

@testable import sudoku

@MainActor
struct LocalGameStoresTests {
    @Test func factoryStoresShareTheInjectedUserDataContainer() throws {
        let container = try UserDataContainer.inMemory()
        let stores = LocalGameStores(container: container)

        var completed = Self.makeState(attemptID: "completed")
        completed.values[2] = completed.solutionBoard[2]
        completed.markCompleted(at: Date(timeIntervalSince1970: 1))
        let record = try #require(CompletedGameRecord(state: completed, score: 10))
        try stores.makeRecordStore().save(record)
        try stores.makeProgressStore().saveProgress(Self.makeState(attemptID: "active"))

        #expect(try stores.makeRecordStore().fetchAll().map(\.id) == ["completed"])
        #expect(try stores.makeProgressStore().loadProgresses().active?.attemptID == "active")
    }

    @Test func membershipRevisionChangesOnlyWhenRowsAreInsertedOrDeleted() throws {
        let stores = LocalGameStores(container: try UserDataContainer.inMemory())
        let progressStore = stores.makeProgressStore()
        let recordStore = stores.makeRecordStore()
        let active = Self.makeState(attemptID: "active")

        #expect(stores.membershipRevision == 0)
        try progressStore.saveProgress(active)
        #expect(stores.membershipRevision == 1)

        // 같은 행의 snapshot 내용만 바뀌면 Home 재조회 신호를 만들지 않는다.
        try progressStore.saveProgress(active)
        #expect(stores.membershipRevision == 1)

        var completed = Self.makeState(attemptID: "completed")
        completed.values[2] = completed.solutionBoard[2]
        completed.markCompleted(at: Date(timeIntervalSince1970: 1))
        let record = try #require(CompletedGameRecord(state: completed, score: 10))
        try recordStore.save(record)
        #expect(stores.membershipRevision == 2)

        // 멱등 저장은 새 행을 만들지 않는다.
        try recordStore.save(record)
        #expect(stores.membershipRevision == 2)

        try progressStore.deleteProgress(attemptID: active.attemptID)
        #expect(stores.membershipRevision == 3)
    }

    private static func makeState(attemptID: String) -> GameState {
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

    private static let solutionValues: [Int] = (0..<81).map { index in
        let row = index / 9
        let column = index % 9
        return ((row * 3 + row / 3 + column) % 9) + 1
    }
    private static let puzzleValues: [Int?] = solutionValues.enumerated().map {
        $0.offset == 2 ? nil : Optional($0.element)
    }
}
