// GameViewModelCancellationTests.swift
// sudokuTests
//
// 6-3a: generationTask는 factory를 직접 실행하는 detached worker 자체여야 하고,
// 바깥 취소가 실제로 실행 중인 factory 호출에 전파돼야 한다. 이 스위트는 CPU-bound
// stub factory로 (a) worker가 MainActor 밖에서 실행됨, (b) 취소 후 실제로 종료함,
// (c) 취소 후 state가 ready가 되지 않고 progress가 저장되지 않음을 관측한다.
//
// 브리프 제약: Hard/Normal 실제 퍼즐을 생성하지 않고, MainActor에서 blocking semaphore를
// 쓰지 않는다. `AsyncSemaphore`(non-MainActor 컨텍스트의 DispatchSemaphore.wait)는
// `GameViewModelTests.cancelGenerationSkipsGeneratedProgress`가 쓰는 것과 같은 패턴이며
// MainActor를 막지 않으므로 이 제약에 부합한다.
//
// CHANGES_REQUIRED 반영(이번 라운드):
// - 모든 게이트 대기에 **worker 자체의 독립적인 fail-safe deadline**을 둔다. 이전 버전은
//   테스트 쪽 wait에만 timeout이 있었는데, 그것만으로는 worker(factory 클로저) 자신이
//   무한정 블록되는 회귀를 이 테스트가 감지하지 못하고 900초 watchdog까지 끌고 갈 수
//   있었다 — factory가 게이트에서 절대 안 풀리면 테스트 쪽 wait는 제때 타임아웃되지만
//   worker Task는 여전히 살아 있고, 그 detached Task가 다음 테스트/스위트 종료를 막는
//   경합이 이론상 남는다. 이제 factory 내부의 모든 blockingWait에도 짧은 fail-safe
//   deadline을 둬서, 게이트가 회귀로 영원히 안 풀려도 worker 스스로 제한 시간 내에
//   빠져나온다(테스트는 별도로 실패하지만 worker는 고아로 남지 않는다).
// - 게이트 신호는 **defer로 발행**한다. 이전 버전은 정상 경로 끝에서만 signal()을 호출했는데,
//   테스트 브리프가 "throw/assert 경로도 게이트를 풀고 worker를 join해야 한다"를 요구한다.
//   factory 클로저 안에서 signal을 defer로 옮기면, 이후 코드가 던지거나 취소로 빠져나가도
//   완료 신호가 반드시 발행되어 테스트가 그 신호를 기다리는 다른 경로를 막지 않는다.
// - 모든 테스트가 끝나기 **전에** `model.generationTask`를 캡처해 `await task?.value`로
//   실제 worker 완료를 기다린다. 이전 버전은 신호 대기 후 고정된 `Task.sleep`으로 게시
//   경로가 "돌 시간을 준다"고 가정했는데, 그 가정은 느린 환경에서 조기에 끝나
//   false pass를 낼 수 있었다(MainActor.run이 아직 안 돌았는데 단정이 통과). generationTask는
//   MainActor.run hop까지 포함한 전체 worker이므로, 그 값을 기다리면 게시 여부가 이미
//   확정된 뒤에 단정한다.
//
// CHANGES_REQUIRED 반영(Agent B 최종 라운드):
// - `cancellingGenerationStopsWorkerAndNeitherPublishesStateNorSavesProgress`의 CPU-bound
//   루프는 두 가지 서로 다른 이유(`Task.isCancelled == true` 또는 fail-safe deadline 만료)로
//   같은 모양으로 빠져나갈 수 있었다 — 취소 전파가 회귀해 `Task.isCancelled`가 절대 true가
//   안 돼도 5초 뒤 deadline이 루프를 끝내므로, `workerObservedCancellation` 신호는 두 경로
//   모두에서 발행돼 테스트가 그 차이를 구분하지 못하고 통과했다. 이제 루프를 빠져나온 원인이
//   실제로 `Task.isCancelled`였는지를 별도의 스레드 안전 `cancellationObserved` 플래그에
//   기록하고, `generationTask`를 await한 뒤 그 플래그를 명시적으로 단정한다 — fail-safe
//   deadline에 도달해 루프가 끝난 경우 이 단정이 실패해야 한다(더 이상 조용히 통과하지
//   않는다).
// - 네 테스트 모두 `defer`로 게이트 신호를 발행하는 대신, throwing이 가능한 모든 경로를
//   `do`/`catch`로 감싸 명시적 async 정리 순서를 강제한다: 어떤 단계에서 던지더라도
//   (1) 아직 풀리지 않은 게이트를 마저 신호하고 (2) 필요하면 `generationTask`를 취소하고
//   (3) 캡처해 둔 `generationTask`를 반드시 `await`한 뒤에 (4) 원래 오류를 rethrow한다.
//   `defer`는 `await`를 지원하지 않으므로(동기 클로저), 위 4단계 중 async 단계가 필요한
//   테스트 본문 쪽 정리는 `defer`로 표현할 수 없다 — 그래서 명시적 `do`/`catch`/finalization
//   헬퍼로 옮겼다. factory 클로저 내부(동기 컨텍스트)의 신호 발행은 여전히 `defer`가
//   맞는 도구이므로 그대로 둔다.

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

    // MARK: - 생성 취소: worker 실제 종료 + 무게시

    /// CPU-bound stub factory가 MainActor 밖에서 실행되고, 취소 후 실제로 루프를 빠져나와
    /// 종료 신호를 보내며, 취소 후에는 state가 ready가 되지 않고 progress도 저장되지 않는다.
    ///
    /// `cancellationObserved`는 루프가 실제로 `Task.isCancelled == true`를 관찰해 빠져나온
    /// 경우에만 set되는, fail-safe deadline 만료와는 별개인 스레드 안전 플래그다. 취소 전파가
    /// 회귀해 `Task.isCancelled`가 절대 true가 안 되면 루프는 5초 뒤 deadline으로만 빠져나오고
    /// `cancellationObserved`는 false로 남는다 — `workerObservedCancellation` 신호 하나만으로는
    /// 이 두 경로를 구분할 수 없으므로, 아래에서 `generationTask`를 await한 뒤 이 플래그를
    /// 별도로 단정한다.
    @Test func cancellingGenerationStopsWorkerAndNeitherPublishesStateNorSavesProgress() async throws {
        let repo = CancellationTestRepository()
        let workerStarted = CrossActorSignal()
        let workerObservedCancellation = CrossActorSignal()
        let mainActorOccupied = CrossActorFlag()
        let cancellationObserved = CrossActorFlag()
        let forceStop = CrossActorFlag()

        let model = GameViewModel(
            restoredState: nil,
            progressRepository: repo,
            recordRepository: repo,
            puzzleFactory: { difficulty in
                // 이 클로저는 detached worker 안에서 동기적으로 실행된다. MainActor를
                // 점유했다면 아래 플래그가 true일 것이고, off-main 실행이라면 false다.
                if Thread.isMainThread {
                    mainActorOccupied.set(true)
                }
                workerStarted.signal()
                // defer: 이 클로저 내부는 동기 코드이므로(async 정리가 필요 없다) 완료 신호
                // 발행에는 defer가 적합한 도구다 — 어떤 경로로 끝나든(정상 반환은 물론,
                // 이론상의 향후 throw 경로까지) workerObservedCancellation이 발행돼 테스트
                // 쪽 wait가 고아로 남지 않는다. (테스트 본문 쪽의 async 정리는 별도로
                // do/catch로 처리한다 — defer는 await를 지원하지 않는다.)
                defer { workerObservedCancellation.signal() }
                // CPU-bound 루프: 실제 퍼즐 생성 없이 취소를 짧은 주기로 확인한다.
                // fail-safe deadline: 취소 전파가 회귀해 Task.isCancelled가 절대 true가
                // 되지 않아도, 이 루프는 자기 자신의 독립적인 제한 시간 안에 반드시
                // 빠져나온다 — 테스트 쪽 wait의 timeout과 별개로, worker 자신이 고아로
                // 남지 않는다는 보장이다. 루프를 빠져나온 원인이 실제 취소였는지는
                // cancellationObserved에 별도로 기록한다.
                // fail-safe deadline은 테스트 실행기 전체 상한보다 충분히 짧되, 병렬 테스트로
                // MainActor 재개가 지연되는 정상 상황보다 길게 둔다. 실패 정리에서는 forceStop을
                // 즉시 set해 deadline을 기다리지 않고 worker를 종료한다.
                let deadline = Date().addingTimeInterval(30)
                while !Task.isCancelled && !forceStop.get() && Date() < deadline {
                    Thread.sleep(forTimeInterval: 0.005)
                }
                if Task.isCancelled {
                    cancellationObserved.set(true)
                }
                return Self.easyGeneratedPuzzle()
            }
        )

        model.startIfNeeded()
        // startIfNeeded()는 MainActor에서 generationTask를 동기적으로 게시하므로 첫 throwing
        // wait보다 먼저 핸들을 캡처한다. workerStarted 대기가 실패해도 catch가 이 task를
        // 취소하고 join할 수 있어 실패한 테스트 뒤에 detached worker가 남지 않는다.
        let generationTask: Task<Void, Never>? = model.generationTask

        // 모든 throwing 경로(게이트 wait 실패 포함)에서 캡처된 generationTask를 반드시
        // await한 뒤에야 rethrow한다 — defer는 await를 지원하지 않으므로 명시적
        // do/catch/finalization으로 이 정리 순서를 강제한다.
        do {
            try await workerStarted.wait(timeoutSeconds: 30, "generation worker가 시작되지 않았다")
            #expect(!mainActorOccupied.get(), "factory가 MainActor에서 실행되면 안 된다")

            model.cancelGenerationAndSave()

            // worker가 실제로 취소를 관찰하고 루프를 빠져나왔는지 bounded timeout으로
            // 기다린다. 정상 취소는 즉시 관찰되어야 하므로 6초 상한을 유지한다. 회귀 시
            // catch가 forceStop을 set하고 worker를 join하므로 고아 작업은 남지 않는다.
            try await workerObservedCancellation.wait(
                timeoutSeconds: 6, "worker가 취소를 관찰하고 종료하지 못했다 — 취소 전파 회귀")
        } catch {
            // 게이트 wait가 실패해도 worker가 30초 fail-safe까지 남지 않도록 즉시 종료시킨다.
            forceStop.set(true)
            model.cancelGenerationAndSave()
            await generationTask?.value
            throw error
        }

        // worker(= MainActor.run 게시 hop 포함)가 완전히 끝날 때까지 실제로 기다린다.
        // 임의 sleep으로 "충분히 기다렸다"고 가정하지 않는다.
        await generationTask?.value

        #expect(
            cancellationObserved.get(),
            "worker가 fail-safe deadline이 아니라 실제 Task.isCancelled로 루프를 빠져나왔어야 한다 — 취소 전파 회귀"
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
        let workerFinished = CrossActorSignal()

        let model = GameViewModel(
            restoredState: nil,
            progressRepository: repo,
            recordRepository: repo,
            puzzleFactory: { _ in
                workerStarted.signal()
                // defer: 이 클로저 내부는 동기 코드이므로 완료 신호 발행에는 defer가 맞는
                // 도구다 — 아래 blockingWait가 fail-safe deadline으로 throw해도(게이트가
                // 회귀로 영원히 안 풀리는 경우) workerFinished가 발행돼 테스트가 고아로
                // 남지 않는다.
                defer { workerFinished.signal() }
                try releaseFactory.blockingWait(timeoutSeconds: 30)
                // 취소를 무시하고 정상 반환한다.
                return Self.easyGeneratedPuzzle()
            }
        )

        model.startIfNeeded()
        let generationTask: Task<Void, Never>? = model.generationTask

        // 테스트 본문의 모든 throwing 경로에서, 아직 풀리지 않은 게이트를 마저 풀고
        // generationTask를 반드시 await한 뒤에야 rethrow한다 — defer는 await를 지원하지
        // 않으므로 명시적 do/catch로 이 정리 순서를 강제한다.
        do {
            try await workerStarted.wait(timeoutSeconds: 30, "generation worker가 시작되지 않았다")
            model.cancelGenerationAndSave()
            releaseFactory.signal()

            try await workerFinished.wait(timeoutSeconds: 35, "worker가 게이트 해제 후 종료되지 않았다")
        } catch {
            // releaseFactory가 아직 안 풀렸을 수 있는 실패 경로(예: workerStarted wait가
            // 실패한 경우)도 마저 풀어 factory가 blockingWait에서 고아로 남지 않게 한다.
            releaseFactory.signal()
            model.cancelGenerationAndSave()
            await generationTask?.value
            throw error
        }

        await generationTask?.value

        #expect(model.state == nil)
        #expect(model.loadState == .loading)
        #expect(repo.savedStates.isEmpty)
    }

    /// factory가 취소를 무시하고 던져도(일반 오류) 취소 후에는 loadState가 failed로
    /// 바뀌지 않는다. 성공 경로와 대칭인 실패 경로 가드다.
    @Test func cancellingGenerationSuppressesFailurePublishEvenWhenFactoryThrowsNonCancellationError() async throws {
        let repo = CancellationTestRepository()
        let workerStarted = CrossActorSignal()
        let releaseFactory = CrossActorSignal()
        let workerFinished = CrossActorSignal()

        let model = GameViewModel(
            restoredState: nil,
            progressRepository: repo,
            recordRepository: repo,
            puzzleFactory: { difficulty in
                workerStarted.signal()
                // defer: 이 클로저 내부는 동기 코드이므로 완료 신호 발행에는 defer가 맞는
                // 도구다 — factory가 아래에서 실제로 throw하는 경로(브리프가 요구하는
                // "throw 경로도 게이트를 풀고 worker를 join"의 대상)이므로, 신호 발행이
                // 그 throw보다 먼저 확정되도록 defer로 둔다.
                defer { workerFinished.signal() }
                try releaseFactory.blockingWait(timeoutSeconds: 30)
                throw PuzzleGenerationError.exhaustedAttempts(requested: difficulty, lastProduced: nil)
            }
        )

        model.startIfNeeded()
        let generationTask: Task<Void, Never>? = model.generationTask

        // 테스트 본문의 모든 throwing 경로에서, 아직 풀리지 않은 게이트를 마저 풀고
        // generationTask를 반드시 await한 뒤에야 rethrow한다.
        do {
            try await workerStarted.wait(timeoutSeconds: 30, "generation worker가 시작되지 않았다")
            model.cancelGenerationAndSave()
            releaseFactory.signal()

            try await workerFinished.wait(timeoutSeconds: 35, "worker가 게이트 해제 후 종료되지 않았다")
        } catch {
            releaseFactory.signal()
            model.cancelGenerationAndSave()
            await generationTask?.value
            throw error
        }

        await generationTask?.value

        #expect(model.state == nil)
        #expect(model.loadState == .loading)
        #expect(repo.savedStates.isEmpty)
    }

    // MARK: - 취소 직후 재시작이 이전 worker 정리에 침범받지 않는다

    /// 취소 직후 시작된 두 번째 generation의 슬롯을 첫 번째(이미 취소된) worker의 지연된
    /// 완료가 지우지 않는다. startIfNeeded의 MainActor.run 블록이 취소 경로에서
    /// generationTask 슬롯을 정리하지 않는다는 설계를 고정한다.
    ///
    /// 이전 버전은 두 번째 worker가 이미 완료되어 슬롯이 nil인 뒤에야 첫 worker를
    /// 풀어줬으므로, 첫 worker의 지연 완료가 "진행 중인" 두 번째 worker의 슬롯을 지우는
    /// 실제 경합을 검출하지 못했다. 이 버전은 두 번째 factory를 gate에 계속 대기시킨
    /// 상태로 첫 worker를 먼저 완료시켜, 그 완료 콜백이 아직 진행 중인 두 번째 worker의
    /// state를 건드리지 않는지 확인한 뒤에야 두 번째 worker를 풀어 ready 게시까지 확인한다.
    @Test func cancelledWorkerCompletionDoesNotClearNewGenerationSlot() async throws {
        let repo = CancellationTestRepository()
        let firstWorkerStarted = CrossActorSignal()
        let releaseFirstWorker = CrossActorSignal()
        let firstWorkerFinished = CrossActorSignal()
        let secondWorkerStarted = CrossActorSignal()
        let releaseSecondWorker = CrossActorSignal()
        let secondWorkerFinished = CrossActorSignal()

        var callCount = 0
        let callCountLock = NSLock()
        let model = GameViewModel(
            restoredState: nil,
            progressRepository: repo,
            recordRepository: repo,
            puzzleFactory: { _ in
                callCountLock.lock()
                callCount += 1
                let isFirstCall = callCount == 1
                callCountLock.unlock()
                if isFirstCall {
                    firstWorkerStarted.signal()
                    // defer: 이 클로저 내부는 동기 코드이므로 완료 신호 발행에는 defer가
                    // 맞는 도구다 — 이 worker가 어떤 경로로 끝나든(정상 반환, 또는 향후
                    // throw 경로로 바뀌어도) firstWorkerFinished가 발행되어야 테스트가
                    // 뒤이어 두 번째 worker를 안전하게 조작할 수 있다.
                    defer { firstWorkerFinished.signal() }
                    try releaseFirstWorker.blockingWait(timeoutSeconds: 30)
                    return Self.easyGeneratedPuzzle()
                }
                // 두 번째 호출(재시작)은 gate에서 대기하다가 테스트가 명시적으로 풀어줄 때 반환한다.
                secondWorkerStarted.signal()
                defer { secondWorkerFinished.signal() }
                try releaseSecondWorker.blockingWait(timeoutSeconds: 30)
                return Self.easyGeneratedPuzzle()
            }
        )

        model.startIfNeeded()

        // startIfNeeded()가 동기적으로 게시한 첫 task를 첫 throwing wait보다 먼저 캡처한다.
        let firstGenerationTask: Task<Void, Never>? = model.generationTask
        var secondGenerationTask: Task<Void, Never>?

        // 테스트 본문의 모든 throwing 경로에서, 아직 풀리지 않은 두 게이트를 모두 마저 풀고
        // 캡처된 두 generationTask를 모두 반드시 await한 뒤에야 rethrow한다. 이 테스트는
        // 두 worker(첫 번째·두 번째)를 순차로 다루므로, 실패 시점에 따라 두 task 중 하나만
        // 캡처돼 있을 수 있다 — 정리 헬퍼는 옵셔널 상태를 그대로 반영해 아직 nil인 task는
        // 건너뛴다.

        func finalizeAfterFailure() async {
            releaseFirstWorker.signal()
            releaseSecondWorker.signal()
            model.cancelGenerationAndSave()
            await firstGenerationTask?.value
            await secondGenerationTask?.value
        }

        do {
            try await firstWorkerStarted.wait(timeoutSeconds: 30, "첫 worker가 시작되지 않았다")
            model.cancelGenerationAndSave()

            // 두 번째 generation을 곧바로 시작한다. loadState는 cancelGenerationAndSave가
            // 건드리지 않으므로 여전히 .loading이고 startIfNeeded의 가드를 통과한다.
            model.startIfNeeded()
            secondGenerationTask = model.generationTask
            try await secondWorkerStarted.wait(timeoutSeconds: 30, "두 번째 worker가 시작되지 않았다")

            // 두 번째 worker가 아직 gate에서 대기 중인 상태로(진행 중) 첫 worker를 완료시킨다.
            // 이 시점에 첫 worker의 완료 콜백이 실행되면, 진행 중인 두 번째 worker의 상태를
            // 건드리지 않아야 한다(취소 경로는 슬롯을 정리하지 않는다는 설계).
            releaseFirstWorker.signal()
            try await firstWorkerFinished.wait(timeoutSeconds: 35, "첫 worker가 완료되지 않았다")
        } catch {
            await finalizeAfterFailure()
            throw error
        }

        // 첫 worker(= 그 MainActor.run 게시 hop)가 완전히 끝날 때까지 실제로 기다린다.
        await firstGenerationTask?.value

        // 두 번째 worker는 아직 gate에서 대기 중이므로, 첫(취소된) worker의 완료 게시가
        // 끝난 이 시점에 state가 ready라면 그것은 첫 worker가 잘못 게시한 것이다.
        #expect(model.state == nil, "취소된 첫 worker가 게시하면 안 된다")
        #expect(model.loadState == .loading)

        // 이제 두 번째 worker를 풀어 정상 완료·게시를 확인한다. 이 구간도 throwing이므로
        // 실패 시 두 게이트를 마저 풀고 두 task를 모두 join한 뒤 rethrow한다.
        do {
            releaseSecondWorker.signal()
            try await secondWorkerFinished.wait(timeoutSeconds: 35, "두 번째 worker가 완료되지 않았다")
        } catch {
            await finalizeAfterFailure()
            throw error
        }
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

    func loadProgresses() throws -> RestoredGameProgresses {
        RestoredGameProgresses(active: savedStates.last, terminal: [])
    }

    func saveProgress(_ state: GameState) throws { savedStates.append(state) }

    func deleteProgress(puzzleID: String) throws { deletedPuzzleIDs.append(puzzleID) }

    func save(_ record: CompletedGameRecord) throws { recordedStates.append(record) }

    func fetchAll() throws -> [CompletedGameRecord] { recordedStates }
}

