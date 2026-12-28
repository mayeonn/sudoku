// UserDataSchema.swift
// sudoku
//
// App Store에 공개되는 UserData의 최초 schema 기준선. 공개된 schema 타입은 이후 수정하지 않고,
// 변경이 필요하면 UserDataSchemaV2처럼 새 VersionedSchema와 migration stage를 추가한다.

import SwiftData

enum UserDataSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    /// 현재 모델 alias(`PuzzleProgress`, `GameRecord`)가 아니라 v1 중첩 타입을 명시한다. alias가
    /// 다음 공개 schema로 옮겨가도 v1 schema는 v1 저장 형태를 계속 가리켜야 한다.
    static var models: [any PersistentModel.Type] {
        [UserDataSchemaV1.PuzzleProgress.self, UserDataSchemaV1.GameRecord.self]
    }
}

/// v1에는 이전 공개 schema가 없으므로 migration stage가 없다. 이 plan을 첫 출시부터 container에
/// 연결해 두면 다음 공개 schema가 생길 때 v1을 출발점으로 명시적인 stage를 추가할 수 있다.
enum UserDataMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [UserDataSchemaV1.self]
    }

    static var stages: [MigrationStage] {
        []
    }
}
