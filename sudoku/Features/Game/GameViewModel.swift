// GameViewModel.swift
// sudoku
//
// Owns gameplay rules while keeping GameView's UI callback boundary intact.

import Foundation
import Observation
import os

@MainActor
@Observable
final class GameViewModel {
    struct RejectedPencilInput: Equatable {
        var indices: Set<Int> = []
        var tick: Int = 0
    }

    /// View가 플랫폼별 피드백으로 변환하는 메모리 전용 게임 이벤트.
    /// 도메인 상태·undo·snapshot에는 포함하지 않아 복원이나 되돌리기에서 재생되지 않는다.
    struct GameplayFeedbackEvent: Equatable {
        enum Kind: Equatable {
            case invalidAction
            /// 오답. `penalty`는 이번 오답으로 깎인 점수(양수). View가 경고 햅틱 + "−N" 팝업으로
            /// 소비한다. v1은 모든 판에서 오답을 즉시 판정한다.
            case incorrectEntry(penalty: Int)
            case mistakeLimitReached(penalty: Int)
            /// 정답 칸 확정으로 점수를 봉인했다. `points`는 이번 입력으로 더해진 칸점수 합.
            /// View가 "+N" 플로팅 팝업 + 성공 햅틱으로 소비한다.
            case scoreGain(points: Int)
        }

        var kind: Kind = .invalidAction
        var sequence = 0
    }

    /// 열려 있는 힌트 세션. 메모리 전용이며 저장하지 않는다.
    /// 시트를 닫으면 사라지고, 앱을 다시 켜면 힌트 시트는 열려 있지 않다
    /// (`hintsUsed`만 저장되므로 소모 여부는 유지된다).
    struct HintSession: Equatable {
        var resolution: HintResolution
        /// 세션 생성 시 항상 1페이지에서 시작한다. 잔여 무료 힌트가 0이면 재오픈 자체가
        /// canUseHint에서 막히므로 이전 페이지를 보존할 필요가 없다.
        var page: HintPage = .principle

        /// 근거 페이지를 갖는지. 전이와 버튼 표시가 이 값으로 갈린다.
        var hasEvidence: Bool { resolution.hasEvidence }

        /// "다음"을 누를 수 있는지(= 다음 페이지가 존재하는지).
        var canGoNext: Bool { page.next(hasEvidence: hasEvidence) != nil }

        /// "이전"을 누를 수 있는지.
        var canGoBack: Bool { page.previous(hasEvidence: hasEvidence) != nil }
    }

    private enum InputResult {
        case ignored, changed, rejected
    }

    private(set) var rejectedPencilInput = RejectedPencilInput()
    /// 게임 규칙이 발행하고 View가 햅틱 설정에 따라 소비하는 단일 피드백 채널.
    private(set) var gameplayFeedback = GameplayFeedbackEvent()
    /// 힌트를 열 수 없었음을 알리는 틱. 보드가 꽉 차 공개할 빈 칸조차 없을 때
    /// (`unavailable`) 증가한다. 이 경로는 힌트를 소모하지 않으므로 툴바 버튼이 계속
    /// 활성인데 시트도 강조도 없다. View는 이 틱으로 아이콘 애니메이션과 힌트가 차감되지
    /// 않았음을 알리는 중립 토스트를 함께 구동하고, 햅틱은 gameplayFeedback 채널로 발행한다.
    ///
    /// 경합 폐기(해석 중 플레이어 입력으로 결과를 버린 경우)에서는 울리지 않는다 —
    /// 그 경로는 플레이어 자신의 입력이 원인이고 그 입력이 이미 피드백을 주므로,
    /// 여기서 경고를 더하면 정상 입력이 거부된 것처럼 읽힌다.
    private(set) var hintUnavailableTick = 0
    /// 도메인 상태는 규칙·undo·영속화의 단일 원본이고 View가 직접 관찰하지 않는다.
    @ObservationIgnored private(set) var state: GameState {
        didSet { synchronizePresentation() }
    }
    private(set) var boardViewState = GameBoardViewState.empty
    private(set) var controlsViewState = GameControlsViewState.empty
    private(set) var headerViewState = GameHeaderViewState.empty
    /// 마지막으로 projection을 만든 입력. 같으면 다시 만들지 않는다.
    @ObservationIgnored private var boardInputs: GameBoardViewState.Inputs?
    @ObservationIgnored private var controlsInputs: GameControlsViewState.Inputs?
    private(set) var resultPresentation: GameResultPresentation?
    private(set) var terminalExitErrorMessage: String?
    /// 진행 중인 판의 마지막 명시적 저장(`saveProgress`)이 실패해 디스크의 진행이 화면보다 뒤처졌는지.
    /// 입력 중 보조 저장(stage)의 실패는 다음 명시적 저장이 덮으므로 이 값을 바꾸지 않는다.
    private(set) var hasUnsavedProgress = false
    /// 사용자가 게임을 닫으려 했지만 명시적 저장이 실패해 확인이 필요한지.
    private(set) var isExitSaveFailurePresented = false
    @ObservationIgnored private var requiresTerminalRetryBeforeExit = false
    /// 이번 완료가 난이도별 신기록을 세웠는지. finalize 트랜잭션에서만 정해지는 메모리 전용
    /// 신호로, GameState가 아니라 여기 머문다(복원·홈 복구 경로에서 재계산되면 의미가 깨진다).
    /// synchronizePresentation이 결과 projection에 실어 보낸다.
    @ObservationIgnored private var celebration: Celebration?
    private(set) var hintSession: HintSession? {
        didSet { synchronizePresentation() }
    }
    private(set) var isResolvingHint = false {
        didSet { synchronizePresentation() }
    }
    /// 가장 최근에 시작된 힌트 해석 Task. 화면 이탈 시 취소하기 위해 보관한다.
    @ObservationIgnored private(set) var hintTask: Task<Void, Never>?
    @ObservationIgnored private var undoStack: [BoardEdit] = [] {
        didSet { synchronizePresentation() }
    }
    private var isNewDrag = false
    private let progressStore: any LocalGameProgressStore
    private let recordStore: any LocalGameRecordStore
    private let numberHighlightEnabled: Bool
    private let clock: @Sendable () -> Date