/// 테스트 전용 타임아웃 오류. 취소 전파 회귀로 신호가 영원히 오지 않을 때, 테스트를
/// 900초 상한까지 매달아 두는 대신(브리프가 금지하는 실패 형태) 즉시 실패시킨다.
private struct SignalTimeoutError: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

/// 비차단 신호. `await wait(timeoutSeconds:)`는 MainActor를 막지 않는다(내부적으로 별도
/// Task에서 DispatchSemaphore.wait를 수행한다) — `GameViewModelTests.AsyncSemaphore`와
/// 같은 패턴이되, 회귀로 신호가 영원히 오지 않을 때를 위한 bounded timeout이 추가됐다.
private final class CrossActorSignal: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)

    func signal() {
        semaphore.signal()
    }

    /// 신호가 올 때까지 **현재 스레드를 막는다.** off-main(detached Task) 컨텍스트에서만
    /// 호출해야 한다 — MainActor에서 호출하면 교착 위험이 있다(브리프가 경고하는 경로).
    /// timeout 내에 신호가 오지 않으면 throw한다 — 이것이 factory 클로저 내부의 fail-safe
    /// deadline이다. 게이트가 (회귀로) 영원히 안 풀려도 이 호출자가 5초 안에 빠져나오므로,
    /// 그 클로저를 실행 중인 detached worker Task가 고아로 영원히 남지 않는다.
    func blockingWait(timeoutSeconds: TimeInterval) throws {
        guard semaphore.wait(timeout: .now() + timeoutSeconds) == .success else {
            throw SignalTimeoutError(message: "신호를 \(timeoutSeconds)초 안에 받지 못했다(타임아웃)")
        }
    }

    /// MainActor를 막지 않는 비차단 대기. 별도 디스패치 큐에서 blocking wait를 수행하고
    /// continuation으로 결과를 돌린다(async 컨텍스트에서 직접 DispatchSemaphore.wait를
    /// 호출하지 않는다). timeout 내에 신호가 오지 않으면 throw한다.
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

/// 스레드 안전 Bool 플래그. factory 클로저(off-main)와 테스트(MainActor) 양쪽에서 접근한다.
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
