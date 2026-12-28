// PersistentStoreLayout.swift
// sudoku
//
// 수명이 다른 두 SwiftData store의 물리 위치(v1 launch scope 6.1).
//
// - UserData: 진행·완료 기록. 보존·migration 대상이며 기기 backup·restore에 포함한다.
// - PuzzleBank: 번들·생성기로 재구성 가능한 cache. 폐기·재import할 수 있고 backup에서 제외한다.
//
// 각 store는 전용 디렉터리를 가진다. SQLite sidecar(-wal, -shm)는 SQLite가 수시로 만들고 지우므로
// 파일 단위가 아니라 디렉터리 단위로 backup 정책과 폐기를 적용해야 sidecar까지 빠짐없이 포함된다.

import Foundation

nonisolated struct PersistentStoreLayout: Sendable, Equatable {
    let rootDirectory: URL

    var userDataDirectory: URL {
        rootDirectory.appending(path: "UserData", directoryHint: .isDirectory)
    }

    var userDataStoreURL: URL {
        userDataDirectory.appending(path: "UserData.store", directoryHint: .notDirectory)
    }

    var puzzleBankDirectory: URL {
        rootDirectory.appending(path: "PuzzleBank", directoryHint: .isDirectory)
    }

    var puzzleBankStoreURL: URL {
        puzzleBankDirectory.appending(path: "PuzzleBank.store", directoryHint: .notDirectory)
    }

    /// 앱 기본 위치. `Application Support` 자체는 backup 대상이므로 PuzzleBank 제외는
    /// `PuzzleBankContainer`가 전용 디렉터리에 명시적으로 적용한다.
    static func applicationSupport(fileManager: FileManager = .default) throws -> PersistentStoreLayout {
        let root = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return PersistentStoreLayout(rootDirectory: root)
    }
}