    init(
        initialState: GameState,
        progressStore: any LocalGameProgressStore,
        recordStore: any LocalGameRecordStore,
        numberHighlightEnabled: Bool = true,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        state = Self.normalizedInitialState(initialState)
        self.progressStore = progressStore
        self.recordStore = recordStore
        self.numberHighlightEnabled = numberHighlightEnabled
        self.clock = clock
        synchronizePresentation()
    }

    var values: [Int?] { boardViewState.values }
    var isGiven: [Bool] { boardViewState.isGiven }
    var pencilMarks: [Set<Int>] { boardViewState.pencilMarks }
    var inputMode: InputMode { controlsViewState.inputMode }
    var fixedMode: FixedNumberMode { controlsViewState.fixedMode }
    /// 힌트 시트가 열려 있는 동안에는 undo도 막는다. 시트가 지목한 보드가 바뀌면
    /// 설명과 강조가 어긋나기 때문이다.
    var canUndo: Bool { controlsViewState.canUndo }
    var mistakeCount: Int { headerViewState.mistakeCount }
    var mistakeLimit: Int? { headerViewState.mistakeLimit }
    /// 툴바 배지에 표시할 **남은** 무료 힌트 수.
    /// GameToolbarView의 시그니처(`hintCount`)와 tool_hint 식별자를 유지하려고 이름을 그대로 둔다.
    var hintCount: Int { controlsViewState.hintCount }
    var elapsedTimeText: String { headerViewState.elapsedTimeText }
    /// 헤더와 완료 기록이 같은 점수 정책을 사용한다. 진행 중에는 현재 시간·오답 수에 따라
    /// 파생하고, 아직 퍼즐이 준비되지 않았을 때만 0을 표시한다.
    var score: Int { headerViewState.score }

    /// 숫자패드에 표시할 "남은 개수". **보드에 놓인 개수** 기준이다(정답 여부를 보지 않는다).
    ///
    /// 정답 기준으로 바꾸지 않는 이유: 오답을 놓았을 때 이 숫자가 줄지 않으면 플레이어는
    /// 즉시 "그 입력이 틀렸다"를 알게 된다. 오답 표시는 오답 칸 강조와 오답 피드백이 단독으로
    /// 소유하며, 남은 개수가 그 신호를 중복하거나 앞지르지 않게 한다.
    ///
    /// **입력 가능 여부는 이 값으로 판단하지 않는다** — `completedNumbers`가 그 책임을 갖는다.
    /// 두 개념을 한 값에서 파생시켰던 것이 버그의 원인이었다(오답 2개로 표시 개수가 0이 되어
    /// 정답 칸이 비었는데도 입력이 막혔다).
    var remainingCounts: [Int: Int] { controlsViewState.remainingCounts }

    /// 더 입력할 곳이 없는 숫자 집합. 숫자패드가 이 숫자만 비활성화한다.
    ///
    /// 기준은 **정답 칸이 모두 채워졌는지**이며 `isNumberCompleted`와 같은 정의를 쓴다.
    /// 놓인 개수로 판단하면 오답이 섞였을 때 정답 칸이 남아 있는데도 입력이 막히고,
    /// 그 칸을 채울 방법이 사라진다(오답을 지워야 풀리는데 어느 칸이 오답인지 모른다).
    /// 정답 칸 하나를 지우면 이 집합에서 자동으로 빠지므로 별도 상태가 필요하지 않다.
    var completedNumbers: Set<Int> { controlsViewState.completedNumbers }

    var pencilMarkHighlight: PencilMarkHighlight? { boardViewState.pencilMarkHighlight }

    var renderStates: [CellRenderState] { boardViewState.renderStates }

    var hintCandidatePreview: [Int: HintCandidatePreview] { boardViewState.hintCandidatePreview }

    func handleDisappear() {
        hintTask?.cancel()
        hintTask = nil
        isResolvingHint = false
        // 열려 있는 힌트 세션은 유지한다. SwiftUI의 일시적 onDisappear가 시트를 닫거나
        // 이미 소모한 힌트를 무효화하지 않게 하고, 실제 화면 종료 시에는 ViewModel과 함께 사라진다.
        pauseTimerAndSave()
    }

    func handleTap(index: Int) {
        let interval = SudokuPerformanceSignposts.inputSignposter.beginInterval(
            "CellReleaseToSelection",
            "index=\(index)"
        )
        defer {
            SudokuPerformanceSignposts.inputSignposter.endInterval(
                "CellReleaseToSelection",
                interval
            )
        }
        guard isUsableIndex(index), canAcceptInteraction else { return }
        var state = state
        // 선택만 바뀌는 일반 탭은 undo 대상이 아니므로 81칸 BoardEdit을 만들지 않는다.
        // 고정 입력은 같은 제스처에서 보드가 바뀔 수 있어 선택 변경 전 edit이 필요하다.
        let preActionEdit = state.fixedMode.fixedNumber.map { _ in BoardEdit(state: state) }
        state.selectedIndices = GameInputGeometry.updatedSelection(
            current: state.selectedIndices, action: .tap, index: index)
        if let fixed = state.fixedMode.fixedNumber {
            // Intended tradeoff: when a fixed-mode pencil input is fully rejected we restore the
            // pre-action board edit, which also rolls back the selection change made just above. So a
            // blocked cell is not left highlighted. If a future requirement wants "selection stays,
            // only the value input is blocked", revisit this rollback.
            // 롤백 대상이 BoardEdit이므로 누적값(오답 수·경과 시간·힌트 소모)은 되돌아가지 않는다.
            switch input(
                number: fixed,
                at: [index],
                undoEdit: preActionEdit,
                startingFrom: state
            ) {
            case .rejected:
                if let preActionEdit {
                    rollBack(to: preActionEdit)
                }
            case .ignored:
                self.state = state
            case .changed:
                break
            }
        } else {
            state.highlightedNumber = state.values[index]
            self.state = state
        }
    }

