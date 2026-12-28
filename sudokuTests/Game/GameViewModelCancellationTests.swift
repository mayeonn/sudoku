// GameViewModelCancellationTests.swift
// sudokuTests
//
// 6-3b: puzzleFactory는 `@MainActor @Sendable (Difficulty) async throws -> GeneratedPuzzle`로
// 바뀌었다(ServePuzzleUseCase가 SwiftData MainActor 격리 경계를 await해야 하므로, 동기 계약을
// 유지할 안전한 브리지가 없다 — 6-3b 설계 토론에서 확인). `generationTask`는 이제 factory를
// **현재 MainActor 문맥을 상속하는 일반 Task**로 직접 await하는 요청 worker 자체다(6-3a
// "wrapper Task 금지" 패턴은 유지하되 `Task.detached`가 아니다). 이 스위트는 그 계약을
// 기준으로 (a) 취소가 실행 중인 factory await에 전파됨, (b) 취소 후 state가 ready가 되지
// 않고 progress도 저장되지 않음, (c) 취소 직후 재시작된 새 worker 슬롯이 이전(취소된)
// worker의 지연 완료로 지워지지 않음을 관측한다.
//
// 브리프 제약: Hard/Normal 실제 퍼즐을 생성하지 않고, MainActor에서 blocking 호출을 쓰지
// 않는다. factory는 MainActor 문맥을 상속하므로 내부에서 `Thread.sleep`이나
// `DispatchSemaphore.wait` 같은 동기 블로킹을 쓰면 MainActor 자체가 멈춰 테스트 본문의
// `model.cancelGenerationAndSave()`나 게이트 `signal()` 호출도 실행되지 못하고 교착한다
// (이 회귀를 `GameViewModelTests.cancelGenerationSkipsGeneratedProgress`에서 실제로 관측했다
// — 동기 factory가 MainActor 위에서 blocking wait를 호출해 fail-safe timeout으로 죽었다).
// 그래서 이 스위트의 모든 게이트 대기는 `CrossActorSignal.wait(timeoutSeconds:)`(비차단,
// 별도 디스패치 큐에서 blocking, continuation으로 MainActor에 결과만 돌림)로 구현한다.
//
// factory 자신의 취소 관찰은 `Task.checkCancellation()`으로 표현한다 — 취소된 Task가
// `await`되는 지점(여기서는 게이트 대기 직후)마다 명시적으로 확인해야 관찰되고, `async`
// 함수라고 해서 자동으로 선점되지 않는다.

import Foundation
import Testing

@testable import sudoku

@MainActor
struct GameViewModelCancellationTests {

    // MARK: - 픽스처

    private static nonisolated func easyGeneratedPuzzle() -> GeneratedPuzzle {
        let solution = (0..<81).map { index -> Int in
            let (row, column) = (index / 9, index % 9)
            return ((row * 3 + row / 3 + column) % 9) + 1
        }
        let puzzleValues: [Int?] = solution.enumerated().map { $0.offset == 2 ? nil : $0.element }
        return GeneratedPuzzle(
            puzzle: Board(cells: puzzleValues.map { Cell(value: $0, isGiven: $0 != nil) }),
            solution: Board(cells: solution.map { Cell(value: $0, isGiven: false) }),
            difficulty: .easy,
            analysis: DifficultyAnalysis(
                difficulty: .easy,
                techniqueCounts: [:],
                totalSteps: 1,
                highestTechnique: .nakedSingle,
                outcome: .solvedLogically
            )
        )
    }

    // MARK: - 생성 취소: 실제 취소 전파 + 무게시

