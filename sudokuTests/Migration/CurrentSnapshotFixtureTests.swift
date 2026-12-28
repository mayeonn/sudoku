// CurrentSnapshotFixtureTests.swift
// sudokuTests
//
// 현재 공개 후보 포맷의 canonical JSON 구조를 고정한다. v8 이후 포맷이 바뀌면 새 fixture를
// 추가하고, 이전 버전 복원은 버전별 migration 회귀 테스트로 계속 보장한다.

import Foundation
import Testing

@testable import sudoku

@MainActor
struct CurrentSnapshotFixtureTests {
    @Test func currentV8FixtureRoundTripsThroughCurrentCodec() throws {
        let bundle = Bundle(for: CurrentSnapshotFixtureBundleToken.self)
        let url = try #require(bundle.url(forResource: "GameStateSnapshot-v8", withExtension: "json"))
        let data = try Data(contentsOf: url)
        let snapshot = try JSONDecoder().decode(GameStateSnapshot.self, from: data)

        #expect(snapshot.version == GameStateSnapshot.currentVersion)
        let restored = try #require(snapshot.restoreState())
        let reencoded = try JSONEncoder().encode(GameStateSnapshot(state: restored))
        #expect(try canonicalJSON(reencoded) == canonicalJSON(data))
    }

    private func canonicalJSON(_ data: Data) throws -> Data {
        let object = try JSONSerialization.jsonObject(with: data)
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }
}

private final class CurrentSnapshotFixtureBundleToken {}
