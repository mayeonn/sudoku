// sudokuTests
//
// v1 launch scope 6.1: UserData와 PuzzleBank가 물리 store·schema·container·backup 정책에서
// 분리되고, PuzzleBank 손상·폐기·backup 복원 후 부재가 사용자 진행·기록에 닿지 않는지 검증한다.

import Foundation
import SwiftData
import Testing

@testable import sudoku

@MainActor
struct PersistentStoreSeparationTests {
    /// 현재 최신 schema가 public v1이라는 사실을 고정한다. `UserDataSchemaV2`와 migration stage를
    /// 추가하면 이 테스트는 의도적으로 실패하므로, 최신 schema·plan 구성에 맞게 함께 갱신한다.
    /// public v1 데이터의 복원 보장은 `PublicV1MigrationRegressionTests`가 소유한다.
    @Test func userDataContainerUsesPublicV1SchemaAndMigrationPlan() throws {
        let container = try UserDataContainer.inMemory()

        #expect(UserDataSchemaV1.versionIdentifier == Schema.Version(1, 0, 0))
        #expect(container.schema.version == UserDataSchemaV1.versionIdentifier)
        #expect(container.migrationPlan != nil)
        #expect(UserDataMigrationPlan.schemas.count == 1)
        #expect(UserDataMigrationPlan.schemas[0] == UserDataSchemaV1.self)
        #expect(UserDataMigrationPlan.stages.isEmpty)
        #expect(entityNames(of: container) == ["GameRecord", "PuzzleProgress"])
    }

    @Test func storesUseSeparateURLsSchemasAndBackupPolicies() throws {
        let layout = try makeTemporaryLayout()
        defer { removeTemporaryLayout(layout) }

        let userData = try UserDataContainer.open(layout: layout)
        let bank = try PuzzleBankContainer.open(layout: layout)
        try saveUserData(into: userData)
        try importBundle(into: bank)

        #expect(userData.configurations.map { resolvedPath($0.url) } == [resolvedPath(layout.userDataStoreURL)])
        #expect(bank.configurations.map { resolvedPath($0.url) } == [resolvedPath(layout.puzzleBankStoreURL)])
        #expect(entityNames(of: userData) == ["GameRecord", "PuzzleProgress"])
        #expect(entityNames(of: bank) == ["PuzzleBankEntry", "PuzzleBankState"])

        // PuzzleBank store와 sidecar는 모두 제외된 전용 디렉터리 안에 있다.
        #expect(try isExcludedFromBackup(layout.puzzleBankDirectory))
        #expect(try fileNames(in: layout.puzzleBankDirectory).contains("PuzzleBank.store"))
        #expect(try fileNames(in: layout.puzzleBankDirectory).allSatisfy { $0.hasPrefix("PuzzleBank.store") })

        // UserData 경로와 공통 상위 경로에는 제외 속성을 적용하지 않는다.
        #expect(try !isExcludedFromBackup(layout.rootDirectory))
        #expect(try !isExcludedFromBackup(layout.userDataDirectory))
        #expect(try !isExcludedFromBackup(layout.userDataStoreURL))
        #expect(try fileNames(in: layout.userDataDirectory).allSatisfy { $0.hasPrefix("UserData.store") })
    }

    @Test func corruptPuzzleBankIsRebuiltWithoutTouchingUserData() throws {
        let layout = try makeTemporaryLayout()
        defer { removeTemporaryLayout(layout) }

        do {
            let userData = try UserDataContainer.open(layout: layout)
            try saveUserData(into: userData)
            let bank = try PuzzleBankContainer.open(layout: layout)
            try importBundle(into: bank)
        }
        let userDataFilesBefore = try fileNames(in: layout.userDataDirectory)

        // store와 sidecar를 SQLite로 읽을 수 없는 내용으로 바꾼다.
        for name in try fileNames(in: layout.puzzleBankDirectory) {
            try FileManager.default.removeItem(at: layout.puzzleBankDirectory.appending(path: name))
        }
        try Data(repeating: 0xA5, count: 4096).write(to: layout.puzzleBankStoreURL)

        let rebuilt = try PuzzleBankContainer.open(layout: layout)
        #expect(try rebuilt.mainContext.fetchCount(FetchDescriptor<PuzzleBankEntry>()) == 0)
        try importBundle(into: rebuilt)
        #expect(try rebuilt.mainContext.fetchCount(FetchDescriptor<PuzzleBankEntry>()) == 30)
        #expect(try isExcludedFromBackup(layout.puzzleBankDirectory))

        #expect(try fileNames(in: layout.userDataDirectory) == userDataFilesBefore)
        try expectUserDataPreserved(in: UserDataContainer.open(layout: layout))
    }

