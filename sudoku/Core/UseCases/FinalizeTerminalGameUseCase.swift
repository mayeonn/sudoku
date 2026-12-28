// FinalizeTerminalGameUseCase.swift
// sudoku

/// 완료·실패 상태의 영속화 정리를 한 경계에서 수행한다.
///
/// 완료 점수 계산과 기록 여부 갱신을 호출자가 선택하지 못하게 하는 것이 핵심이다.
/// 기록이나 진행 삭제가 실패하면 갱신된 터미널 상태를 다시 저장해 다음 진입에서
/// 같은 UseCase로 재시도할 수 있게 한다.
struct TerminalGameFinalizationResult {
    let state: GameState
    let requiresRetryBeforeExit: Bool
}

@MainActor
struct FinalizeTerminalGameUseCase {
    private let progressRepository: any GameProgressRepository
    private let recordRepository: any GameRecordRepository

    init(
        progressRepository: any GameProgressRepository,
        recordRepository: any GameRecordRepository
    ) {
        self.progressRepository = progressRepository
        self.recordRepository = recordRepository
    }

    /// 기존 호출자는 최신 상태만 사용한다. 결과 화면처럼 종료 전 내구화 여부가 필요한 호출자는
    /// `executeReportingStatus`를 사용한다.
    @discardableResult
    func execute(state: GameState, userID: String?) -> GameState {
        executeReportingStatus(state: state, userID: userID).state
    }

    /// - Returns: 완료 기록 여부가 반영된 최신 상태와, 화면을 닫기 전에 terminal checkpoint를
    ///   다시 시도해야 하는지 여부.
    func executeReportingStatus(
        state: GameState,
        userID: String?
    ) -> TerminalGameFinalizationResult {
        guard state.isCompleted || state.isFailed else {
            return TerminalGameFinalizationResult(state: state, requiresRetryBeforeExit: false)
        }

        var terminalState = state

        // 완료 기록이나 삭제보다 먼저 터미널 상태를 내구화한다. 이 저장이 실패한 채 외부 효과를
        // 진행하면 다음 실행에서 active 스냅샷만 복원되어 기록 재시도 지점을 잃을 수 있다.
        do {
            try progressRepository.saveProgress(terminalState)
        } catch {
            return TerminalGameFinalizationResult(
                state: terminalState,
                requiresRetryBeforeExit: true
            )
        }

        do {
            if terminalState.isCompleted, !terminalState.hasRecordedCompletion {
                guard
                    let record = CompletedGameRecord(
                        state: terminalState,
                        userID: userID,
                        score: ScoreCalculator.score(for: terminalState)
                    )
                else {
                    return TerminalGameFinalizationResult(
                        state: terminalState,
                        requiresRetryBeforeExit: false
                    )
                }
                try recordRepository.save(record)
                terminalState.hasRecordedCompletion = true
            }
            try progressRepository.deleteProgress(attemptID: terminalState.attemptID)
        } catch {
            // 기록 실패면 false인 체크포인트를 유지한다. 기록 후 삭제 실패면 true로 갱신해
            // 다음 재시도가 완료 기록을 건너뛰고 삭제부터 이어가게 한다. true 저장까지 실패해도
            // repository의 완료 기록 멱등 키가 다음 기록 시 중복 insert를 막는다.
            try? progressRepository.saveProgress(terminalState)
        }
        return TerminalGameFinalizationResult(
            state: terminalState,
            requiresRetryBeforeExit: false
        )
    }
}
