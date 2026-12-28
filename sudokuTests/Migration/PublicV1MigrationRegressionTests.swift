// PublicV1MigrationRegressionTests.swift
// sudokuTests
//
// public v1 사용자 데이터가 **최신 빌드의 운영 load 경로**로 복원되는지 검증하는 migration 회귀
// 테스트의 소유 위치다(IMPLEMENTATION_PLAN P0-3).
//
// 규칙:
// - fixture와 이 파일의 기대값은 출시 후 수정하지 않는다. 의미가 같은 값으로 복원돼야 한다.
// - 저장 포맷이나 UserData schema를 바꿔 이 테스트가 실패하면, 기대값이 아니라 운영 코드에
//   public v1 → 최신 변환(snapshot decoder 분기 또는 `UserDataMigrationPlan` stage)을 추가한다.
// - 예외: 제품 결정으로 public v1 데이터의 의미를 의도적으로 바꾸는 변환(필드 폐기, 값 재해석
//   등)만 기대값을 바꿀 수 있다. 이때 같은 변경에서 결정·이유·영향받는 필드를
//   `IMPLEMENTATION_PLAN.md`에 기록하고, 바뀐 기대값 옆에 그 결정을 가리키는 주석을 남긴다.
//   fixture 파일 자체는 어떤 경우에도 수정하지 않는다.
// - 새 공개 버전이 생기면 그 버전의 fixture와 회귀 테스트를 이 폴더에 함께 추가한다.

import Foundation
import SwiftData
import Testing

@testable import sudoku

@MainActor
struct PublicV1MigrationRegressionTests {
    @Test func publicV1SwiftDataSchemaSignatureIsFrozen() {
        let schema = Schema(versionedSchema: UserDataSchemaV1.self)
        let actual = schema.entities
            .map { EntitySignature(entity: $0) }
            .sorted { $0.name < $1.name }

        #expect(actual == Self.publicV1SchemaSignature)
    }

    @Test func activeProgressSnapshotRestores() throws {
        let result = GameStateSnapshot.restore(from: try PublicV1Fixture.activeGameState.data())
        guard case .restored(let state) = result else {
            Issue.record("public v1 snapshot은 복원돼야 한다: \(result)")
            return
        }
        Self.expectPublicV1Active(state)
    }

    @Test func completedProgressSnapshotRestores() throws {
        let result = GameStateSnapshot.restore(from: try PublicV1Fixture.completedGameState.data())
        guard case .restored(let state) = result else {
            Issue.record("public v1 snapshot은 복원돼야 한다: \(result)")
            return
        }
        Self.expectPublicV1Completed(state)
    }