    /// 기기 backup 복원은 제외된 PuzzleBank 디렉터리 없이 UserData만 되돌린다. 명시적 폐기도 같은
    /// 상태를 만든다. 두 경우 모두 진행·기록은 유지되고 뱅크는 번들 import로 재구성된다.
    @Test func resetOrRestoredPuzzleBankIsRebuiltAndUserDataIsPreserved() throws {
        let layout = try makeTemporaryLayout()
        defer { removeTemporaryLayout(layout) }

        do {
            let userData = try UserDataContainer.open(layout: layout)
            try saveUserData(into: userData)
            let bank = try PuzzleBankContainer.open(layout: layout)
            try importBundle(into: bank)
            let repository = SwiftDataPuzzleBankRepository(context: bank.mainContext)
            let claimed = try #require(bank.mainContext.fetch(FetchDescriptor<PuzzleBankEntry>()).first)
            #expect(try repository.claim(skeletonID: claimed.skeletonID))
        }

        try PuzzleBankContainer.destroy(layout: layout)
        #expect(!FileManager.default.fileExists(atPath: layout.puzzleBankDirectory.path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: layout.userDataStoreURL.path(percentEncoded: false)))

        try expectUserDataPreserved(in: UserDataContainer.open(layout: layout))

        let rebuilt = try PuzzleBankContainer.open(layout: layout)
        #expect(try rebuilt.mainContext.fetch(FetchDescriptor<PuzzleBankState>()).isEmpty)
        try importBundle(into: rebuilt)
        #expect(try rebuilt.mainContext.fetchCount(FetchDescriptor<PuzzleBankEntry>()) == 30)
        let state = try #require(rebuilt.mainContext.fetch(FetchDescriptor<PuzzleBankState>()).first)
        #expect(state.hasImportedBundle)
        #expect(state.lastServedOrdinal == 0)
        #expect(try isExcludedFromBackup(layout.puzzleBankDirectory))
    }

    /// v1 launch scope 6.2: 완료 기록·진행은 계정과 무관한 로컬 게임 사실만 저장한다.
    /// 미래의 계정 귀속은 별도 `RecordAttribution`이 소유한다.
    @Test func userDataSchemaHasNoAccountOwnershipFields() {
        let propertyNames = UserDataContainer.schema.entities.flatMap { $0.properties.map { $0.name.lowercased() } }
        #expect(!propertyNames.isEmpty)
        #expect(!propertyNames.contains { $0.contains("user") || $0.contains("account") })
    }

    /// 사용자 데이터는 재생성할 수 없으므로 open 실패를 폐기·재작성으로 회복하지 않는다.
    @Test func unreadableUserDataStoreFailsWithoutBeingDeletedOrRewritten() throws {
        let layout = try makeTemporaryLayout()
        defer { removeTemporaryLayout(layout) }
        try FileManager.default.createDirectory(at: layout.userDataDirectory, withIntermediateDirectories: true)
        let unreadable = Data(repeating: 0x5A, count: 4096)
        try unreadable.write(to: layout.userDataStoreURL)

        let loader = UserDataStoreLoader(open: { try UserDataContainer.open(layout: layout) })
        guard case .failed = loader.state else {
            Issue.record("읽을 수 없는 UserData store는 실패 상태여야 한다")
            return
        }
        loader.retry()
        guard case .failed = loader.state else {
            Issue.record("재시도도 같은 store를 폐기하지 않고 실패해야 한다")
            return
        }
        #expect(try Data(contentsOf: layout.userDataStoreURL) == unreadable)
    }

