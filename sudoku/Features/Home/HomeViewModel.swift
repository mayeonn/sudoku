// HomeViewModel.swift
// sudoku

import Observation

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
    private(set) var restorableProgress: GameState?
    private(set) var highestScore: Int?
    private(set) var progressLoadErrorMessage: String?
    private(set) var didFailHighestScore = false

    @ObservationIgnored private var progressRepository: (any GameProgressRepository)?
    @ObservationIgnored private var recordRepository: (any GameRecordRepository)?
    @ObservationIgnored private var userID: String?
    @ObservationIgnored private var legacyErrorMode: GameErrorMode = .immediate

    func start(
        progressRepository: any GameProgressRepository,
        recordRepository: any GameRecordRepository,
        userID: String?,
        legacyErrorMode: GameErrorMode
    ) {
        self.progressRepository = progressRepository
        self.recordRepository = recordRepository
        self.userID = userID
        self.legacyErrorMode = legacyErrorMode
        refresh()
    }

    func refresh() {
        guard let progressRepository, let recordRepository else { return }

        do {
            let restored = try progressRepository.loadProgresses(legacyErrorMode: legacyErrorMode)
            let finalizer = FinalizeTerminalGameUseCase(
                progressRepository: progressRepository,
                recordRepository: recordRepository
            )
            for state in restored.terminal {
                finalizer.execute(state: state, userID: userID)
            }
            restorableProgress = try progressRepository.loadProgresses(legacyErrorMode: legacyErrorMode).active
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
}