    @Test func malformedPublicV1SnapshotIsCorruptedNotUnsupported() throws {
        var object = try #require(
            JSONSerialization.jsonObject(with: try PublicV1Fixture.activeGameState.data())
                as? [String: Any]
        )
        object["selectedIndices"] = [81]
        let data = try JSONSerialization.data(withJSONObject: object)
        #expect(GameStateSnapshot.restore(from: data) == .corrupted)
    }

    @Test func settingsRestoreThroughUserDefaultsStorage() throws {
        let suiteName = "PublicV1MigrationRegressionTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(
            try PublicV1Fixture.appSettings.data(),
            forKey: UserDefaultsAppSettingsStorage.storageKey
        )

        let settings = AppSettings(storage: UserDefaultsAppSettingsStorage(userDefaults: defaults))

        #expect(settings.theme == .dark)
        #expect(!settings.hapticEnabled)
        #expect(settings.errorLimitEnabled)
        #expect(!settings.numberHighlightEnabled)
    }

    /// public v1 schema로 만든 store를 최신 `UserDataContainer`(최신 schema + migration plan)로 열고,
    /// 운영 store를 통해 진행·완료 기록을 복원한다.
    @Test func publicV1UserDataStoreOpensAndRestoresThroughCurrentStores() throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "PublicV1MigrationRegressionTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let layout = PersistentStoreLayout(rootDirectory: root)
        try FileManager.default.createDirectory(at: layout.userDataDirectory, withIntermediateDirectories: true)

        do {
            let v1Schema = Schema(versionedSchema: UserDataSchemaV1.self)
            let configuration = ModelConfiguration(
                UserDataContainer.configurationName,
                schema: v1Schema,
                url: layout.userDataStoreURL,
                cloudKitDatabase: .none
            )
            let v1Container = try ModelContainer(for: v1Schema, configurations: configuration)
            let context = v1Container.mainContext
            for (fixture, id) in [
                (PublicV1Fixture.activeGameState, "public-v1-attempt"),
                (.completedGameState, "public-v1-completed-attempt"),
            ] {
                context.insert(
                    UserDataSchemaV1.PuzzleProgress(
                        id: id,
                        puzzleID: "\(id)-row",
                        createdAt: Self.rowDate,
                        updatedAt: Self.rowDate,
                        difficultyRaw: 0,
                        actualDifficultyRaw: 0,
                        requiresGuessing: false,
                        snapshotData: try fixture.data()
                    )
                )
            }
            context.insert(
                UserDataSchemaV1.GameRecord(
                    id: "public-v1-record",
                    puzzleID: "public-v1-record-puzzle",
                    skeletonID: "public-v1-record-skeleton",
                    difficultyRaw: 2,
                    elapsedSeconds: 615,
                    mistakeCount: 1,
                    hintsUsed: 2,
                    completedAt: Self.recordDate,
                    requiresGuessing: false,
                    score: 4321,
                    mistakeLimit: 3,
                    scoreFormulaVersionRaw: 3
                )
            )
            try context.save()
        }

        let current = try UserDataContainer.open(layout: layout)
        let progressStore = SwiftDataGameProgressStore(context: current.mainContext)
        let progresses = try progressStore.loadProgresses()
        let active = try #require(progresses.active)
        Self.expectPublicV1Active(active)
        let completed = try #require(progresses.terminal.only)
        Self.expectPublicV1Completed(completed)

        // 읽기는 v7 행을 파괴하지 않고 복원하며, 다음 정상 저장부터 현재 v8 payload로 전진한다.
        let preserved = try #require(
            current.mainContext.fetch(
                FetchDescriptor<PuzzleProgress>(
                    predicate: #Predicate { $0.id == "public-v1-attempt" }
                )
            ).first
        )
        let preservedObject = try #require(
            JSONSerialization.jsonObject(with: preserved.snapshotData) as? [String: Any]
        )
        #expect(preservedObject["version"] as? Int == GameStateSnapshot.publicV1Version)
        #expect(preservedObject["appliedHintSteps"] == nil)

        try progressStore.saveProgress(active)
        let rewritten = try #require(
            current.mainContext.fetch(
                FetchDescriptor<PuzzleProgress>(
                    predicate: #Predicate { $0.id == "public-v1-attempt" }
                )
            ).first
        )
        let rewrittenObject = try #require(
            JSONSerialization.jsonObject(with: rewritten.snapshotData) as? [String: Any]
        )
        #expect(rewrittenObject["version"] as? Int == GameStateSnapshot.currentVersion)
        #expect((rewrittenObject["appliedHintSteps"] as? [[String: Any]])?.isEmpty == true)

        let records = try SwiftDataGameRecordStore(context: current.mainContext).fetchAll()
        #expect(
            records == [
                CompletedGameRecord(
                    id: "public-v1-record",
                    puzzleID: "public-v1-record-puzzle",
                    skeletonID: "public-v1-record-skeleton",
                    difficulty: .hard,
                    elapsedSeconds: 615,
                    mistakeCount: 1,
                    hintsUsed: 2,
                    completedAt: Self.recordDate,
                    requiresGuessing: false,
                    score: 4321,
                    mistakeLimit: 3,
                    scoreFormulaVersion: .v3
                )
            ]
        )
    }

    // MARK: - Public v1 기대값 (출시 후 수정하지 않는다)

    private static let rowDate = Date(timeIntervalSinceReferenceDate: 812_000_000)
    private static let recordDate = Date(timeIntervalSinceReferenceDate: 812_345_000)

    /// App Store public v1이 실제 기기에 기록하는 SwiftData schema 계약이다. 출시 후 V1 모델을
    /// 직접 수정하지 않는다. 모델 변경은 새 VersionedSchema와 migration stage로 표현한다.
    private static let publicV1SchemaSignature = [
        EntitySignature(
            name: "GameRecord",
            properties: [
                PropertySignature("completedAt", Date.self),
                PropertySignature("difficultyRaw", Int.self),
                PropertySignature("elapsedSeconds", Int.self),
                PropertySignature("hintsUsed", Int.self),
                PropertySignature("id", String.self, isUnique: true),
                PropertySignature("mistakeCount", Int.self),
                PropertySignature("mistakeLimit", Int?.self, isOptional: true),
                PropertySignature("puzzleID", String.self),
                PropertySignature("requiresGuessing", Bool.self),
                PropertySignature("score", Int.self),
                PropertySignature("scoreFormulaVersionRaw", Int.self),
                PropertySignature("skeletonID", String?.self, isOptional: true),
            ],
            uniquenessConstraints: [["id"]]
        ),
        EntitySignature(
            name: "PuzzleProgress",
            properties: [
                PropertySignature("actualDifficultyRaw", Int.self),
                PropertySignature("createdAt", Date.self),
                PropertySignature("difficultyRaw", Int.self),
                PropertySignature("id", String.self, isUnique: true),
                PropertySignature("puzzleID", String.self),
                PropertySignature("requiresGuessing", Bool.self),
                PropertySignature("snapshotData", Data.self),
                PropertySignature("updatedAt", Date.self),
            ],
            uniquenessConstraints: [["id"]]
        ),
    ]

    private static func expectPublicV1Active(_ state: GameState) {
        #expect(state.attemptID == "public-v1-attempt")
        #expect(state.puzzleID == "public-v1-puzzle")
        #expect(state.skeletonID == "public-v1-skeleton")
        #expect(state.requestedDifficulty == .easy)
        #expect(state.difficulty == .easy)
        #expect(state.puzzleBoard[2] == nil && state.puzzleBoard[10] == nil && state.puzzleBoard[20] == nil)
        #expect(state.values[2] == nil)
        #expect(state.values[10] == 5)
        #expect(state.values[20] == 1)
        #expect(state.cellScores[10] == 120)
        #expect(state.cellScores.compactMap { $0 } == [120])
        #expect(state.pencilMarks[2] == [1, 2])
        #expect(state.appliedHintSteps.isEmpty)
        #expect(state.selectedIndices == [2])
        #expect(state.highlightedNumber == 3)
        #expect(state.fixedMode == .active(number: 3))
        #expect(state.inputMode == .pencil)
        #expect(state.errorIndices == [20])
        #expect(state.mistakeCount == 1)
        #expect(state.mistakeLimit == 3)
        #expect(state.elapsedSeconds == 42)
        #expect(state.hintsUsed == 1)
        #expect(!state.requiresGuessing)
        #expect(!state.isCompleted)
        #expect(!state.isFailed)
        #expect(state.completedAt == nil)
        #expect(!state.hasRecordedCompletion)
    }

    private static func expectPublicV1Completed(_ state: GameState) {
        #expect(state.attemptID == "public-v1-completed-attempt")
        #expect(state.puzzleID == "public-v1-completed-puzzle")
        #expect(state.skeletonID == nil)
        #expect(state.requestedDifficulty == .normal)
        #expect(state.difficulty == .normal)
        #expect(state.values == state.solutionBoard.map(Optional.some))
        #expect(state.cellScores[2] == 150)
        #expect(state.cellScores[10] == 120)
        #expect(state.cellScores.compactMap { $0 }.count == 2)
        #expect(state.selectedIndices.isEmpty)
        #expect(state.highlightedNumber == nil)
        #expect(state.fixedMode == .inactive)
        #expect(state.inputMode == .normal)
        #expect(state.errorIndices.isEmpty)
        #expect(state.appliedHintSteps.isEmpty)
        #expect(state.mistakeCount == 2)
        #expect(state.mistakeLimit == nil)
        #expect(state.elapsedSeconds == 305)
        #expect(state.hintsUsed == 2)
        #expect(state.isCompleted)
        #expect(!state.isFailed)
        #expect(state.completedAt == Date(timeIntervalSinceReferenceDate: 812_345_678.5))
        #expect(!state.hasRecordedCompletion)
    }
}