    @Test func userDataLoaderRetriesOnlyAfterFailureAndKeepsOpenedContainer() throws {
        var attempts = 0
        let container = try UserDataContainer.inMemory()
        let loader = UserDataStoreLoader(open: {
            attempts += 1
            if attempts == 1 { throw CocoaError(.fileWriteOutOfSpace) }
            return container
        })
        guard case .failed = loader.state else {
            Issue.record("첫 open 실패는 실패 상태여야 한다")
            return
        }

        loader.retry()
        guard case .ready(let opened) = loader.state else {
            Issue.record("원인 해소 후 재시도는 store를 열어야 한다")
            return
        }

        loader.retry()
        #expect(attempts == 2)
        guard case .ready(let stillOpened) = loader.state else {
            Issue.record("열린 store는 retry로 교체되지 않아야 한다")
            return
        }
        #expect(stillOpened === opened)
    }

    /// 디렉터리 준비·backup 제외 실패는 store 손상이 아니므로 cache를 폐기하지 않는다.
    @Test func puzzleBankDirectoryPreparationFailureDoesNotDestroyCache() throws {
        let layout = try makeTemporaryLayout()
        defer { removeTemporaryLayout(layout) }
        // 디렉터리 경로를 일반 파일이 차지하면 createDirectory가 실패한다.
        let occupantURL = layout.rootDirectory.appending(path: "PuzzleBank", directoryHint: .notDirectory)
        let occupant = Data("occupied".utf8)
        try occupant.write(to: occupantURL)

        #expect(throws: (any Error).self) {
            try PuzzleBankContainer.open(layout: layout)
        }
        #expect(try Data(contentsOf: occupantURL) == occupant)
    }

    // MARK: - Fixtures

    private func saveUserData(into container: ModelContainer) throws {
        try SwiftDataGameProgressStore(context: container.mainContext)
            .saveProgress(Self.makeState(attemptID: "active"))

        var completed = Self.makeState(attemptID: "completed")
        completed.values[2] = completed.solutionBoard[2]
        completed.markCompleted(at: Date(timeIntervalSince1970: 1))
        let record = try #require(CompletedGameRecord(state: completed, score: 10))
        try SwiftDataGameRecordStore(context: container.mainContext).save(record)
    }

    private func expectUserDataPreserved(in container: ModelContainer) throws {
        let progresses = try SwiftDataGameProgressStore(context: container.mainContext).loadProgresses()
        #expect(progresses.active?.attemptID == "active")
        let records = try SwiftDataGameRecordStore(context: container.mainContext).fetchAll()
        #expect(records.map(\.id) == ["completed"])
    }

    private func importBundle(into container: ModelContainer) throws {
        let url = try #require(Bundle.main.url(forResource: "PuzzleBank", withExtension: "json"))
        let document = try JSONDecoder().decode(PuzzleBankBundleDocument.self, from: Data(contentsOf: url))
        try PuzzleBankImporter.importIfNeeded(bundle: document, context: container.mainContext)
    }

    private func makeTemporaryLayout() throws -> PersistentStoreLayout {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "PersistentStoreSeparationTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return PersistentStoreLayout(rootDirectory: root)
    }

    private func removeTemporaryLayout(_ layout: PersistentStoreLayout) {
        try? FileManager.default.removeItem(at: layout.rootDirectory)
    }

    private func isExcludedFromBackup(_ url: URL) throws -> Bool {
        // 같은 URL 인스턴스의 resource cache가 아니라 파일 시스템의 현재 값을 읽는다.
        let fresh = URL(filePath: url.path(percentEncoded: false))
        return try fresh.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
    }

    private func fileNames(in directory: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)).sorted()
    }

    private func resolvedPath(_ url: URL?) -> String? {
        url?.resolvingSymlinksInPath().standardizedFileURL.path(percentEncoded: false)
    }

    private func entityNames(of container: ModelContainer) -> [String] {
        container.schema.entities.map(\.name).sorted()
    }

    private static func makeState(attemptID: String) -> GameState {
        GameState(
            attemptID: attemptID,
            puzzleID: "puzzle-\(attemptID)",
            skeletonID: "skeleton-\(attemptID)",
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
