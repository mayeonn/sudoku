// LocalGameStores.swift
// sudoku
//
// 앱 루트가 UserData container에서 조립해 environment로 내려주는 로컬 저장 port factory
// (v1 launch scope 6.3). View는 SwiftData 구현 타입이나 ModelContext를 직접 만들지 않는다.
//
// 이 타입은 로컬 store만 소유한다. 서버 기능이 생기면 `RecordSyncService`·`RankingClient`처럼
// 기능별 async client를 같은 앱 루트에서 별도로 조립하고, 이 factory에 넣지 않는다.

import Foundation
import Observation
import SwiftData
import SwiftUI

@MainActor
@Observable
final class LocalGameStores {
    /// View가 ModelContext를 꺼내 port를 우회할 수 없도록 factory 밖에는 노출하지 않는다.
    @ObservationIgnored private let container: ModelContainer

    /// 진행·기록 행의 추가·삭제만 알린다. snapshot 내용 갱신에는 증가하지 않으므로 게임 입력 중
    /// Home이 매번 다시 조회되지 않는다.
    private(set) var membershipRevision: UInt64 = 0

    init(container: ModelContainer) {
        self.container = container
    }

    /// 진행 store는 debounce worker와 행 cache를 가지므로 화면 수명마다 새로 만든다.
    func makeProgressStore() -> any LocalGameProgressStore {
        SwiftDataGameProgressStore(
            context: container.mainContext,
            onMembershipChange: { [weak self] in self?.membershipRevision &+= 1 }
        )
    }

    func makeRecordStore() -> any LocalGameRecordStore {
        SwiftDataGameRecordStore(
            context: container.mainContext,
            onMembershipChange: { [weak self] in self?.membershipRevision &+= 1 }
        )
    }

    /// Preview 전용 in-memory 구성.
    static func preview() -> LocalGameStores {
        do {
            return LocalGameStores(container: try UserDataContainer.inMemory())
        } catch {
            fatalError("Preview UserData container를 만들 수 없습니다: \(error)")
        }
    }
}

extension View {
    /// Feature에는 로컬 port factory만 주입하고 SwiftData container는 노출하지 않는다.
    func localGameStores(_ stores: LocalGameStores) -> some View {
        environment(stores)
    }
}
