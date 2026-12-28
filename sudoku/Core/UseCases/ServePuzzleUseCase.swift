// ServePuzzleUseCase.swift
// sudoku
//
// 뱅크에서 판을 서브하는 직렬 claim(6-3b, 9-2절 합의).
//
// 후보 선택 → useCount·전역 ordinal 갱신 → 저장 성공까지 await 없는 임계 구역으로
// 직렬화한다. 저장이 실패하면 변경을 되돌리고 퍼즐을 반환하지 않는다.
//
// 쿨다운은 난이도와 무관한 전체 최근 7판이며 claim 저장 성공 시점에 소비한다.
// 후보가 없으면 쿨다운이나 5회 상한을 깨지 않고 `temporarilyUnavailable`을 반환한다.

import Foundation

enum ServePuzzleOutcome: Equatable {
    case served(PlayablePuzzle)
    case temporarilyUnavailable
}

@MainActor
struct ServePuzzleUseCase {
    private let repository: any PuzzleBankRepository
    private let rng: () -> any RandomNumberGenerator

    init(
        repository: any PuzzleBankRepository,
        rng: @escaping () -> any RandomNumberGenerator = { SystemRandomNumberGenerator() }
    ) {
        self.repository = repository
        self.rng = rng
    }

    /// 지정 난이도의 판을 서브한다. 공급 가능한 후보가 없거나 경쟁 중 후보가 사라진 경우만
    /// `.temporarilyUnavailable`로 표현한다. 저장 오류는 정상적인 재고 부족과 구분할 수 있도록
    /// 그대로 던지며, 어느 경우에도 foreground 생성으로 fallback하지 않는다.
    func execute(difficulty: Difficulty) throws -> ServePuzzleOutcome {
        let recentIDs = Set(try repository.recentSkeletonIDs())
        let candidates = try repository.claimableCandidates(
            difficulty: difficulty,
            excludingSkeletonIDs: recentIDs
        )
        let oldestCandidates = Array(candidates.prefix(PuzzleBankEntry.oldestCandidateWindow))
        guard !oldestCandidates.isEmpty else {
            return .temporarilyUnavailable
        }

        var localRNG = rng()
        let candidate = oldestCandidates[Int.random(in: 0..<oldestCandidates.count, using: &localRNG)]
        // 5번째 claim은 행을 삭제하므로 공급에 필요한 값을 먼저 값 타입으로 확보한다.
        let skeletonID = candidate.skeletonID
        let puzzle = candidate.puzzleBoard()
        let solution = candidate.solutionBoard()

        guard try repository.claim(skeletonID: skeletonID) else {
            return .temporarilyUnavailable
        }

        // claim 저장 성공 뒤에는 취소돼도 이미 시작된 판으로 보아 사용 1회를 유지한다.
        let plan = SudokuTransformation.random(rng: &localRNG)
        let transformedPuzzle = plan.apply(to: puzzle)
        let transformedSolution = plan.apply(to: solution)

        // 입고 시 이미 요청 난이도·논리 완결·유일해를 검증했으므로 공급 경로에서는 solver를
        // 다시 실행하지 않고 검증 결과만 전달한다.
        let generated = PlayablePuzzle(
            puzzle: transformedPuzzle,
            solution: transformedSolution,
            difficulty: difficulty,
            requiresGuessing: false,
            skeletonID: skeletonID
        )
        return .served(generated)
    }
}
