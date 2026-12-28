// GameProgressRepository.swift
// sudoku

import Foundation
import SwiftData

@MainActor
protocol GameProgressRepository {
    func loadProgresses() throws -> RestoredGameProgresses
    func saveProgress(_ state: GameState) throws
    /// 새 진행의 최초 저장과 기존 비종료 진행 정리를 하나의 저장 경계에서 수행한다.
    /// 실패하면 기존 진행을 그대로 보존해야 한다.
    func replaceActiveProgress(with state: GameState) throws
    func deleteProgress(attemptID: String) throws
}

extension GameProgressRepository {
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
final class SwiftDataGameProgressRepository: GameProgressRepository {
    private let context: ModelContext
    private let encoder = JSONEncoder()

    init(context: ModelContext) {
        self.context = context
    }

    /// 현재 포맷의 진행 행만 복원한다. decode 또는 구조 검증에 실패한 개발 데이터는 삭제한다.
    func loadProgresses() throws -> RestoredGameProgresses {
        let descriptor = FetchDescriptor<PuzzleProgress>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        var active: GameState?
        var terminal: [GameState] = []
        var corrupted: [PuzzleProgress] = []

        for progress in try context.fetch(descriptor) {
            let state: GameState?
            do {
                state = try GameStateSnapshot.restoreState(from: progress.snapshotData)
            } catch {
                corrupted.append(progress)
                continue
            }
            guard let state else {
                corrupted.append(progress)
                continue
            }
            if state.isFailed || state.isCompleted {
                terminal.append(state)
            } else if active == nil {
                active = state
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
        } catch {
            context.rollback()
            throw error
        }

        return RestoredGameProgresses(active: active, terminal: terminal)
    }

    func saveProgress(_ state: GameState) throws {
        let data = try encoder.encode(GameStateSnapshot(state: state))
        let attemptID = state.attemptID
        let descriptor = FetchDescriptor<PuzzleProgress>(
            predicate: #Predicate { $0.id == attemptID }
        )
        if let progress = try context.fetch(descriptor).first {
            progress.update(from: state, snapshotData: data)
        } else {
            context.insert(PuzzleProgress(state: state, snapshotData: data))
        }
        try context.save()
    }

    func replaceActiveProgress(with state: GameState) throws {
        let data = try encoder.encode(GameStateSnapshot(state: state))
        let descriptor = FetchDescriptor<PuzzleProgress>()
        let progresses = try context.fetch(descriptor)

        if let current = progresses.first(where: { $0.id == state.attemptID }) {
            current.update(from: state, snapshotData: data)
        } else {
            context.insert(PuzzleProgress(state: state, snapshotData: data))
        }

        for progress in progresses where progress.id != state.attemptID {
            let restored = try? GameStateSnapshot.restoreState(from: progress.snapshotData)
            // 종료 진행은 FinalizeTerminalGameUseCase가 기록 확정과 함께 정리한다. 복원할 수
            // 없는 행은 활성 진행일 수 없으므로 새 진행으로 교체하는 시점에 함께 정리한다.
            if restored == nil || !(restored?.isCompleted == true || restored?.isFailed == true) {
                context.delete(progress)
            }
        }

        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    func deleteProgress(attemptID: String) throws {
        let descriptor = FetchDescriptor<PuzzleProgress>(
            predicate: #Predicate { $0.id == attemptID }
        )
        for progress in try context.fetch(descriptor) {
            context.delete(progress)
        }
        try context.save()
    }
}