    func handleDragBegin() {
        guard canAcceptInteraction else { return }
        isNewDrag = true
    }

    func handleDragSelect(index: Int) {
        guard isUsableIndex(index), canAcceptInteraction else { return }
        var state = state
        let preActionEdit = state.fixedMode.fixedNumber.map { _ in BoardEdit(state: state) }
        let action: GameInputGeometry.SelectionAction = isNewDrag ? .dragBegin : .dragMove
        isNewDrag = false
        state.selectedIndices = GameInputGeometry.updatedSelection(
            current: state.selectedIndices, action: action, index: index)
        if let fixed = state.fixedMode.fixedNumber {
            switch input(
                number: fixed,
                at: [index],
                undoEdit: preActionEdit,
                startingFrom: state
            ) {
            case .rejected:
                if let preActionEdit {
                    rollBack(to: preActionEdit)
                }
            case .ignored:
                self.state = state
            case .changed:
                break
            }
        } else {
            state.highlightedNumber = nil
            self.state = state
        }
    }

    func handleNumberTap(number: Int) {
        let interval = SudokuPerformanceSignposts.inputSignposter.beginInterval(
            "NumberReleaseToBoard",
            "number=\(number)"
        )
        defer {
            SudokuPerformanceSignposts.inputSignposter.endInterval(
                "NumberReleaseToBoard",
                interval
            )
        }
        guard isUsableNumber(number), canAcceptInteraction else { return }
        var state = state
        // 선택이 없으면 숫자 강조/고정 모드 전이뿐이고 undo 항목이 생기지 않는다.
        // 실제 입력 직전에만 이전 보드 상태를 복사한다.
        let preActionEdit = state.selectedIndices.isEmpty ? nil : BoardEdit(state: state)
        // The fixed-mode transition (`afterTap`) and highlight are mode changes independent of the
        // value/candidate input. A fully rejected pencil input must not resurrect the fixed mode the
        // user just dismissed, so these transitions are kept even on `.rejected`. Since `input()`
        // returns `.rejected` without mutating `state`, there is nothing else to roll back here.
        state.fixedMode = state.fixedMode.afterTap(number: number)
        state.highlightedNumber = number
        let selectedIndices = state.selectedIndices
        if selectedIndices.isEmpty {
            self.state = state
        } else {
            switch input(
                number: number,
                at: selectedIndices,
                undoEdit: preActionEdit,
                startingFrom: state
            ) {
            case .changed:
                break
            case .ignored, .rejected:
                // 입력이 거부돼도 이 제스처의 모드·강조 전이는 유지한다.
                self.state = state
            }
        }
    }

    func handleNumberLongPress(number: Int) {
        let interval = SudokuPerformanceSignposts.inputSignposter.beginInterval(
            "LongPressThresholdToPinned",
            "number=\(number)"
        )
        defer {
            SudokuPerformanceSignposts.inputSignposter.endInterval(
                "LongPressThresholdToPinned",
                interval
            )
        }
        guard isUsableNumber(number), canAcceptInteraction else { return }
        var state = state
        state.fixedMode = state.fixedMode.afterLongPress(number: number)
        state.highlightedNumber = number
        state.selectedIndices = []
        self.state = state
        stageProgress()
    }

    func handleUndo() {
        // BoardEdit.apply는 실패할 수 없으므로(옵셔널 반환이 없다) "검증 실패로 undo가 조용히
        // 무동작"이 되는 경로가 없다. 되돌리는 값은 보드/선택/모드뿐이고, 오답 수·경과 시간·
        // 힌트 소모 같은 판 단위 누적값은 BoardEdit에 존재하지 않아 그대로 유지된다.
        guard canPerformUndo, let edit = undoStack.popLast() else { return }
        rollBack(to: edit)
        stageProgress()
    }

    /// BoardEdit을 현재 상태에 덮어써 되돌린다. 입력 경로에는 `state` 전체 교체가 없다.
    private func rollBack(to edit: BoardEdit) {
        var state = state
        edit.apply(to: &state)
        self.state = state
    }

    func handleErase() {
        guard canAcceptInteraction else { return }
        var state = state
        let targets = state.selectedIndices.filter {
            !state.isGiven[$0] && (state.values[$0] != nil || !state.pencilMarks[$0].isEmpty)
        }
        guard !targets.isEmpty else { return }
        pushUndoEdit()
        for index in targets {
            state.values[index] = nil
            state.pencilMarks[index] = []
            // 정답 칸을 지우면 봉인 점수도 함께 사라진다(cellScores 불변식 유지). 판 점수가
            // 그만큼 줄어든다. 재입력하면 그 시점 경과초로 다시 봉인되므로 파밍 이득이 없다.
            state.cellScores[index] = nil
        }
        state.errorIndices = Self.recalculatedErrors(for: state)
        self.state = state
        stageProgress()
    }

    func handleTogglePencil() {
        guard canAcceptInteraction else { return }
        var state = state
        state.inputMode = state.inputMode.toggled()
        self.state = state
        stageProgress()
    }

    // MARK: - 힌트 (5단계)

    /// 힌트를 열 수 있는지. **유일한 게이트**다.
    /// 시트 오픈 경로를 툴바 → requestHint() 하나로 유지해 게이트 우회를 막는다.
    var canUseHint: Bool { controlsViewState.canUseHint }

