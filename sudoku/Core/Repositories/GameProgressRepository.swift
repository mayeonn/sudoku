// GameProgressRepository.swift
// sudoku

import Foundation
import SwiftData

@MainActor
protocol GameProgressRepository {
    func loadProgresses(legacyErrorMode: GameErrorMode) throws -> RestoredGameProgresses
    func saveProgress(_ state: GameState) throws
    func deleteProgress(attemptID: String) throws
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

    /// 저장된 진행 행을 복원한다.
    ///
    /// 분류 → legacy v5 rewrite 인코딩 → 단일 저장 경계(6-3b)로 나눈다.
    /// decode/구조 검증 실패 행은 즉시 `context.delete` + 플래그로 처리한다(기존 관례 유지,
    /// throw하지 않고 계속). 정상 decode된 legacy(v1~v4) 행은 별도로 모아 v5 데이터로
    /// 인코딩까지 미리 끝내고, 오직 그 인코딩이 모두 끝난 뒤에 삭제·rewrite를 같은
    /// `context.save()` 경계에 적용한다. 이 save가 실패하면 catch에서 rollback한 뒤 던져
    /// legacy 원본 행(스냅샷 데이터·id)을 보존한다 — v5 재저장 실패는 원본을 지키고
    /// decode 실패만 삭제 대상이라는 브리프 요구를 반영한다.
    ///
    /// - Parameter legacyErrorMode: v4 이하 행에 1회 주입할 현재 오답 처리 정책(9-3절 합의).
    func loadProgresses(legacyErrorMode: GameErrorMode) throws -> RestoredGameProgresses {
        let descriptor = FetchDescriptor<PuzzleProgress>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        var active: GameState?
        var terminal: [GameState] = []
        var corrupted: [PuzzleProgress] = []
        // legacy(v1~v4) 행 중 정상 decode된 것들. rewrite에 필요한 최소 정보만 보관해
        // context.save() 경계 이전에 모델 mutation을 하지 않는다.
        var legacyRewrites: [(progress: PuzzleProgress, state: GameState)] = []

        for progress in try context.fetch(descriptor) {
            let originalVersion: Int
            let state: GameState?
            do {
                (originalVersion, state) = try GameStateSnapshot.decodeVersion(
                    from: progress.snapshotData,
                    legacyUpdatedAt: progress.updatedAt,
                    legacyErrorMode: legacyErrorMode
                )
            } catch {
                corrupted.append(progress)
                continue
            }
            guard let state else {
                corrupted.append(progress)
                continue
            }
            if originalVersion < GameStateSnapshot.currentVersion {
                legacyRewrites.append((progress, state))
            } else if state.isFailed || state.isCompleted {
                terminal.append(state)
            } else if active == nil {
                active = state
            }
        }

        // legacy 행의 v5 인코딩을 모델 mutation 전에 전부 완료한다. 인코딩 자체가 실패하면
        // (Codable 오류) 그 행은 손상으로 재분류해 삭제 대상에 옮긴다 — mutation을 아직
        // 하지 않았으므로 옮기는 것만으로 원복이 끝난다.
        var encodedRewrites: [(progress: PuzzleProgress, data: Data, state: GameState)] = []
        for (progress, state) in legacyRewrites {
            do {
                let data = try encoder.encode(GameStateSnapshot(state: state))
                encodedRewrites.append((progress, data, state))
            } catch {
                corrupted.append(progress)
            }
        }

        guard !corrupted.isEmpty || !encodedRewrites.isEmpty else {
            return RestoredGameProgresses(active: active, terminal: terminal)
        }

        for progress in corrupted {
            context.delete(progress)
        }
        for (progress, data, state) in encodedRewrites {
            progress.snapshotData = data
            progress.puzzleID = state.puzzleID
            progress.updatedAt = Date()
        }

        do {
            try context.save()
        } catch {
            // rollback: 이번 save 경계에서 만든 삭제·rewrite 변경을 모두 되돌린다.
            // legacy 원본 스냅샷·행 id를 보존한 채 throw한다(브리프 요구).
            context.rollback()
            throw error
        }

        for (_, _, state) in encodedRewrites {
            if state.isFailed || state.isCompleted {
                terminal.append(state)
            } else if active == nil {
                active = state
            }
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