    /// 취소된 뒤에는 factory의 게이트 대기가 `CancellationError`로 끝나고, state가 ready가
    /// 되지 않으며 progress도 저장되지 않는다.
    ///
    /// `cancellationObserved`는 factory가 게이트 대기에서 빠져나온 뒤 명시적으로
    /// `Task.checkCancellation()`을 호출해 실제로 취소를 관찰한 경우에만 set되는 플래그다.
    /// 게이트 자체의 fail-safe timeout(회귀 시 30초 뒤 throw)과 실제 취소를 구분하기 위해
    /// 별도로 기록한다 — 취소 전파가 회귀해 Task가 절대 취소되지 않으면 이 플래그는 false로
    /// 남고, 대신 게이트가 fail-safe timeout으로 던진 `SignalTimeoutError`가 노출된다.
    @Test func cancellingGenerationStopsWorkerAndNeitherPublishesStateNorSavesProgress() async throws {
        let repo = CancellationTestRepository()
        let workerStarted = CrossActorSignal()
        let releaseFactory = CrossActorSignal()
        let cancellationObserved = CrossActorFlag()

        let model = GameViewModel(
            restoredState: nil,
            progressRepository: repo,
            recordRepository: repo,
            puzzleFactory: { difficulty in
                workerStarted.signal()
                // 게이트 대기 자체는 절대 안 풀려도(이 테스트에서는 취소로 먼저 끝난다)
                // fail-safe timeout으로 회귀를 드러낸다 — 900초 watchdog까지 매달리지 않는다.
                try await releaseFactory.wait(timeoutSeconds: 30, "releaseFactory 신호를 받지 못했다")
                // await 경계를 지난 뒤 명시적으로 취소를 확인한다. Task가 실제로 취소됐다면
                // 여기서 CancellationError가 던져지고, 아래 반환문에는 도달하지 않는다.
                try Task.checkCancellation()
                cancellationObserved.set(true)
                return Self.easyGeneratedPuzzle()
            }
        )

        model.startIfNeeded()
        // startIfNeeded()는 MainActor에서 generationTask를 동기적으로 게시하므로 첫 await보다
        // 먼저 핸들을 캡처한다. 이후 실패 경로에서도 이 task를 취소하고 join할 수 있어
        // 실패한 테스트 뒤에 고아 worker가 남지 않는다.
        let generationTask: Task<Void, Never>? = model.generationTask

        try await workerStarted.wait(timeoutSeconds: 30, "generation worker가 시작되지 않았다")
        model.cancelGenerationAndSave()
        releaseFactory.signal()

        // worker(= MainActor 게시 hop 포함)가 완전히 끝날 때까지 실제로 기다린다. 임의
        // sleep으로 "충분히 기다렸다"고 가정하지 않는다.
        await generationTask?.value

        #expect(
            !cancellationObserved.get(),
            "취소된 factory가 취소 확인을 지나쳐 정상 완료로 이어지면 안 된다 — 취소 전파 회귀"
        )
        #expect(model.state == nil)
        #expect(model.loadState == .loading)
        #expect(repo.savedStates.isEmpty)
    }

    /// factory가 취소를 무시하고 정상적으로 GeneratedPuzzle을 반환해도(취소를 관찰하지 않는
    /// factory), post-await 취소 가드가 게시를 막는다. 이는 옛 이중 Task 구조에서 실제로
    /// 있었던 회귀(가드를 지우면 취소 후에도 state가 ready가 되고 progress가 저장됨)를
    /// 다시 잡는 테스트다.
    @Test func cancellingGenerationSuppressesPublishEvenWhenFactoryIgnoresCancellationAndReturnsNormally() async throws {
        let repo = CancellationTestRepository()
        let workerStarted = CrossActorSignal()
        let releaseFactory = CrossActorSignal()

        let model = GameViewModel(
            restoredState: nil,
            progressRepository: repo,
            recordRepository: repo,
            puzzleFactory: { _ in
                workerStarted.signal()
                try await releaseFactory.wait(timeoutSeconds: 30, "releaseFactory 신호를 받지 못했다")
                // 취소를 무시하고 정상 반환한다(Task.checkCancellation을 호출하지 않는다).
                return Self.easyGeneratedPuzzle()
            }
        )

        model.startIfNeeded()
        let generationTask: Task<Void, Never>? = model.generationTask

        try await workerStarted.wait(timeoutSeconds: 30, "generation worker가 시작되지 않았다")
        model.cancelGenerationAndSave()
        releaseFactory.signal()

        await generationTask?.value

        #expect(model.state == nil)
        #expect(model.loadState == .loading)
        #expect(repo.savedStates.isEmpty)
    }

    /// factory가 취소 후 일반 오류(취소가 아닌)를 던져도 취소 후에는 loadState가 failed로
    /// 바뀌지 않는다. 성공 경로와 대칭인 실패 경로 가드다.
    @Test func cancellingGenerationSuppressesFailurePublishEvenWhenFactoryThrowsNonCancellationError() async throws {
        let repo = CancellationTestRepository()
        let workerStarted = CrossActorSignal()
        let releaseFactory = CrossActorSignal()

        let model = GameViewModel(
            restoredState: nil,
            progressRepository: repo,
            recordRepository: repo,
            puzzleFactory: { difficulty in
                workerStarted.signal()
                try await releaseFactory.wait(timeoutSeconds: 30, "releaseFactory 신호를 받지 못했다")
                throw PuzzleGenerationError.exhaustedAttempts(requested: difficulty, lastProduced: nil)
            }
        )

        model.startIfNeeded()
        let generationTask: Task<Void, Never>? = model.generationTask

        try await workerStarted.wait(timeoutSeconds: 30, "generation worker가 시작되지 않았다")
        model.cancelGenerationAndSave()
        releaseFactory.signal()

        await generationTask?.value

        #expect(model.state == nil)
        #expect(model.loadState == .loading)
        #expect(repo.savedStates.isEmpty)
    }

    // MARK: - 취소 직후 재시작이 이전 worker 정리에 침범받지 않는다

    /// 취소 직후 시작된 두 번째 generation의 슬롯을 첫 번째(이미 취소된) worker의 지연된
    /// 완료가 지우지 않는다. startIfNeeded의 완료 콜백이 취소 경로에서 generationTask 슬롯을
    /// 정리하지 않는다는 설계를 고정한다.
    ///
    /// 두 번째 factory를 게이트에 계속 대기시킨 상태로 첫 worker를 먼저 완료시켜, 그 완료
    /// 콜백이 아직 진행 중인 두 번째 worker의 state를 건드리지 않는지 확인한 뒤에야 두 번째
    /// worker를 풀어 ready 게시까지 확인한다.
    @Test func cancelledWorkerCompletionDoesNotClearNewGenerationSlot() async throws {
        let repo = CancellationTestRepository()
        let firstWorkerStarted = CrossActorSignal()
        let releaseFirstWorker = CrossActorSignal()
        let secondWorkerStarted = CrossActorSignal()
        let releaseSecondWorker = CrossActorSignal()

        let callCount = CrossActorCounter()
        let model = GameViewModel(
            restoredState: nil,
            progressRepository: repo,
            recordRepository: repo,
            puzzleFactory: { _ in
                let isFirstCall = callCount.incrementAndGet() == 1
                if isFirstCall {
                    firstWorkerStarted.signal()
                    try await releaseFirstWorker.wait(timeoutSeconds: 30, "releaseFirstWorker 신호를 받지 못했다")
                    return Self.easyGeneratedPuzzle()
                }
                // 두 번째 호출(재시작)은 게이트에서 대기하다가 테스트가 명시적으로 풀어줄 때 반환한다.
                secondWorkerStarted.signal()
                try await releaseSecondWorker.wait(timeoutSeconds: 30, "releaseSecondWorker 신호를 받지 못했다")
                return Self.easyGeneratedPuzzle()
            }
        )

        model.startIfNeeded()
        // startIfNeeded()가 동기적으로 게시한 첫 task를 첫 await보다 먼저 캡처한다.
        let firstGenerationTask: Task<Void, Never>? = model.generationTask

        try await firstWorkerStarted.wait(timeoutSeconds: 30, "첫 worker가 시작되지 않았다")
        model.cancelGenerationAndSave()

        // 두 번째 generation을 곧바로 시작한다. loadState는 cancelGenerationAndSave가
        // 건드리지 않으므로 여전히 .loading이고 startIfNeeded의 가드를 통과한다.
        model.startIfNeeded()
        let secondGenerationTask: Task<Void, Never>? = model.generationTask
        try await secondWorkerStarted.wait(timeoutSeconds: 30, "두 번째 worker가 시작되지 않았다")

        // 두 번째 worker가 아직 게이트에서 대기 중인 상태로(진행 중) 첫 worker를 완료시킨다.
        // 이 시점에 첫 worker의 완료 콜백이 실행되면, 진행 중인 두 번째 worker의 상태를
        // 건드리지 않아야 한다(취소 경로는 슬롯을 정리하지 않는다는 설계).
        releaseFirstWorker.signal()
        // 첫 worker(그 MainActor 게시 hop 포함)가 완전히 끝날 때까지 실제로 기다린다.
        await firstGenerationTask?.value

        // 두 번째 worker는 아직 게이트에서 대기 중이므로, 첫(취소된) worker의 완료 게시가
        // 끝난 이 시점에 state가 ready라면 그것은 첫 worker가 잘못 게시한 것이다.
        #expect(model.state == nil, "취소된 첫 worker가 게시하면 안 된다")
        #expect(model.loadState == .loading)

        // 이제 두 번째 worker를 풀어 정상 완료·게시를 확인한다.
        releaseSecondWorker.signal()
        await secondGenerationTask?.value

        #expect(model.state != nil)
        #expect(model.loadState == .ready)
    }
}

