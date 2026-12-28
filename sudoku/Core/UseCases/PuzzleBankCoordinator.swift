// PuzzleBankCoordinator.swift
// sudoku
//
// 앱 수준 퍼즐 뱅크 coordinator. import와 refill worker lifecycle만 소유하고,
// 공급·보충 정책은 각 UseCase, 영속 조회·갱신은 Repository에 둔다.

import Foundation
import SwiftData

@MainActor
final class PuzzleBankCoordinator {
    private struct RefillWorker {
        let id: UUID
        let task: Task<Void, Never>
    }

    private let context: ModelContext
    private let repository: any PuzzleBankRepository
    private let refillOperation: @Sendable () async -> Void
    private var refillWorker: RefillWorker?
    private var isRefillEnabled = false
    private var activeServeCount = 0

    var refillTask: Task<Void, Never>? { refillWorker?.task }

    init(
        container: ModelContainer,
        refillOperation: (@Sendable () async -> Void)? = nil
    ) {
        // `container`는 PuzzleBank 전용 store다. coordinator가 소유한 context 하나로 import·serve·
        // refill의 저장과 rollback 경계를 직렬화한다.
        let context = ModelContext(container)
        let repository = SwiftDataPuzzleBankRepository(context: context)
        self.context = context
        self.repository = repository
        self.refillOperation =
            refillOperation ?? {
                let useCase = RefillPuzzleBankUseCase(repository: repository)
                _ = try? await useCase.execute()
            }
    }

    func importBundleIfNeeded(bundle: PuzzleBankBundle) throws {
        try PuzzleBankImporter.importIfNeeded(bundle: bundle, context: context)
    }

    /// scene의 최신 활성 의도를 기록한다. 취소 중 다시 active가 되면 기존 worker가 완전히
    /// 끝난 뒤 하나만 재시작한다.
    func setRefillEnabled(_ isEnabled: Bool) {
        isRefillEnabled = isEnabled
        reconcileRefill()
    }

    /// 테스트와 명시적 종료 경계에서 refill을 중지하고 실제 worker 종료까지 기다린다.
    func cancelRefillAndWait() async {
        isRefillEnabled = false
        await stopCurrentRefillAndWait()
    }

    /// 실행 중인 refill이 끝난 뒤 같은 전용 context에서 한 판을 claim한다. serve가 끝난 시점의
    /// scene 의도가 active일 때만 refill을 다시 시작한다.
    func serve(difficulty: Difficulty) async throws -> PlayablePuzzle {
        activeServeCount += 1
        defer {
            activeServeCount -= 1
            reconcileRefill()
        }

        await stopCurrentRefillAndWait()
        switch try ServePuzzleUseCase(repository: repository).execute(difficulty: difficulty) {
        case .served(let puzzle):
            return puzzle
        case .temporarilyUnavailable:
            throw PuzzleBankUnavailableError.temporarilyUnavailable
        }
    }

    private func reconcileRefill() {
        guard isRefillEnabled, activeServeCount == 0 else {
            refillWorker?.task.cancel()
            return
        }
        guard refillWorker == nil else { return }
        startRefill()
    }

    private func startRefill() {
        let id = UUID()
        let operation = refillOperation
        let task = Task.detached(priority: .utility) {
            await operation()
        }
        refillWorker = RefillWorker(id: id, task: task)

        Task { @MainActor [weak self] in
            await task.value
            guard self?.refillWorker?.id == id else { return }
            self?.refillWorker = nil
            // 자연 완료는 한 활성화의 종료다. 취소 중 active로 바뀐 경우에만 새 worker를 잇는다.
            if task.isCancelled {
                self?.reconcileRefill()
            }
        }
    }

    private func stopCurrentRefillAndWait() async {
        guard let worker = refillWorker else { return }
        worker.task.cancel()
        await worker.task.value
        guard refillWorker?.id == worker.id else { return }
        refillWorker = nil
    }
}
