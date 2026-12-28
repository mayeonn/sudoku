// PublicV1Fixtures.swift
// sudokuTests
//
// App Store public v1이 기기에 남기는 저장 payload 샘플. `sudokuTests/Fixtures/PublicV1/`의 파일은
// 출시 후 수정·재생성하지 않는다. 포맷이 바뀌면 새 버전 fixture를 별도 파일로 추가한다.

import Foundation
import Testing

enum PublicV1Fixture: String, CaseIterable {
    /// 진행 중인 판: 연필·고정 숫자·선택, 정답 칸 점수, 오답 1개, 힌트 1개.
    case activeGameState = "GameStateSnapshot-v7"
    /// 완료됐지만 기록 확정 재시도를 기다리는 판: completedAt, 오답 제한 OFF, skeletonID 없음.
    case completedGameState = "GameStateSnapshot-v7-completed"
    case appSettings = "AppSettingsSnapshot-v2"

    func data() throws -> Data {
        let bundle = Bundle(for: PublicV1FixtureBundleToken.self)
        let url = try #require(bundle.url(forResource: rawValue, withExtension: "json"))
        return try Data(contentsOf: url)
    }
}

private final class PublicV1FixtureBundleToken {}
