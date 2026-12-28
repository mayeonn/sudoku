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
    /// 이번 완료에서 축하할 상위 성취(없으면 nil). 완료 기록이 실제로 저장되는 경로에서만
    /// 정해지고, 실패·멱등 재시도·fetch 실패에서는 nil이다(없는 축하를 띄우지 않는다).
    /// 메모리 전용 신호이며 영속화하지 않는다.
    let celebration: Celebration?

    init(
        state: GameState,
        requiresRetryBeforeExit: Bool,
        celebration: Celebration? = nil
    ) {
        self.state = state
        self.requiresRetryBeforeExit = requiresRetryBeforeExit
        self.celebration = celebration
    }
}

@MainActor
struct FinalizeTerminalGameUseCase {
    private let progressStore: any LocalGameProgressStore
    private let recordStore: any LocalGameRecordStore

    init(
        progressStore: any LocalGameProgressStore,
        recordStore: any LocalGameRecordStore
    ) {
        self.progressStore = progressStore
        self.recordStore = recordStore
    }

    /// 기존 호출자는 최신 상태만 사용한다. 결과 화면처럼 종료 전 내구화 여부가 필요한 호출자는
    /// `executeReportingStatus`를 사용한다.
    @discardableResult
    func execute(state: GameState) -> GameState {
        executeReportingStatus(state: state).state
    }

    /// - Returns: 완료 기록 여부가 반영된 최신 상태와, 화면을 닫기 전에 terminal checkpoint를
    ///   다시 시도해야 하는지 여부.
    func executeReportingStatus(state: GameState) -> TerminalGameFinalizationResult {
        guard state.isCompleted || state.isFailed else {
            return TerminalGameFinalizationResult(state: state, requiresRetryBeforeExit: false)
        }

        var terminalState = state

        // 완료 기록이나 삭제보다 먼저 터미널 상태를 내구화한다. 이 저장이 실패한 채 외부 효과를
        // 진행하면 다음 실행에서 active 스냅샷만 복원되어 기록 재시도 지점을 잃을 수 있다.
        do {
            try progressStore.saveProgress(terminalState)
        } catch {
            return TerminalGameFinalizationResult(
                state: terminalState,
                requiresRetryBeforeExit: true
            )
        }

        var celebration: Celebration?
        do {
            if terminalState.isCompleted, !terminalState.hasRecordedCompletion {
                guard
                    let record = CompletedGameRecord(
                        state: terminalState,
                        score: ScoreCalculator.score(for: terminalState)
                    )
                else {
                    return TerminalGameFinalizationResult(
                        state: terminalState,
                        requiresRetryBeforeExit: false
                    )
                }
                // 축하 판정은 insert 직전의 기존 기록만 봐야 한다. 저장 뒤에 비교하면 방금 넣은
                // 기록이 포함돼 항상 "최고 이상"이 되고, 멱등 재시도에서도 뒤집힌다. 이 블록은
                // 실제로 저장이 일어나는 단 한 번만 실행되므로 여기서 계산한다.
                celebration = Self.celebration(for: record, recordStore: recordStore)
                try recordStore.save(record)
                terminalState.hasRecordedCompletion = true
            }
            try progressStore.deleteProgress(attemptID: terminalState.attemptID)
        } catch {
            // 기록 실패면 false인 체크포인트를 유지한다. 기록 후 삭제 실패면 true로 갱신해
            // 다음 재시도가 완료 기록을 건너뛰고 삭제부터 이어가게 한다. true 저장까지 실패해도
            // repository의 완료 기록 멱등 키가 다음 기록 시 중복 insert를 막는다.
            try? progressStore.saveProgress(terminalState)
        }
        return TerminalGameFinalizationResult(
            state: terminalState,
            requiresRetryBeforeExit: false,
            celebration: celebration
        )
    }

    /// 저장 전 같은 난이도의 기존 기록과 비교해 성립한 축하 중 가장 높은 하나를 고른다.
    /// 같은 난이도의 기록이 없으면 최고 점수로 본다. 기록 조회가 실패하면 축하를 띄우지 않도록 nil.
    private static func celebration(
        for record: CompletedGameRecord,
        recordStore: any LocalGameRecordStore
    ) -> Celebration? {
        guard let existing = try? recordStore.fetchAll() else { return nil }
        let sameDifficulty = existing.filter { $0.difficulty == record.difficulty }
        // 같은 난이도 첫 기록이면 비교 대상이 없으니 당연히 최고 점수다.
        guard !sameDifficulty.isEmpty else { return .bestScore }

        var candidates: [Celebration] = []
        if let bestScore = sameDifficulty.map(\.score).max(), record.score > bestScore {
            candidates.append(.bestScore)
        }
        if let bestTime = sameDifficulty.map(\.elapsedSeconds).min(),
            record.elapsedSeconds < bestTime
        {
            candidates.append(.bestTime)
        }
        return Celebration.highest(from: candidates)
    }
}
