// LocalGameProgressStore.swift
// sudoku
//
// 기기 안의 진행 snapshot port(v1 launch scope 6.3). 동기·`@MainActor`이며 로컬 저장만 소유한다.
// 서버 attempt·대전 상태 같은 원격 상태를 이 protocol 뒤에 두지 않는다.

import Foundation
import SwiftData
import os

@MainActor
protocol LocalGameProgressStore {
    func loadProgresses() throws -> RestoredGameProgresses
    /// 빠른 연속 변경을 최신 상태 하나로 합쳐 stage한다. 실제 구현은 입력 callback에서
    /// snapshot 인코딩이나 동기 디스크 저장을 수행하지 않는다.
    /// lifecycle 경계에서는 `saveProgress`가 pending stage를 대체하고 즉시 flush한다.
    func stageProgress(_ state: GameState) throws
    func saveProgress(_ state: GameState) throws
    /// 새 진행의 최초 저장과 기존 비종료 진행 정리를 하나의 저장 경계에서 수행한다.
    /// 실패하면 기존 진행을 그대로 보존해야 한다. 지원하지 않는 snapshot 버전의 행은 정리하지 않는다.
    func replaceActiveProgress(with state: GameState) throws
    /// 판 규칙 변경 전에 복원 가능한 모든 비종료 진행을 하나의 저장 경계에서 폐기한다.
    /// 종료 진행은 완료 기록 확정 재시도에 필요하므로 보존한다. 지원하지 않는 snapshot 버전의
    /// 행은 종료 여부를 알 수 없으므로 보존한다.
    func discardActiveProgresses() throws
    func deleteProgress(attemptID: String) throws
}

extension LocalGameProgressStore {
    /// 테스트 저장소와 단순 구현은 기존 즉시 저장 의미를 유지한다. 실제 SwiftData 저장소만
    /// stage와 flush를 분리해 메인 스레드 입력 경로에서 context.save()를 제거한다.
    func stageProgress(_ state: GameState) throws {
        try saveProgress(state)
    }

    /// 게임 화면 단위 테스트의 경량 저장소가 새 홈 진입 API 때문에 불필요한 구현을 갖지 않도록
    /// 기본 동작을 제공한다. 실제 앱 저장소는 아래에서 원자적 교체로 재정의한다.
    func replaceActiveProgress(with state: GameState) throws {
        try saveProgress(state)
    }
}

struct RestoredGameProgresses: Equatable {
    let active: GameState?
    let terminal: [GameState]
}

@MainActor
final class SwiftDataGameProgressStore: LocalGameProgressStore {
    private let context: ModelContext
    private let encoder = JSONEncoder()
    private let onMembershipChange: @MainActor () -> Void
    /// 빠른 연속 입력을 하나의 최신 snapshot으로 합치는 지연. lifecycle flush는 이 지연을
    /// 기다리지 않고 `saveProgress`에서 즉시 최신 상태를 저장한다.
    private let stagingDelayNanoseconds: UInt64
    private var stagingRevision = 0
    private var pendingStageTask: Task<Void, Never>?
    /// GameView 수명 동안 같은 attempt를 반복 fetch하지 않기 위한 identity cache.
    /// rollback 뒤에는 ModelContext 객체 상태를 신뢰할 수 없으므로 반드시 비운다.
    private var progressCache: [String: PuzzleProgress] = [:]
    private static let logger = Logger(subsystem: "com.mayeonn.sudoku", category: "Persistence")

    init(
        context: ModelContext,
        stagingDelayNanoseconds: UInt64 = 250_000_000,
        onMembershipChange: @escaping @MainActor () -> Void = {}
    ) {
        self.context = context
        self.stagingDelayNanoseconds = stagingDelayNanoseconds
        self.onMembershipChange = onMembershipChange
    }

    /// 현재 포맷의 진행 행만 복원한다. 손상된 행은 삭제하고, 지원하지 않는 버전의 행은
    /// 보존한 채 건너뛴다(비파괴 복원 정책). 보존 행은 active·terminal 어디에도 포함되지 않는다.
    func loadProgresses() throws -> RestoredGameProgresses {
        let descriptor = FetchDescriptor<PuzzleProgress>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        var active: GameState?
        var terminal: [GameState] = []
        var corrupted: [PuzzleProgress] = []

        for progress in try context.fetch(descriptor) {
            switch classify(progress) {
            case .restored(let state):
                progressCache[progress.id] = progress
                if state.isFailed || state.isCompleted {
                    terminal.append(state)
                } else if active == nil {
                    active = state
                }
            case .unsupportedVersion:
                continue
            case .corrupted:
                corrupted.append(progress)
            }
        }

        guard !corrupted.isEmpty else {
            return RestoredGameProgresses(active: active, terminal: terminal)
        }

        for progress in corrupted {
            context.delete(progress)
        }
        do {
            try context.save()
            onMembershipChange()
        } catch {
            context.rollback()
            progressCache.removeAll()
            throw error
        }

        return RestoredGameProgresses(active: active, terminal: terminal)
    }

    func stageProgress(_ state: GameState) throws {
        stagingRevision &+= 1
        let revision = stagingRevision
        pendingStageTask?.cancel()
        let delay = stagingDelayNanoseconds

        pendingStageTask = Task { [weak self] in
            guard let self else { return }
            do {
                if delay > 0 {
                    try await Task.sleep(nanoseconds: delay)
                }
                try Task.checkCancellation()

                // 정렬과 snapshot 조립도 burst마다 한 번만 수행한다. JSON 인코딩은
                // MainActor 밖에서 실행해 입력·Long Press 인식과 경쟁하지 않게 한다.
                let snapshot = GameStateSnapshot(state: state)
                let data = try await Task.detached(priority: .utility) {
                    try JSONEncoder().encode(snapshot)
                }.value

                try Task.checkCancellation()
                guard revision == self.stagingRevision else { return }
                let inserted = try self.applyStagedProgress(state, snapshotData: data)
                if inserted { self.onMembershipChange() }
            } catch is CancellationError {
                // 새 입력 또는 명시적 flush가 이 snapshot을 대체했다.
            } catch {
                // stage는 autosave 보조 경로다. lifecycle의 saveProgress가 최신 상태를 다시
                // 저장한다. 실패한 ModelContext 변경은 다음 쓰기를 오염시키지 않게 되돌린다.
                self.context.rollback()
                self.progressCache.removeAll()
            }
        }
    }

