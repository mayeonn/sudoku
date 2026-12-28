// HomeViewModel.swift
// sudoku

import Foundation
import Observation
import os

nonisolated struct HomePersistenceMembership: Equatable {
    let progressIDs: [String]
    let recordIDs: [String]

    init(progressIDs: [String], recordIDs: [String]) {
        self.progressIDs = progressIDs.sorted()
        self.recordIDs = recordIDs.sorted()
    }
}

@MainActor
@Observable
final class HomeViewModel {
    nonisolated enum NewGameWorkerOutcome: Sendable {
        case served(PlayablePuzzle)
        case unavailable
        case failed
        case cancelled
    }

    private(set) var restorableProgress: GameState?
    private(set) var highestScore: Int?
    private(set) var progressLoadErrorMessage: String?
    private(set) var didFailHighestScore = false
    private(set) var isLoadingProgress = true
    private(set) var isDifficultySheetPresented = false
    private(set) var isPreparingNewGame = false
    private(set) var newGameErrorMessage: String?
    private(set) var preparedGameState: GameState?

    /// 가장 최근 새 게임 준비 worker. 난이도 중복 탭을 막고 테스트가 임의 sleep 없이
    /// 실제 claim 완료를 기다릴 수 있게 읽기만 노출한다.
    @ObservationIgnored private(set) var newGameTask: Task<NewGameWorkerOutcome, Never>?
    @ObservationIgnored private var newGameToken: UUID?

    @ObservationIgnored private var progressRepository: (any GameProgressRepository)?
    @ObservationIgnored private var recordRepository: (any GameRecordRepository)?
    @ObservationIgnored private var userID: String?

    func start(
        progressRepository: any GameProgressRepository,
        recordRepository: any GameRecordRepository,
        userID: String?
    ) {
        self.progressRepository = progressRepository
        self.recordRepository = recordRepository
        self.userID = userID
        refresh()
    }

    func refresh() {
        guard let progressRepository, let recordRepository else { return }
        isLoadingProgress = true
        defer { isLoadingProgress = false }

        do {
            let restored = try progressRepository.loadProgresses()
            let finalizer = FinalizeTerminalGameUseCase(
                progressRepository: progressRepository,
                recordRepository: recordRepository
            )
            for state in restored.terminal {
                finalizer.execute(state: state, userID: userID)
            }
            restorableProgress = try progressRepository.loadProgresses().active
            progressLoadErrorMessage = nil
        } catch {
            // A transient read failure must not erase a previously verified Continue target.
            progressLoadErrorMessage = "저장된 게임을 불러오지 못했습니다."
        }

        do {
            highestScore = try LoadHighestScoreUseCase(repository: recordRepository).execute()
            didFailHighestScore = false
        } catch {
            highestScore = nil
            didFailHighestScore = true
        }
    }

    func presentDifficultySheet() {
        guard newGameTask == nil else { return }
        newGameErrorMessage = nil
        isDifficultySheetPresented = true
    }

    func dismissDifficultySheet() {
        cancelNewGamePreparation()
        isDifficultySheetPresented = false
    }

    func startNewGame(
        difficulty: Difficulty,
        mistakeLimit: Int?,
        errorMode: GameErrorMode,
        puzzleFactory: @escaping @Sendable (Difficulty) async throws -> PlayablePuzzle
    ) {
        guard progressRepository != nil, newGameTask == nil else { return }

        let token = UUID()
        newGameToken = token
        isPreparingNewGame = true
        newGameErrorMessage = nil
        let signposter = SudokuPerformanceSignposts.signposter
        let signpostID = signposter.makeSignpostID()
        let gameStartInterval = signposter.beginInterval(
            "GameStart",
            id: signpostID,
            "difficulty=\(difficulty.rawValue)"
        )

        let task = Task.detached(priority: .userInitiated) {
            do {
                let puzzle = try await puzzleFactory(difficulty)
                try Task.checkCancellation()
                return NewGameWorkerOutcome.served(puzzle)
            } catch is CancellationError {
                return NewGameWorkerOutcome.cancelled
            } catch is PuzzleBankUnavailableError {
                return NewGameWorkerOutcome.unavailable
            } catch {
                return NewGameWorkerOutcome.failed
            }
        }
        newGameTask = task

        // worker 자체를 취소 handle로 보존하고, 별도 monitor는 완료 게시만 담당한다.
        Task { @MainActor [weak self] in
            let outcome = await task.value
            let result = self?.finishNewGamePreparation(
                outcome: outcome,
                token: token,
                difficulty: difficulty,
                mistakeLimit: mistakeLimit,
                errorMode: errorMode
            ) ?? "discarded"
            signposter.endInterval(
                "GameStart",
                gameStartInterval,
                "result=\(result, privacy: .public)"
            )
        }
    }

    func cancelNewGamePreparation() {
        newGameToken = nil
        newGameTask?.cancel()
        newGameTask = nil
        isPreparingNewGame = false
    }

    /// 테스트가 실제 worker뿐 아니라 MainActor 완료 게시까지 결정적으로 기다리는 경계다.
    /// 임의 sleep으로 monitor scheduling을 추측하지 않는다.
    func waitForNewGamePreparation() async {
        guard let task = newGameTask else { return }
        _ = await task.value
        while newGameToken != nil {
            await Task.yield()
        }
    }

    func clearPreparedGameDestination() {
        preparedGameState = nil
    }

    private func finishNewGamePreparation(
        outcome: NewGameWorkerOutcome,
        token: UUID,
        difficulty: Difficulty,
        mistakeLimit: Int?,
        errorMode: GameErrorMode
    ) -> String {
        guard newGameToken == token, let progressRepository else { return "cancelled" }

        let result: String
        switch outcome {
        case .served(let puzzle):
            let state = GameState(
                generatedPuzzle: puzzle,
                requestedDifficulty: difficulty,
                mistakeLimit: mistakeLimit,
                errorMode: errorMode
            )
            do {
                try progressRepository.replaceActiveProgress(with: state)
                restorableProgress = state
                preparedGameState = state
                isDifficultySheetPresented = false
                result = "ready"
            } catch {
                newGameErrorMessage = "새 게임을 저장하지 못했습니다."
                result = "failed"
            }
        case .unavailable:
            newGameErrorMessage = "잠시 후 다시 시도해 주세요. 새 퍼즐을 준비하고 있습니다."
            result = "unavailable"
        case .failed:
            newGameErrorMessage = "새 게임을 준비하지 못했습니다."
            result = "failed"
        case .cancelled:
            result = "cancelled"
        }

        isPreparingNewGame = false
        newGameTask = nil
        newGameToken = nil
        return result
    }
}