    /// 힌트 요청. 솔버는 nonisolated 동기 API이므로 Solver.swift의 규약대로 Task.detached로 감싼다.
    /// 연속 탭은 `isResolvingHint`(해석 중)와 `hintSession != nil`(시트 열림)이 함께 막는다.
    ///
    /// `hintTask`는 `HintEngine.resolve`를 직접 실행하는 worker handle이며 화면 이탈 시 취소한다.
    func requestHint() {
        guard canRequestHint else { return }
        isResolvingHint = true
        // 해석 시점의 보드를 값으로 캡처한다. 결과가 돌아왔을 때 보드가 달라졌으면 폐기한다.
        let values = state.values
        let isGiven = state.isGiven
        let solution = state.solutionBoard
        let appliedSteps = state.appliedHintSteps
        hintTask = Task.detached(priority: .userInitiated) { [weak self] in
            let outcome: Result<HintResolution, Error>
            do {
                outcome = .success(
                    try HintEngine.resolve(
                        values: values,
                        isGiven: isGiven,
                        solution: solution,
                        appliedSteps: appliedSteps
                    ))
            } catch {
                outcome = .failure(error)
            }
            switch outcome {
            case .success(let resolution):
                await self?.finishHintResolution(
                    resolution,
                    requestedValues: values,
                    requestedAppliedSteps: appliedSteps
                )
            case .failure:
                break
            }
        }
    }

    /// 힌트 시트를 닫는다. 멱등이므로 SwiftUI 바인딩 setter와 onDismiss가 함께 호출해도 무해하다.
    func dismissHint() {
        guard hintSession != nil else { return }
        hintSession = nil
        state.hintHighlight = .empty
        stageProgress()
    }

    /// 다음 페이지로. 전이 **규칙**은 `HintPage`가 소유하고 여기서는 상태만 옮긴다.
    /// 마지막 페이지에서는 아무 일도 하지 않는다.
    func handleHintNext() {
        guard let session = hintSession,
            let next = session.page.next(hasEvidence: session.hasEvidence)
        else { return }
        hintSession?.page = next
    }

    /// 이전 페이지로. 첫 페이지에서는 아무 일도 하지 않는다.
    func handleHintBack() {
        guard let session = hintSession,
            let previous = session.page.previous(hasEvidence: session.hasEvidence)
        else { return }
        hintSession?.page = previous
    }

    /// "적용" 버튼을 누를 수 있는지.
    /// 후보 제거 기법도 항상 적용 가능하다. 메모가 비어 있으면 적용 시 그 칸의 유효 후보를
    /// 먼저 채우고 제거한다. 제거 대상 칸은 정의상 제거 값이 후보이므로 조건 없이 true다.
    var canApplyHint: Bool {
        guard let session = hintSession, isPlayable else { return false }
        switch session.resolution {
        case .logical:
            return true
        case .reveal:
            return true
        case .unavailable:
            return false
        }
    }

    /// 활성 힌트 세션의 후보 제거 미리보기(메모 유무와 무관하게 제거 대상 칸을 보드에 표시).
    /// 세션이 없거나 후보 제거 기법이 아니면 빈 맵이다. `synchronizePresentation`이 이를
    /// `boardViewState`에 투영하고, 뷰는 `boardViewState.hintCandidatePreview`를 읽는다.
    private var sessionCandidatePreview: [Int: HintCandidatePreview] {
        hintSession?.resolution.candidatePreview ?? [:]
    }

    /// "적용". 기법 종류에 따라 하는 일이 다르다.
    /// - 값을 채우는 기법(Naked/Hidden Single)과 정답 공개: 해당 칸에 확정 숫자를 입력한다.
    /// - 후보 제거 기법: 메모가 비어 있는 대상 칸은 현재 유효 후보를 먼저 채우고, 모든 대상
    ///   칸에서 지정 후보를 제거한다. 동시에 논리 단계 원장(`appliedHintSteps`)에 기법과
    ///   근거까지 기록해 다음 힌트가 반복되지 않고 선행 논리를 설명하게 한다. 메모 채움·
    ///   제거·논리 기록은 하나의 BoardEdit로 되돌린다.
    /// 두 적용 경로 모두 실제로 상태가 바뀌었을 때만 시트를 닫는다.
    func handleHintApply() {
        guard let session = hintSession, canApplyHint else { return }
        let applied: Bool
        switch session.resolution {
        case .logical(let step):
            if step.isPlacement {
                applied = applyHintPlacements(step.placements)
            } else {
                applied = applyHintEliminations(step)
            }
        case .reveal(let reveal):
            applied = applyHintPlacements([HintPlacement(index: reveal.index, value: reveal.value)])
        case .unavailable:
            applied = false
        }
        guard applied else { return }
        dismissHint()
    }

    /// 해석 결과를 세션으로 승격한다. **힌트 소모는 이 함수의 마지막 단계에서만 일어난다.**
    ///
    /// 폐기(미소모) 조건:
    /// - Task 취소: 화면 이탈·새 퍼즐 생성(`handleDisappear`).
    /// - 세션이 이미 있음: 중복 결과.
    /// - 판이 끝남(완료·실패) 또는 아직 준비 안 됨.
    /// - 요청 시점 보드와 현재 보드가 다름: 해석 중 플레이어 입력·undo가 있었다.
    /// - `unavailable`: 공개할 빈 칸조차 없어 보여줄 것이 없다.
    private func finishHintResolution(
        _ resolution: HintResolution,
        requestedValues: [Int?],
        requestedAppliedSteps: [AppliedHintStep]
    ) {
        // 취소된 요청은 isResolvingHint를 건드리지 않는다. 취소 지점(handleDisappear)이
        // 이미 false로 내렸고, 그 뒤 새로 시작된 요청의 플래그를 여기서 지우면 안 된다.
        guard !Task.isCancelled else { return }
        isResolvingHint = false
        guard isPlayable, hintSession == nil else { return }
        var state = state
        // 해석 중 보드가 바뀌면(플레이어 입력·undo) 결과를 폐기하고 힌트를 소모하지 않는다.
        guard state.values == requestedValues,
            state.appliedHintSteps == requestedAppliedSteps
        else { return }
        // 공개할 빈 칸조차 없으면 보여줄 것이 없으므로 소모하지 않는다.
        // 아이콘·중립 토스트·햅틱을 구동하도록 틱과 의미 피드백을 발행한다.
        guard resolution != .unavailable else {
            hintUnavailableTick += 1
            emitGameplayFeedback(.invalidAction)
            return
        }

        state.hintsUsed += 1
        state.hintHighlight = resolution.hintHighlight
        // 선택만 비운다. highlightedNumber는 유지한다 —
        // CellRenderState 우선순위에서 hintTarget(4) > hintEvidence(3) > sameNumber(2)이므로
        // 대상도 근거도 강조가 덮이지 않고,
        // 힌트를 닫은 뒤 플레이어의 숫자 강조 문맥이 그대로 남는다.
        // 오답 셀이 힌트 대상이면 error(5)가 계속 우선한다(3단계에서 확정한 우선순위).
        state.selectedIndices = []
        self.state = state
        // 힌트는 시트가 열리는 순간 소모한다. 페이지를 끝까지 보지 않아도 정답 위치 강조가
        // 이미 노출되므로 "적용 시점 소모"는 무료 힌트를 무제한으로 만드는 것과 같다.
        hintSession = HintSession(resolution: resolution)
        stageProgress()
    }

