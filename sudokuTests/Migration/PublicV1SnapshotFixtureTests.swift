// PublicV1SnapshotFixtureTests.swift
// sudokuTests
//
// 공개 v1 fixture 자체를 동결한다. 복원 보장은 `PublicV1MigrationRegressionTests`가 소유하고,
// 현재 v8 codec의 왕복은 `CurrentSnapshotFixtureTests`가 소유한다.

import Foundation
import Testing

@testable import sudoku

@MainActor
struct PublicV1SnapshotFixtureTests {
    @Test func publicV1VersionsAreFrozen() {
        #expect(GameStateSnapshot.publicV1Version == 7)
        #expect(GameStateSnapshot.currentVersion == 8)
        #expect(AppSettingsSnapshot.publicV1Version == 2)
    }

    @Test(arguments: [PublicV1Fixture.activeGameState, .completedGameState])
    func publicV1GameFixturesRemainTheReleasedV7Shape(_ fixture: PublicV1Fixture) throws {
        let object = try #require(
            JSONSerialization.jsonObject(with: try fixture.data()) as? [String: Any]
        )
        #expect(object["version"] as? Int == GameStateSnapshot.publicV1Version)
        #expect(object["appliedHintSteps"] == nil)
        #expect(object["appliedHintEliminations"] == nil)
    }

    @Test func appSettingsFixtureRoundTripsThroughCurrentCodec() throws {
        #expect(AppSettingsSnapshot.currentVersion == AppSettingsSnapshot.publicV1Version)
        let data = try PublicV1Fixture.appSettings.data()
        let snapshot = try JSONDecoder().decode(AppSettingsSnapshot.self, from: data)
        #expect(snapshot.version == AppSettingsSnapshot.publicV1Version)

        let reencoded = try JSONEncoder().encode(snapshot)
        #expect(try canonicalJSON(reencoded) == canonicalJSON(data))
    }

    private func canonicalJSON(_ data: Data) throws -> Data {
        let object = try JSONSerialization.jsonObject(with: data)
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }
}
