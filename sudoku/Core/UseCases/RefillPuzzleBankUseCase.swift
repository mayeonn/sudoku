// RefillPuzzleBankUseCase.swift
// sudoku
//
// 부족한 난이도의 뱅크를 채우는 백그라운드 보충(6-3b, 9-2절 합의).
//
// 한 worker가 부족한 난이도를 순차 처리하고, 품질 조건(`requiresGuessing == false`,
// `countSolutions(upTo:2) == .one` — PuzzleGenerator.generate가 이미 강제)을 모두 통과한
// 한 건만 즉시 저장한다. 품질 거부가 계속될 때 무한 CPU 사용을 막기 위해 **한 활성화당
// 생성 완료 또는 연속 거부 횟수에 유한 상한**을 둔다(이중 유한 상한).
//
// 작업 단위는 퍼즐 1개다(6-3 상위 브리프 4-2절). 중간 재개는 하지 않고, 완성된 것만
// 즉시 영속화한다. 취소되면 attempt 경계에서 멈춘다(엔진 취소 전파, 6-3a).
//
// **MainActor를 점유하지 않는다.** `PuzzleGenerator.generate`는 nonisolated 동기 함수이고
// Hard 등급은 실측 약 1.6~3초가 걸린다(6-3 상위 브리프 1절). `PuzzleBankRepository`는
// SwiftData 제약으로 MainActor 격리이므로, 이 타입 자체는 nonisolated로 두고 repository
// 호출마다 `await MainActor.run`으로 짧게만 hop한다 — 무거운 생성 루프는 그 바깥의
// 호출자 실행 컨텍스트(coordinator가 `.utility` priority로 시작하는 Task)에서 돈다.

import os

nonisolated struct RefillPuzzleBankUseCase {
    /// 한 활성화(execute 1회 호출)당 실제로 저장에 성공하는 최대 건수.
    /// 부족분(10 - 활성 개수)을 넘지 않되, 그 값과 별개로 폭주를 막는 절대 상한을 둔다.
    static let maxCompletionsPerActivation = 10
    /// 연속으로 품질 거부(requiresGuessing 또는 canonical 재유입)가 나올 때의 상한.
    /// 이 상한에 도달하면 이번 활성화를 멈춘다 — 무한 루프 방지(9-2절 "연속 거부 횟수 유한 상한").
    static let maxConsecutiveRejections = 50

    private let repository: any PuzzleBankRepository
    private let generate: @Sendable (Difficulty) throws -> GeneratedPuzzle
    private let makeSkeletonID: @Sendable (Board) -> String

    init(
        repository: any PuzzleBankRepository,
        generate: @escaping @Sendable (Difficulty) throws -> GeneratedPuzzle = {
            try PuzzleGenerator.generate(difficulty: $0)
        },
        makeSkeletonID: @escaping @Sendable (Board) -> String = {
            SudokuCanonicalizer.skeletonID(of: $0)
        }
    ) {
        self.repository = repository
        self.generate = generate
        self.makeSkeletonID = makeSkeletonID
    }

    /// 활성 골격이 10개 미만인 난이도를 순차로 10개까지 보충한다.
    /// - Returns: 실제로 저장한 골격 수(난이도 합산).
    func execute() async throws -> Int {
        var totalInserted = 0
        for difficulty in Difficulty.allCases {
            try Task.checkCancellation()
            totalInserted += try await refill(difficulty: difficulty)
        }
        return totalInserted
    }

    private func refill(difficulty: Difficulty) async throws -> Int {
        var activeCount = try await MainActor.run { try repository.activeCount(difficulty: difficulty) }
        guard activeCount < PuzzleBankEntry.refillTriggerThreshold else { return 0 }

        var inserted = 0
        var consecutiveRejections = 0

        while activeCount < PuzzleBankEntry.targetActiveCount,
            inserted < Self.maxCompletionsPerActivation,
            consecutiveRejections < Self.maxConsecutiveRejections
        {
            try Task.checkCancellation()

            let generated: GeneratedPuzzle
            do {
                generated = try SudokuPerformanceSignposts.$puzzleGenerationSource.withValue(.backgroundRefill) {
                    try generate(difficulty)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // 생성 자체 실패(exhaustedAttempts 등)는 거부로 취급하고 계속한다 —
                // 백그라운드라 시간 제약이 없으므로 버리고 다시 만들 수 있다(6-3 상위 브리프 4-3절).
                consecutiveRejections += 1
                continue
            }

            // 품질 필터: requiresGuessing이면 거부(4-3절). 실제 등급도 요청과 일치해야 한다 —
            // PuzzleGenerator.generate는 fallback으로 더 쉬운/어려운 등급을 반환할 수 있다.
            guard generated.analysis.outcome == .solvedLogically,
                !generated.analysis.requiresGuessing,
                generated.difficulty == difficulty
            else {
                consecutiveRejections += 1
                continue
            }

            let skeletonID = makeSkeletonID(generated.puzzle)

            try Task.checkCancellation()
            let didInsert = try await MainActor.run { () throws -> Bool in
                // canonical 중복 거부: 현재 활성 풀과 같은 골격이면 새로 넣지 않는다.
                guard try !repository.exists(skeletonID: skeletonID) else { return false }
                let entry = PuzzleBankEntry(
                    skeletonID: skeletonID,
                    difficulty: difficulty,
                    puzzleValues: generated.puzzle.cells.map(\.value),
                    solutionValues: generated.solution.cells.map { $0.value! }
                )
                try repository.insert(entry)
                return true
            }

            guard didInsert else {
                consecutiveRejections += 1
                continue
            }
            inserted += 1
            consecutiveRejections = 0
            activeCount = try await MainActor.run { try repository.activeCount(difficulty: difficulty) }
            SudokuPerformanceSignposts.signposter.emitEvent(
                "PuzzleBankRefillInserted",
                "difficulty=\(difficulty.rawValue) activeCount=\(activeCount)"
            )
        }

        return inserted
    }
}