    /// - Returns: 한 칸이라도 실제로 채워졌는지.
    ///
    /// 현재 엔진은 빈 칸만 배치하고 아래에서 mode를 `.normal`로 강제하므로 `input()`이
    /// `.ignored`/`.rejected`를 반환하는 경로는 없다. 그래도 결과를 버리지 않는 이유는
    /// elimination 경로와 대칭을 맞추기 위해서다 — 한쪽만 실패를 감지하면, 엔진이 이미
    /// 값이 있는 칸을 지목하게 바뀌는 날 이 경로만 조용한 실패(보드 그대로 + 시트 닫힘 +
    /// 힌트 소모)가 된다.
    private func applyHintPlacements(_ placements: [HintPlacement]) -> Bool {
        // 여러 칸이 오는 기법이 생기면 칸마다 undo 항목이 하나씩 쌓인다(의도된 동작).
        // 연필 모드로 켜져 있어도 힌트 적용은 확정 숫자 입력이므로 mode를 .normal로 강제한다.
        var didChange = false
        for placement in placements {
            if input(number: placement.value, at: [placement.index], mode: .normal) == .changed {
                didChange = true
            }
        }
        return didChange
    }

    /// 후보 제거 적용(5-2 개정 + 엔진 누적).
    /// - 메모가 **있는** 칸: 기존대로 지정 후보만 지운다.
    /// - 메모가 **비어 있는** 칸: 그 칸의 유효 후보 전체를 먼저 메모로 채운 뒤 지정 후보를 지운다.
    ///   유효 후보는 보드 값만으로 결정되는 객관적 사실이므로 플레이어 추론을 대신하는 것이 아니다.
    /// - 메모에 지울 숫자가 **없어도** 엔진 누적 상태에는 기록한다. 솔버는 메모를 보지 않으므로
    ///   여기 쓰지 않으면 Apply가 무동작이고 다음 힌트가 같은 기법을 다시 소모한다.
    /// 채움 + 제거 + 엔진 기록을 **한 BoardEdit**로 묶어 undo 한 번에 되돌아가게 한다.
    /// - Returns: 메모 또는 엔진 누적이 한 칸이라도 실제로 바뀌었는지.
    private func applyHintEliminations(_ step: HintStep) -> Bool {
        var updated = state
        var didChange = false
        for elimination in step.eliminations {
            let index = elimination.index
            // 메모가 비어 있으면 유효 후보 전체를 먼저 깐다(제거 대상도 이 안에 포함돼 있다).
            if updated.pencilMarks[index].isEmpty, !elimination.cellCandidates.isEmpty {
                updated.pencilMarks[index] = Set(elimination.cellCandidates)
                didChange = true
            }
            for value in elimination.values where updated.pencilMarks[index].contains(value) {
                updated.pencilMarks[index].remove(value)
                didChange = true
            }
        }
        let appliedStep = AppliedHintStep(step: step)
        if !appliedStep.eliminations.isEmpty {
            updated.appliedHintSteps.append(appliedStep)
            didChange = true
        }
        // 이미 같은 제거가 엔진에 있고 메모에도 지울 게 없는 극단적 경우에만 변화가 없다.
        guard didChange else { return false }
        pushUndoEdit()
        state = updated
        // 저장은 하지 않는다. 이 함수의 유일한 호출자(handleHintApply)가 바로 뒤에
        // dismissHint()를 호출하고, dismissHint()가 세션 정리·강조 비움·stage를
        // 한 지점에서 수행한다. 여기서 따로 stage하면 같은 snapshot을 연속 2회 만든다.
        return true
    }

    func tick() {
        guard !state.isCompleted, !state.isFailed else { return }
        var state = state
        state.elapsedSeconds += 1
        self.state = state
        if state.elapsedSeconds.isMultiple(of: 10) {
            // 명시적 저장이 실패한 상태면 10초마다 명시적 저장을 다시 시도한다. 입력 경로에서는
            // 재시도하지 않아 저장 실패가 Long Press 판정 지연으로 번지지 않게 한다.
            if hasUnsavedProgress {
                saveProgress()
            } else {
                stageProgress()
            }
        }
    }

    /// scene이 background·inactive로 전환될 때의 명시적 저장. 이 시점에는 안내를 띄울 수 없으므로
    /// 실패는 `hasUnsavedProgress`로 남기고 다시 활성화될 때 재시도한다.
    func pauseTimerAndSave() {
        saveProgress()
    }

    /// scene이 다시 active가 되면 이전 명시적 저장 실패를 재시도한다. 여전히 실패하면 화면에 안내가 남는다.
    func handleSceneActivated() {
        guard hasUnsavedProgress else { return }
        saveProgress()
    }

    /// 사용자가 게임 닫기를 요청했다. 진행 중인 판은 닫기 전에 명시적으로 저장하고, 실패하면 확인을
    /// 요청한다. 종료된 판은 terminal checkpoint와 홈 복구 경로가 내구성을 소유하므로 바로 닫는다.
    /// - Returns: 지금 닫아도 되면 true.
    func prepareForUserExit() -> Bool {
        guard isPlayable else { return true }
        if saveProgress() {
            isExitSaveFailurePresented = false
            return true
        }
        isExitSaveFailurePresented = true
        return false
    }

