// UserDataStoreLoader.swift
// sudoku
//
// 앱 루트가 사용자 데이터 store의 open 결과를 상태로 소유한다(v1 launch scope 6.1·4.6).
// 진행·기록은 재생성할 수 없으므로 open 실패를 폐기로 회복하지 않는다. 실패 상태를 화면에
// 드러내고, 저장 공간 확보 등 원인이 해소된 뒤 같은 store를 다시 열 수 있게 한다.

import Foundation
import Observation
import SwiftData
import os

@MainActor
@Observable
final class UserDataStoreLoader {
    enum State {
        case ready(LocalGameStores)
        case failed
    }

    private(set) var state: State

    @ObservationIgnored private let open: () throws -> ModelContainer
    private static let logger = Logger(subsystem: "com.mayeonn.sudoku", category: "Persistence")

    init(open: @escaping () throws -> ModelContainer) {
        self.open = open
        state = Self.attempt(open)
    }

    /// 실패 상태에서만 다시 연다. 이미 열린 store는 교체하지 않는다.
    func retry() {
        guard case .failed = state else { return }
        state = Self.attempt(open)
    }

    private static func attempt(_ open: () throws -> ModelContainer) -> State {
        do {
            return .ready(LocalGameStores(container: try open()))
        } catch {
            logger.error("UserData store open failed: \(String(describing: error))")
            return .failed
        }
    }
}
