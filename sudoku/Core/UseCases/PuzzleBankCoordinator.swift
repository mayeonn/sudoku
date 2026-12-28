// PuzzleBankCoordinator.swift
// sudoku
//
// 앱 수준 coordinator(6-3b, 9-2절 합의). import와 worker lifecycle만 소유한다.
// 공급·보충 정책은 UseCase(`ServePuzzleUseCase`·`RefillPuzzleBankUseCase`)에,
// 영속 조회·갱신은 Repository에 둔다.
//
// activation token과 실제 generator worker handle로 오래된 완료 콜백과 취소되지 않는
// wrapper 문제를 막는다(6-3a `wrapper Task 금지` 패턴 재사용) — `refillTask`는 항상
// `RefillPuzzleBankUseCase.execute()`를 직접 실행하는 Task 자체이며, 바깥에서 cancel()하면
// 실행 중인 refill 루프가 다음 `Task.checkCancellation()` 경계에서 그대로 취소된다.
// 게임 claim 전에는 이 worker의 취소와 **종료 확인**(`await refillTask?.value`)까지 마친 뒤
// 진행한다 — 취소 신호만 보내고 완료를 기다리지 않으면 저장이 아직 끝나지 않은 refill과
// claim이 같은 ModelContext를 동시에 건드릴 수 있다.

import Foundation
import SwiftData

@MainActor
final class PuzzleBankCoordinator {
    private let context: ModelContext
    private let repository: any PuzzleBankRepository
    /// 가장 최근에 시작된 보충 worker. `RefillPuzzleBankUseCase.execute()`를 직접 실행하는
    /// Task 자체다. 취소된 뒤에는 nil이다.
    @ObservationIgnored private(set) var refillTask: Task<Void, Never>?
    @ObservationIgnored private var refillToken: UUID?

    init(container: ModelContainer) {
        // 진행·기록이 쓰는 환경 ModelContext와 분리한다. claim rollback이 같은 컨테이너의
        // 다른 미저장 변경까지 되돌리지 않게 하는 9-2절의 전용 context 계약이다.
        let context = ModelContext(container)
        self.context = context
        self.repository = SwiftDataPuzzleBankRepository(context: context)
    }

    /// 번들 JSON을 최초 실행 시 멱등 import한다. 이미 존재하는 skeletonID는 건너뛴다.
    /// 문서 전체(`schemaVersion` · 난이도별 25개 · ID 유일성 · 81칸 길이·값 범위 ·
    /// given-solution 대응)를 insert 전에 검증하고 단일 save·rollback으로 멱등성을 보장한다.
    /// 런타임에서는 canonical ID 재계산, solver, 유일해 검사를 하지 않는다(9-4절 합의).
    func importBundleIfNeeded(bundle: PuzzleBankBundle) throws {
        try PuzzleBankImporter.importIfNeeded(bundle: bundle, context: context)
    }

    /// 부족한 난이도의 보충을 시작한다. 이미 실행 중이면 아무것도 하지 않는다(중복 시작 방지).
    ///
    /// `.utility` 우선순위의 off-main worker다(9-2절: "게임 중 `.userInitiated`로 돌리면
    /// 타이머·힌트 해석과 코어를 다투고 발열이 붙는다"). `RefillPuzzleBankUseCase`는 자체가
    /// nonisolated이고 repository 호출마다 짧게 MainActor로 hop하므로, `Task.detached`로
    /// 시작해도 SwiftData 접근 자체는 여전히 MainActor에서 일어난다.
    func startRefillIfNeeded() {
        guard refillTask == nil else { return }
        let repository = self.repository
        let token = UUID()
        refillToken = token
        let task = Task.detached(priority: .utility) {
            let useCase = RefillPuzzleBankUseCase(repository: repository)
            _ = try? await useCase.execute()
        }
        refillTask = task
        // 이 모니터는 worker를 감싸지 않는다. cancel handle은 위 `task` 자체로 유지되고,
        // 모니터는 완료 뒤 슬롯만 비운다. token으로 오래된 완료가 새 worker를 지우지 못하게 한다.
        Task { @MainActor [weak self] in
            await task.value
            guard self?.refillToken == token else { return }
            self?.refillTask = nil
            self?.refillToken = nil
        }
    }

    /// 보충 worker를 취소하고 **종료를 확인**한다. 게임 시작(claim) 직전에 호출해야 한다
    /// (9-5절: "게임 시작은 실제 worker handle을 cancel하고 종료를 확인한 뒤 claim한다").
    func cancelRefillAndWait() async {
        guard let task = refillTask else { return }
        refillToken = nil
        task.cancel()
        await task.value
        refillTask = nil
    }

    /// 게임 시작의 유일한 공급 경계. 실제 refill worker가 끝난 뒤 같은 전용 context에서
    /// claim하고, 성공·일시 부족 어느 경우든 다음 보충을 다시 시작한다.
    func serve(difficulty: Difficulty) async throws -> GeneratedPuzzle {
        await cancelRefillAndWait()
        defer { startRefillIfNeeded() }
        switch try ServePuzzleUseCase(repository: repository).execute(difficulty: difficulty) {
        case .served(let puzzle):
            return puzzle
        case .temporarilyUnavailable:
            throw PuzzleBankUnavailableError.temporarilyUnavailable
        }
    }
}