    /// 저장 실패 확인을 닫는다. "저장하지 않고 닫기"를 고른 경우에도 마지막 성공 저장 지점은 남는다.
    func dismissExitSaveFailure() {
        isExitSaveFailurePresented = false
    }

    /// 결과 화면을 닫기 전에 최초 terminal checkpoint 실패만 한 번 더 시도한다.
    /// checkpoint가 이미 저장된 기록/삭제 실패는 홈 복구 경로가 이어서 처리할 수 있다.
    func prepareForResultExit() -> Bool {
        guard resultPresentation != nil else { return true }
        terminalExitErrorMessage = nil
        guard requiresTerminalRetryBeforeExit else { return true }

        finalizeTerminalGameIfNeeded()
        guard requiresTerminalRetryBeforeExit else { return true }

        terminalExitErrorMessage = String(localized: "game.result.saveError")
        return false
    }

    /// 판이 완료·실패하지 않았는지.
    private var isPlayable: Bool {
        !state.isCompleted && !state.isFailed
    }

    /// 그리드·숫자패드·툴바 입력을 받을 수 있는지.
    /// 힌트 시트가 열려 있는 동안에는 보드를 바꿀 수 없다 — 시트의 설명과 강조가
    /// 지목한 보드가 그대로 유지돼야 하기 때문이다.
    private var canAcceptInteraction: Bool {
        isPlayable && hintSession == nil
    }

    /// 액션 게이트는 presentation 값을 역참조하지 않는다. 도메인·메모리 상태에서 직접 판정하고,
    /// 같은 결과를 projection에 전달해 View 표시와 실제 동작이 하나의 정책을 공유한다.
    private var canPerformUndo: Bool {
        isPlayable && !undoStack.isEmpty && hintSession == nil
    }

    private var canRequestHint: Bool {
        canAcceptInteraction && !isResolvingHint && state.remainingFreeHints > 0
    }

    /// 한 번의 값/후보 입력.
    /// - Parameters:
    ///   - undoEdit: 이 입력이 되돌려야 할 시점의 BoardEdit. nil이면 현재 상태를 쌓는다.
    ///     탭/드래그처럼 선택 변경이 입력보다 먼저 일어나는 경로가 "선택 변경 전"을 넘긴다.
    ///   - mode: 입력 모드 강제. nil이면 플레이어의 현재 모드(state.inputMode)를 따른다.
    ///     힌트 적용은 연필 모드 여부와 무관하게 확정 숫자를 넣어야 하므로 .normal을 넘긴다.
    ///   - startingFrom: 선택·고정 모드처럼 같은 사용자 액션에서 먼저 정한 상태. 이를 넘기면
    ///     중간 상태를 게시하지 않고 실제 입력까지 합친 최종 `GameState`를 한 번만 게시한다.
    private func input(
        number: Int,
        at indices: Set<Int>,
        undoEdit: BoardEdit? = nil,
        mode: InputMode? = nil,
        startingFrom preparedState: GameState? = nil
    ) -> InputResult {
        var state = preparedState ?? self.state
        guard !state.isCompleted, !state.isFailed else {
            return .ignored
        }
        let targets = indices.filter { isUsableIndex($0) && !state.isGiven[$0] }
        guard !targets.isEmpty else { return .ignored }
        let effectiveMode = mode ?? state.inputMode
        var feedbackKind: GameplayFeedbackEvent.Kind?

        if effectiveMode.isPencil {
            let editable = targets.filter { state.values[$0] == nil }
            guard !editable.isEmpty else { return .ignored }
            // Blocking is derived purely from values already placed on the board, per index,
            // before any mutation. Toggling off an existing mark is never blocked.
            // Intended behavior: two peer empty cells selected in one drag can both receive the
            // same candidate, because neither has a placed value to block the other. This follows
            // the "only placed values block" policy and is not a bug.
            let blocked = Set(
                editable.filter { index in
                    !state.pencilMarks[index].contains(number)
                        && Board.peers(row: index / 9, column: index % 9).contains {
                            state.values[$0] == number
                        }
                })
            if !blocked.isEmpty {
                rejectedPencilInput = RejectedPencilInput(
                    indices: blocked,
                    tick: rejectedPencilInput.tick + 1
                )
                emitGameplayFeedback(.invalidAction)
            }
            let changing = editable.subtracting(blocked)
            guard !changing.isEmpty else { return .rejected }
            pushUndoEdit(undoEdit)
            for index in changing {
                if state.pencilMarks[index].contains(number) {
                    state.pencilMarks[index].remove(number)
                } else {
                    state.pencilMarks[index].insert(number)
                }
            }
        } else {
            let mistakeCountBeforeInput = state.mistakeCount
            // 정답과 일치한 사용자 입력 칸은 확정 상태다. 일반 숫자 입력으로는 덮어쓰지 않고,
            // 지우기로 nil이 된 뒤에만 다시 입력 대상으로 돌아온다.
            let replaceable = targets.filter { state.values[$0] != state.solutionBoard[$0] }
            let changing = replaceable.filter {
                state.values[$0] != number || !state.pencilMarks[$0].isEmpty
            }
            guard !changing.isEmpty else { return .ignored }
            pushUndoEdit(undoEdit)
            var sealedPoints = 0
            for index in changing {
                let oldValue = state.values[index]
                state.values[index] = number
                state.pencilMarks[index] = []
                state.appliedHintSteps = state.appliedHintSteps.compactMap {
                    $0.removingEliminations(at: index)
                }
                removePencilMark(number, fromPeersOf: index, in: &state)
                if state.solutionBoard[index] == number {
                    // 정답으로 **처음** 확정된 칸. 이 순간의 경과초로 칸점수를 봉인한다.
                    // cellScores 불변식(cellScores[i] != nil ⟺ 정답 확정 && !given)을 유지하는
                    // 유일한 쓰기 지점이다. 봉인은 한 번만 — replaceable 필터가 정답 칸 덮어쓰기를
                    // 막으므로 같은 칸이 다시 이 분기에 들어오지 않는다.
                    if state.cellScores[index] == nil {
                        let points = ScoreCalculator.cellScore(
                            elapsedSeconds: state.elapsedSeconds,
                            difficulty: state.difficulty
                        )
                        state.cellScores[index] = points
                        sealedPoints += points
                    }
                } else if oldValue != number {
                    state.mistakeCount += 1
                    if let limit = state.mistakeLimit, state.mistakeCount >= limit {
                        state.mistakeCount = limit
                        state.isFailed = true
                        break
                    }
                }
            }
            // 피드백 우선순위: 실패 > 오답 > 득점. 한 입력에서 득점과 오답이 동시에 나면
            // (드래그 다중 선택) 더 중요한 오답 신호를 낸다. 득점 팝업은 오답이 없을 때만.
            if state.mistakeCount > mistakeCountBeforeInput {
                let addedMistakes = state.mistakeCount - mistakeCountBeforeInput
                let penalty = addedMistakes * ScoreCalculator.mistakePenalty(for: state.difficulty)
                feedbackKind =
                    state.isFailed
                    ? .mistakeLimitReached(penalty: penalty)
                    : .incorrectEntry(penalty: penalty)
            } else if sealedPoints > 0 {
                feedbackKind = .scoreGain(points: sealedPoints)
            }
            state.errorIndices = Self.recalculatedErrors(for: state)
            if !state.isFailed, isCompleted(state) {
                state.markCompleted(at: clock())
            } else if !state.isFailed, state.fixedMode.fixedNumber == number, isNumberCompleted(number, in: state) {
                advanceFixedMode(after: number, in: &state)
            } else if !state.isFailed, state.fixedMode.fixedNumber == number {
                state.highlightedNumber = number
            }
        }

        self.state = state
        if let feedbackKind {
            emitGameplayFeedback(feedbackKind)
        }
        persistAfterMutation()
        return .changed
    }

