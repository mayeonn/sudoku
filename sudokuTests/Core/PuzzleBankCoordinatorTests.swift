// sudokuTests

import Foundation
import SwiftData
import Testing

@testable import sudoku

@MainActor
struct PuzzleBankCoordinatorTests {
    @Test func latestActiveStateRestartsOnceAfterCancellationFinishes() async throws {
        let release = PuzzleBankAsyncSignal()
        let probe = PuzzleBankRefillProbe()
        let coordinator = PuzzleBankCoordinator(
            container: try makeContainer(),
            refillOperation: { await Self.runRefill(probe: probe, release: release) }
        )

        coordinator.setRefillEnabled(true)
        try await waitUntil { await probe.snapshot().starts == 1 }

        coordinator.setRefillEnabled(false)
        coordinator.setRefillEnabled(true)
        try await waitUntil { await probe.snapshot().cancellations == 1 }
        #expect(await probe.snapshot().starts == 1)

        release.signal()
        try await waitUntil { await probe.snapshot().starts == 2 }
        let restarted = await probe.snapshot()
        #expect(restarted.maximumConcurrent == 1)

        coordinator.setRefillEnabled(false)
        try await waitUntil { await probe.snapshot().cancellations == 2 }
        release.signal()
        await coordinator.cancelRefillAndWait()

        let stopped = await probe.snapshot()
        #expect(stopped.running == 0)
        #expect(stopped.starts == 2)
    }

    @Test func backgroundDuringServeDoesNotRestartRefillUntilActiveAgain() async throws {
        let container = try makeContainer()
        try insertServablePuzzle(into: container)
        let release = PuzzleBankAsyncSignal()
        let probe = PuzzleBankRefillProbe()
        let coordinator = PuzzleBankCoordinator(
            container: container,
            refillOperation: { await Self.runRefill(probe: probe, release: release) }
        )

        coordinator.setRefillEnabled(true)
        try await waitUntil { await probe.snapshot().starts == 1 }

        let serveTask = Task { try await coordinator.serve(difficulty: .easy) }
        try await waitUntil { await probe.snapshot().cancellations == 1 }
        coordinator.setRefillEnabled(false)
        release.signal()

        let served = try await serveTask.value
        #expect(served.skeletonID == "serve-fixture")
        #expect(await probe.snapshot().starts == 1)

        coordinator.setRefillEnabled(true)
        try await waitUntil { await probe.snapshot().starts == 2 }
        coordinator.setRefillEnabled(false)
        try await waitUntil { await probe.snapshot().cancellations == 2 }
        release.signal()
        await coordinator.cancelRefillAndWait()
    }

    private static func runRefill(
        probe: PuzzleBankRefillProbe,
        release: PuzzleBankAsyncSignal
    ) async {
        await probe.begin()
        do {
            try await Task.sleep(nanoseconds: UInt64.max)
        } catch is CancellationError {
            await probe.recordCancellation()
        } catch {
            return
        }
        await release.wait()
        await probe.end()
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: @escaping @MainActor () async -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw PuzzleBankCoordinatorTestError.timeout
    }

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: PuzzleProgress.self, GameRecord.self, PuzzleBankEntry.self, PuzzleBankState.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    private func insertServablePuzzle(into container: ModelContainer) throws {
        let solution = (0..<81).map { index in
            let row = index / 9
            let column = index % 9
            return ((row * 3 + row / 3 + column) % 9) + 1
        }
        var puzzle = solution.map(Optional.some)
        puzzle[0] = nil
        container.mainContext.insert(
            PuzzleBankEntry(
                skeletonID: "serve-fixture",
                difficulty: .easy,
                puzzleValues: puzzle,
                solutionValues: solution
            )
        )
        try container.mainContext.save()
    }
}

private enum PuzzleBankCoordinatorTestError: Error {
    case timeout
}

private actor PuzzleBankRefillProbe {
    private var starts = 0
    private var running = 0
    private var maximumConcurrent = 0
    private var cancellations = 0

    func begin() {
        starts += 1
        running += 1
        maximumConcurrent = max(maximumConcurrent, running)
    }

    func recordCancellation() {
        cancellations += 1
    }

    func end() {
        running -= 1
    }

    func snapshot() -> (starts: Int, running: Int, maximumConcurrent: Int, cancellations: Int) {
        (starts, running, maximumConcurrent, cancellations)
    }
}

private final class PuzzleBankAsyncSignal: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)

    nonisolated func signal() {
        semaphore.signal()
    }

    nonisolated func wait(timeout: DispatchTimeInterval = .seconds(5)) async {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                _ = self.semaphore.wait(timeout: .now() + timeout)
                continuation.resume()
            }
        }
    }
}