    func saveProgress(_ state: GameState) throws {
        cancelPendingStage()
        do {
            let data = try encoder.encode(GameStateSnapshot(state: state))
            let inserted = try applyStagedProgress(state, snapshotData: data)
            try context.save()
            if inserted { onMembershipChange() }
        } catch {
            context.rollback()
            progressCache.removeAll()
            throw error
        }
    }

    func replaceActiveProgress(with state: GameState) throws {
        cancelPendingStage()
        let data = try encoder.encode(GameStateSnapshot(state: state))
        let descriptor = FetchDescriptor<PuzzleProgress>()
        let progresses = try context.fetch(descriptor)
        var membershipChanged = false

        let replacement: PuzzleProgress
        if let current = progresses.first(where: { $0.id == state.attemptID }) {
            current.update(from: state, snapshotData: data)
            replacement = current
        } else {
            let inserted = PuzzleProgress(state: state, snapshotData: data)
            context.insert(inserted)
            replacement = inserted
            membershipChanged = true
        }

        for progress in progresses where progress.id != state.attemptID {
            // 종료 진행은 FinalizeTerminalGameUseCase가 기록 확정과 함께 정리하고, 지원하지 않는
            // 버전은 종료 여부를 알 수 없으므로 보존한다.
            if isDiscardableWhenClearingActive(progress) {
                context.delete(progress)
                membershipChanged = true
            }
        }

        do {
            try context.save()
            progressCache.removeAll(keepingCapacity: true)
            progressCache[state.attemptID] = replacement
            if membershipChanged { onMembershipChange() }
        } catch {
            context.rollback()
            progressCache.removeAll()
            throw error
        }
    }

    func discardActiveProgresses() throws {
        cancelPendingStage()
        let progresses = try context.fetch(FetchDescriptor<PuzzleProgress>())
        var membershipChanged = false

        for progress in progresses {
            // 비종료 행은 새 판 규칙과 양립하지 않는다. terminal 행은 기록 확정 재시도를 위해,
            // 지원하지 않는 버전은 이후 빌드의 복원을 위해 보존한다.
            if isDiscardableWhenClearingActive(progress) {
                context.delete(progress)
                membershipChanged = true
            }
        }

        do {
            try context.save()
            progressCache.removeAll()
            if membershipChanged { onMembershipChange() }
        } catch {
            context.rollback()
            progressCache.removeAll()
            throw error
        }
    }

    func deleteProgress(attemptID: String) throws {
        cancelPendingStage()
        let descriptor = FetchDescriptor<PuzzleProgress>(
            predicate: #Predicate { $0.id == attemptID }
        )
        let progresses = try context.fetch(descriptor)
        for progress in progresses {
            context.delete(progress)
        }
        do {
            try context.save()
            progressCache.removeValue(forKey: attemptID)
            if !progresses.isEmpty { onMembershipChange() }
        } catch {
            context.rollback()
            progressCache.removeAll()
            throw error
        }
    }

    /// 테스트가 임의 sleep 없이 debounce worker의 완료를 기다릴 수 있는 관측 지점.
    func waitForPendingStage() async {
        let task = pendingStageTask
        await task?.value
    }

    private func cancelPendingStage() {
        stagingRevision &+= 1
        pendingStageTask?.cancel()
        pendingStageTask = nil
    }

    /// 저장 행의 snapshot을 분류한다. 지원하지 않는 버전은 payload 없이 버전 번호만 기록한다.
    private func classify(_ progress: PuzzleProgress) -> GameStateSnapshot.RestoreResult {
        let result = GameStateSnapshot.restore(from: progress.snapshotData)
        if case .unsupportedVersion(let version) = result {
            Self.logger.notice("Preserving progress snapshot with unsupported version \(version, privacy: .public)")
        }
        return result
    }

    /// 활성 진행 정리(새 게임 교체·판 규칙 변경)에서 지워도 되는 행: 손상 행과 복원된 비종료 행.
    /// 복원된 terminal 행과 지원하지 않는 버전의 행은 보존한다.
    private func isDiscardableWhenClearingActive(_ progress: PuzzleProgress) -> Bool {
        switch classify(progress) {
        case .corrupted:
            return true
        case .restored(let state):
            return !(state.isCompleted || state.isFailed)
        case .unsupportedVersion:
            return false
        }
    }

    /// 기존 행 갱신이면 false, 새 행을 삽입하면 true를 반환한다.
    private func applyStagedProgress(_ state: GameState, snapshotData data: Data) throws -> Bool {
        let attemptID = state.attemptID

        if let progress = progressCache[attemptID] {
            progress.update(from: state, snapshotData: data)
            return false
        }

        let descriptor = FetchDescriptor<PuzzleProgress>(
            predicate: #Predicate { $0.id == attemptID }
        )
        if let progress = try context.fetch(descriptor).first {
            progress.update(from: state, snapshotData: data)
            progressCache[attemptID] = progress
            return false
        }

        let progress = PuzzleProgress(state: state, snapshotData: data)
        context.insert(progress)
        progressCache[attemptID] = progress
        return true
    }
}