    private func emitGameplayFeedback(_ kind: GameplayFeedbackEvent.Kind) {
        gameplayFeedback = GameplayFeedbackEvent(
            kind: kind,
            sequence: gameplayFeedback.sequence &+ 1
        )
    }

    private func removePencilMark(_ number: Int, fromPeersOf index: Int, in state: inout GameState) {
        let (row, column) = (index / 9, index % 9)
        for peer in Board.peers(row: row, column: column) {
            state.pencilMarks[peer].remove(number)
        }
    }

    private static func recalculatedErrors(for state: GameState) -> Set<Int> {
        Set(
            (0..<81).filter {
                guard let value = state.values[$0] else { return false }
                return !state.isGiven[$0] && value != state.solutionBoard[$0]
            })
    }

    private func isCompleted(_ state: GameState) -> Bool {
        (0..<81).allSatisfy { state.values[$0] == state.solutionBoard[$0] }
    }

    /// 그 숫자의 정답 칸이 모두 채워졌는지. **"완성"의 단일 정의다.**
    /// 고정 모드 자동 전환(`advanceFixedMode`)과 숫자패드 비활성화(`completedNumbers`)가
    /// 이 함수를 공유한다 — 두 곳이 각자 정의를 갖고 있던 것이 버그의 원인이었다.
    private func isNumberCompleted(_ number: Int, in state: GameState) -> Bool {
        (0..<81).filter { state.solutionBoard[$0] == number }.allSatisfy {
            state.values[$0] == number
        }
    }

    /// 고정 숫자를 다 쓰면 다음 미완성 숫자로 넘긴다.
    /// 현재 숫자 +1부터 9까지 순환(9→1)하며 `isNumberCompleted`가 false인 첫 후보를 고른다.
    /// 전부 완성이면 아무것도 바꾸지 않는다(판이 곧 완료되므로 모드 전이가 무의미하다).
    ///
    /// **선택 포커스를 비운다.** 고정 모드로 칸을 탭하면 `handleTap`이 그 칸을 선택 상태로
    /// 남기므로, 비우지 않으면 마지막으로 입력한 칸이 `.selected`(우선순위 5)로 계속 강조된다.
    /// 그 강조는 이미 끝난 숫자를 가리켜 새로 고정된 숫자와 어긋난다.
    /// `handleNumberLongPress`가 고정 모드 진입·전환에서 하는 처리와 같은 규칙이다 —
    /// 고정 숫자가 바뀌는 경로는 모두 선택 포커스를 버린다.
    private func advanceFixedMode(after number: Int, in state: inout GameState) {
        for offset in 1...9 {
            let candidate = ((number + offset - 1) % 9) + 1
            if !isNumberCompleted(candidate, in: state) {
                state.fixedMode = .active(number: candidate)
                state.highlightedNumber = candidate
                state.selectedIndices = []
                return
            }
        }
    }

    /// undo 스택에 되돌림 항목을 쌓는다.
    /// edit가 nil이면 지금 상태를, 있으면 호출자가 캡처한 시점의 상태를 쌓는다.
    private func pushUndoEdit(_ edit: BoardEdit? = nil) {
        if let edit {
            undoStack.append(edit)
            return
        }
        guard !state.isCompleted, !state.isFailed else { return }
        undoStack.append(BoardEdit(state: state))
    }

    private func persistAfterMutation() {
        if state.isCompleted {
            recordCompletionIfNeeded()
        } else if state.isFailed {
            deleteTerminalProgressIfNeeded()
        } else {
            stageProgress()
        }
    }

    /// 입력 콜백은 로컬 store의 stage 경로만 사용한다. 구현체는 빠른 입력을 합치고 비싼 작업이
    /// 메인 run loop와 경쟁해 Long Press의 0.3초 판정을 늦추지 않게 한다. 명시적 내구화는 scene
    /// 전환·화면 이탈과 최초/종료 저장 경계에서 `saveProgress`로 수행한다.
    private func stageProgress() {
        guard !state.isCompleted, !state.isFailed else { return }
        try? progressStore.stageProgress(state)
    }