// MARK: - 테스트 지원 타입

/// 힌트/생성 테스트용 최소 저장소 스텁.
private final class CancellationTestRepository: GameProgressRepository, GameRecordRepository {
    var savedStates: [GameState] = []
    var deletedPuzzleIDs: [String] = []
    var recordedStates: [CompletedGameRecord] = []

    func loadProgresses(legacyErrorMode: GameErrorMode) throws -> RestoredGameProgresses {
        RestoredGameProgresses(active: savedStates.last, terminal: [])
    }

    func saveProgress(_ state: GameState) throws { savedStates.append(state) }

    func deleteProgress(attemptID: String) throws { deletedPuzzleIDs.append(attemptID) }

    func save(_ record: CompletedGameRecord) throws { recordedStates.append(record) }

    func fetchAll() throws -> [CompletedGameRecord] { recordedStates }
}

/// 테스트 전용 타임아웃 오류. 취소 전파 회귀로 신호가 영원히 오지 않을 때, 테스트를
/// 900초 상한까지 매달아 두는 대신(브리프가 금지하는 실패 형태) 즉시 실패시킨다.
private struct SignalTimeoutError: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

/// MainActor를 막지 않는 비차단 신호. `puzzleFactory`는 이제 MainActor 문맥을 상속하는
/// 일반 Task에서 직접 await되므로(6-3b), 이 안에서 동기 blocking wait를 쓰면 MainActor
/// 자체가 멈춰 테스트 본문의 `cancelGenerationAndSave()`나 `signal()` 호출도 실행되지
/// 못하고 교착한다. `wait(timeoutSeconds:)`는 내부적으로 별도 디스패치 큐에서
/// `DispatchSemaphore.wait`를 수행하고 결과만 continuation으로 돌려, 호출자의 실행 문맥
/// (MainActor 포함)을 막지 않는다.
private final class CrossActorSignal: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)

    func signal() {
        semaphore.signal()
    }

    /// 신호가 올 때까지 비차단으로 기다린다. timeout 내에 신호가 오지 않으면 throw한다 —
    /// 이것이 게이트 자신의 fail-safe deadline이다. 회귀로 신호가 영원히 안 와도 이 호출이
    /// 제한 시간 안에 빠져나오므로, 이 게이트를 기다리는 worker Task가 고아로 영원히
    /// 남지 않는다.
    func wait(timeoutSeconds: TimeInterval, _ message: @autoclosure @escaping () -> String) async throws {
        let didSignal = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = self.semaphore.wait(timeout: .now() + timeoutSeconds)
                continuation.resume(returning: result == .success)
            }
        }
        guard didSignal else {
            throw SignalTimeoutError(message: message())
        }
    }
}

/// 스레드 안전 Bool 플래그. factory 클로저와 테스트(MainActor) 양쪽에서 접근한다.
private final class CrossActorFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func set(_ newValue: Bool) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

/// 스레드 안전 호출 횟수 카운터. `cancelledWorkerCompletionDoesNotClearNewGenerationSlot`에서
/// 몇 번째 factory 호출인지(첫 worker vs 재시작된 두 번째 worker)를 구분한다.
private final class CrossActorCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func incrementAndGet() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}
