// PublicV1SnapshotFixtureTests.swift
// sudokuTests
//
// 현재 codec이 public v1 JSON을 의미 변화 없이 다시 쓰는지 고정한다. 현재 포맷이 public v1인
// 동안에만 성립하는 canonical JSON 구조 수준 검사다. 공백과 key 순서는 저장 계약이 아니다.
// 포맷 버전이 올라가면 이 파일에는 새 현재 버전 fixture의 왕복 검사를 추가하고, public v1
// fixture의 복원 보장은 `PublicV1MigrationRegressionTests`가 계속 소유한다.

import Foundation
import Testing

@testable import sudoku

@MainActor
struct PublicV1SnapshotFixtureTests {
    @Test func publicV1VersionsAreFrozen() {
        #expect(GameStateSnapshot.publicV1Version == 7)
        #expect(AppSettingsSnapshot.publicV1Version == 2)
    }

    @Test(arguments: [PublicV1Fixture.activeGameState, .completedGameState])
    func gameStateFixtureRoundTripsThroughCurrentCodec(_ fixture: PublicV1Fixture) throws {
        #expect(GameStateSnapshot.currentVersion == GameStateSnapshot.publicV1Version)
        let data = try fixture.data()
        let snapshot = try JSONDecoder().decode(GameStateSnapshot.self, from: data)
        #expect(snapshot.version == GameStateSnapshot.publicV1Version)

        let restored = try #require(snapshot.restoreState())
        let reencoded = try JSONEncoder().encode(GameStateSnapshot(state: restored))
        #expect(try canonicalJSON(reencoded) == canonicalJSON(data))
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