    /// 진행 중인 판의 명시적 내구화. 실패를 버리지 않고 `hasUnsavedProgress`로 남겨 재시도·안내
    /// 경로가 관찰하게 한다.
    /// - Returns: 저장했거나 저장할 진행이 없으면(종료된 판) true.
    @discardableResult
    private func saveProgress() -> Bool {
        guard !state.isCompleted, !state.isFailed else {
            // 종료된 판의 내구성은 terminal checkpoint(`requiresTerminalRetryBeforeExit`)가 소유한다.
            hasUnsavedProgress = false
            return true
        }
        do {
            try progressStore.saveProgress(state)
            hasUnsavedProgress = false
            return true
        } catch {
            if !hasUnsavedProgress {
                Self.persistenceLogger.error("Explicit progress save failed: \(String(describing: error))")
            }
            hasUnsavedProgress = true
            return false
        }
    }

    private static let persistenceLogger = Logger(subsystem: "com.mayeonn.sudoku", category: "Persistence")

    private func recordCompletionIfNeeded() {
        finalizeTerminalGameIfNeeded()
    }

    private func deleteTerminalProgressIfNeeded() {
        finalizeTerminalGameIfNeeded()
    }

    /// 게임 화면과 홈 복구 경로가 같은 완료 기록 정책을 사용한다.
    /// 점수 계산·기록 플래그·삭제 실패 재시도 순서는 UseCase가 단독으로 소유한다.
    private func finalizeTerminalGameIfNeeded() {
        guard state.isCompleted || state.isFailed else { return }
        // 종료 뒤의 내구성은 terminal checkpoint가 소유한다. 진행 중 판의 저장 실패 안내는 내린다.
        hasUnsavedProgress = false
        let result = FinalizeTerminalGameUseCase(
            progressStore: progressStore,
            recordStore: recordStore
        ).executeReportingStatus(state: state)
        requiresTerminalRetryBeforeExit = result.requiresRetryBeforeExit
        // 신기록 신호는 결과 projection을 다시 만들기 전에 세팅해야 한다. 아래 state 대입이
        // synchronizePresentation을 트리거하므로 그 전에 stash를 채운다. finalize가 저장을
        // 수행하지 않는 재시도·실패 패스에서는 nil이라 축하가 되살아나지 않는다.
        celebration = result.celebration
        self.state = result.state
    }

    // MARK: - Presentation projection

    /// 도메인·메모리 상태에서 관찰 projection을 한 곳에서 만든다. 모든 원본 프로퍼티의
    /// observer가 이 함수로 모이므로 mutation 호출자는 영향 영역을 선언하거나 revision을
    /// 보정하지 않는다.
    ///
    /// 보드·조작부 projection은 입력이 바뀌었을 때만 다시 만들고, Equatable 비교 뒤 실제로 달라진
    /// projection만 대입한다. 그래서 타이머 tick이나 한 입력 안의 반복 동기화가 보드·조작부를
    /// 다시 계산하거나 소비자를 무효화하지 않는다.
    private func synchronizePresentation() {
        let boardInputs = GameBoardViewState.Inputs(
            state: state,
            numberHighlightEnabled: numberHighlightEnabled,
            hintCandidatePreview: sessionCandidatePreview
        )
        if boardInputs != self.boardInputs {
            self.boardInputs = boardInputs
            let board = GameBoardViewState(boardInputs)
            if board != boardViewState {
                boardViewState = board
            }
        }

        let controlsInputs = GameControlsViewState.Inputs(
            state: state,
            canUndo: canPerformUndo,
            canUseHint: canRequestHint
        )
        if controlsInputs != self.controlsInputs {
            self.controlsInputs = controlsInputs
            let controls = GameControlsViewState(controlsInputs)
            if controls != controlsViewState {
                controlsViewState = controls
            }
        }

        let header = GameHeaderViewState(
            mistakeCount: state.mistakeCount,
            mistakeLimit: state.mistakeLimit,
            elapsedTimeText: ElapsedTimeFormatter.string(seconds: state.elapsedSeconds),
            score: ScoreCalculator.score(for: state)
        )
        if header != headerViewState {
            headerViewState = header
        }

        let result = GameResultPresentation(
            state: state,
            celebration: celebration
        )
        if result != resultPresentation {
            resultPresentation = result
        }
    }

    private func isUsableIndex(_ index: Int) -> Bool {
        (0..<81).contains(index)
    }

    private func isUsableNumber(_ number: Int) -> Bool {
        (1...9).contains(number)
    }

    private static func normalizedInitialState(_ initialState: GameState) -> GameState {
        var normalized = initialState
        // 힌트 강조는 열려 있는 시트 세션에 딸린 표시 상태다. 세션 없이 복원되면
        // 닫을 수 없는 강조가 남으므로 비운다(hintsUsed는 유지 → 소모는 되돌아가지 않는다).
        //
        // 5-1단계에서 저장 포맷(v3)이 이 필드를 더는 인코딩하지 않으므로 **저장 경로 가드로서는
        // 죽은 코드다.** 그래도 남기는 이유: 이 이니셜라이저는 `GameState`를 그대로 받으므로
        // 인메모리 공급자(테스트, 미래의 다른 복원 경로)에 대한 **입력 계약** 가드로 살아 있다.
        // 즉 지키는 대상이 "디스크 잔류물"에서 "인메모리 입력"으로 바뀌었다.
        normalized.hintHighlight = .empty
        // mistakeLimit은 판 시작 시점에 동결된다. 복원 당시의 앱 설정으로 다시 계산하면 같은
        // 판의 규칙이 재시작 전후로 달라진다.
        if !normalized.isCompleted,
            let limit = normalized.mistakeLimit,
            normalized.mistakeCount >= limit
        {
            normalized.mistakeCount = limit
            normalized.isFailed = true
        }
        // v1은 모든 판에서 오답을 즉시 판정한다. errorIndices는 보드 값에서 파생되는 값이므로
        // 입력 경로와 같은 정의로 다시 계산한다.
        normalized.errorIndices = recalculatedErrors(for: normalized)
        return normalized
    }
}