private struct EntitySignature: Equatable {
    let name: String
    let properties: [PropertySignature]
    let uniquenessConstraints: [[String]]

    init(name: String, properties: [PropertySignature], uniquenessConstraints: [[String]]) {
        self.name = name
        self.properties = properties.sorted { $0.name < $1.name }
        self.uniquenessConstraints =
            uniquenessConstraints
            .map { $0.sorted() }
            .sorted { $0.lexicographicallyPrecedes($1) }
    }

    init(entity: Schema.Entity) {
        self.init(
            name: entity.name,
            properties: entity.properties.map { PropertySignature(property: $0) },
            uniquenessConstraints: entity.uniquenessConstraints
        )
    }
}

private struct PropertySignature: Equatable {
    let name: String
    let valueType: String
    let isAttribute: Bool
    let isRelationship: Bool
    let isOptional: Bool
    let isUnique: Bool
    let isTransient: Bool

    init(
        _ name: String,
        _ valueType: Any.Type,
        isAttribute: Bool = true,
        isRelationship: Bool = false,
        isOptional: Bool = false,
        isUnique: Bool = false,
        isTransient: Bool = false
    ) {
        self.name = name
        self.valueType = String(reflecting: valueType)
        self.isAttribute = isAttribute
        self.isRelationship = isRelationship
        self.isOptional = isOptional
        self.isUnique = isUnique
        self.isTransient = isTransient
    }

    init(property: any SchemaProperty) {
        self.init(
            property.name,
            property.valueType,
            isAttribute: property.isAttribute,
            isRelationship: property.isRelationship,
            isOptional: property.isOptional,
            isUnique: property.isUnique,
            isTransient: property.isTransient
        )
    }
}

extension Array {
    fileprivate var only: Element? { count == 1 ? first : nil }
}
