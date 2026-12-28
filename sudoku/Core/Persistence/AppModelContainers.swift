// AppModelContainers.swift
// sudoku
//
// 사용자 데이터와 재생성 가능한 퍼즐 뱅크를 서로 다른 ModelContainer·schema·물리 store로
// 연다(v1 launch scope 6.1). 별도 ModelContext만으로는 store open·schema·migration 실패 경계가
// 분리되지 않으므로 container 자체를 나눈다. 두 그룹 사이에는 relation을 두지 않는다.

import Foundation
import SwiftData
import os

/// 진행·완료 기록 store. 사용자 데이터이므로 open 실패를 폐기로 회복하지 않고 호출자에게 전달한다.
/// 공개 v1 schema와 migration plan은 첫 출시부터 명시적으로 연결한다.
enum UserDataContainer {
    static let schema = Schema(versionedSchema: UserDataSchemaV1.self)
    static let configurationName = "UserData"

    static func open(layout: PersistentStoreLayout, fileManager: FileManager = .default) throws -> ModelContainer {
        // backup 대상 유지가 기본값이므로 제외 속성을 설정하지 않는다.
        try fileManager.createDirectory(at: layout.userDataDirectory, withIntermediateDirectories: true)
        let configuration = ModelConfiguration(
            configurationName,
            schema: schema,
            url: layout.userDataStoreURL,
            cloudKitDatabase: .none
        )
        return try ModelContainer(
            for: schema,
            migrationPlan: UserDataMigrationPlan.self,
            configurations: configuration
        )
    }

    static func inMemory() throws -> ModelContainer {
        let configuration = ModelConfiguration(
            configurationName,
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        return try ModelContainer(
            for: schema,
            migrationPlan: UserDataMigrationPlan.self,
            configurations: configuration
        )
    }
}

/// 번들 import와 refill로 재구성할 수 있는 퍼즐 뱅크 cache store.
/// 전용 디렉터리 전체(store와 sidecar)를 backup에서 제외하고, 열 수 없으면 디렉터리를 폐기한 뒤
/// 빈 store로 다시 연다. 폐기로 잃는 것은 골격 사용 횟수·최근 이력뿐이며 사용자 진행·기록은
/// 다른 store에 있으므로 영향받지 않는다.
enum PuzzleBankContainer {
    static let models: [any PersistentModel.Type] = [PuzzleBankEntry.self, PuzzleBankState.self]
    static let schema = Schema(models)
    static let configurationName = "PuzzleBank"

    private static let logger = Logger(subsystem: "com.mayeonn.sudoku", category: "Persistence")

    static func open(layout: PersistentStoreLayout, fileManager: FileManager = .default) throws -> ModelContainer {
        // 디렉터리 준비·backup 제외 실패는 store 내용과 무관한 파일 시스템 오류다. cache를
        // 폐기하지 않고 그대로 전달해 뱅크 오류·재시도 경로로 드러낸다.
        try prepareExcludedDirectory(layout.puzzleBankDirectory, fileManager: fileManager)
        do {
            return try makeContainer(layout: layout)
        } catch {
            // store를 열 수 없을 때(손상·호환 불가 schema·이전 개발 포맷)만 cache를 재구성한다.
            logger.error("PuzzleBank store open failed; rebuilding cache: \(String(describing: error))")
            try destroy(layout: layout, fileManager: fileManager)
            try prepareExcludedDirectory(layout.puzzleBankDirectory, fileManager: fileManager)
            return try makeContainer(layout: layout)
        }
    }

    /// PuzzleBank 전용 디렉터리만 삭제한다. 열린 container가 없는 시점에만 호출한다.
    static func destroy(layout: PersistentStoreLayout, fileManager: FileManager = .default) throws {
        guard fileManager.fileExists(atPath: layout.puzzleBankDirectory.path(percentEncoded: false)) else {
            return
        }
        try fileManager.removeItem(at: layout.puzzleBankDirectory)
    }

    static func inMemory() throws -> ModelContainer {
        let configuration = ModelConfiguration(
            configurationName,
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: configuration)
    }

    /// ModelContainer open만 수행한다. 이 호출의 실패만 cache 재구성 대상이다.
    private static func makeContainer(layout: PersistentStoreLayout) throws -> ModelContainer {
        let configuration = ModelConfiguration(
            configurationName,
            schema: schema,
            url: layout.puzzleBankStoreURL,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: configuration)
    }

    /// 제외 속성은 디렉터리를 새로 만들거나 복원한 경우에도 유지되도록 open마다 다시 적용한다.
    private static func prepareExcludedDirectory(_ directory: URL, fileManager: FileManager) throws {
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = directory
        try url.setResourceValues(values)
    }
}
