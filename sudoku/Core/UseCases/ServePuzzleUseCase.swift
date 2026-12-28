// ServePuzzleUseCase.swift
// sudoku
//
// 뱅크에서 판을 서브하는 직렬 claim(6-3b, 9-2절 합의).
//
// 후보 선택 → useCount·전역 ordinal 갱신 → 저장 성공까지 await 없는 임계 구역으로
// 직렬화한다. 저장이 실패하면 변경을 되돌리고 퍼즐을 반환하지 않는다.
//
// 쿨다운은 난이도와 무관한 전체 최근 15판이며 claim 저장 성공 시점에 소비한다.
// 후보가 없으면 쿨다운이나 5회 상한을 깨지 않고 `temporarilyUnavailable`을 반환한다.

import Foundation

enum ServePuzzleOutcome: Equatable {
    case served(GeneratedPuzzle)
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
        let cooldownFloor = try repository.currentMaxOrdinal() - PuzzleBankEntry.cooldownWindow + 1
        let candidates = try repository.claimableCandidates(difficulty: difficulty, cooldownFloor: cooldownFloor)
        guard let candidate = candidates.first else {
            return .temporarilyUnavailable
        }

        let newOrdinal = try repository.currentMaxOrdinal() + 1
        guard try repository.markServed(
            skeletonID: candidate.skeletonID,
            newOrdinal: newOrdinal
        ) else {
            return .temporarilyUnavailable
        }

        // claim 저장 성공 뒤에는 취소돼도 이미 시작된 판으로 보아 사용 1회를 유지한다.
        var localRNG = rng()
        let plan = SudokuTransformation.random(rng: &localRNG)
        let transformedPuzzle = plan.apply(to: candidate.puzzleBoard())
        let transformedSolution = plan.apply(to: candidate.solutionBoard())
        let analysis = try Solver.analyzeDifficulty(board: transformedPuzzle)

        let generated = GeneratedPuzzle(
            puzzle: transformedPuzzle,
            solution: transformedSolution,
            difficulty: difficulty,
            analysis: analysis,
            skeletonID: candidate.skeletonID
        )
        return .served(generated)
    }
}
