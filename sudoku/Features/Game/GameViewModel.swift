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
    enum LoadState: Equatable {
        case loading
        case ready
        case failed(String)
    }

    struct RejectedPencilInput: Equatable {
        var indices: Set<Int> = []
        var tick: Int = 0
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
    /// 힌트를 열 수 없었음을 알리는 틱. 보드가 꽉 차 공개할 빈 칸조차 없을 때
    /// (`unavailable`) 증가한다. 이 경로는 힌트를 소모하지 않으므로 툴바 버튼이 계속
    /// 활성인데 시트도 강조도 없어 버튼이 고장난 것처럼 보인다. rejectedPencilInput과
    /// 같은 방식으로 GameView가 햅틱만 울려 "요청은 접수됐고 보여줄 것이 없다"를 전달한다.
    ///
    /// 경합 폐기(해석 중 플레이어 입력으로 결과를 버린 경우)에서는 울리지 않는다 —
    /// 그 경로는 플레이어 자신의 입력이 원인이고 그 입력이 이미 피드백을 주므로,
    /// 여기서 경고를 더하면 정상 입력이 거부된 것처럼 읽힌다.
    private(set) var hintUnavailableTick = 0
    /// 도메인 상태는 규칙·undo·영속화의 단일 원본이고 View가 직접 관찰하지 않는다.
    /// 모든 변경은 아래 property observer가 presentation projection을 다시 만들며, 값이 실제로
    /// 달라진 projection만 게시한다. 호출자가 갱신 범위를 수동으로 선택하는 경로는 없다.
    @ObservationIgnored private(set) var state: GameState? {
        didSet { synchronizePresentation() }
    }
    private(set) var boardViewState = GameBoardViewState.empty
    private(set) var headerViewState = GameHeaderViewState.empty
    private(set) var loadState: LoadState = .loading {
        didSet { synchronizePresentation() }
    }
    private(set) var hintSession: HintSession? {
        didSet { synchronizePresentation() }
    }
    private(set) var isResolvingHint = false {
        didSet { synchronizePresentation() }
    }
    /// **가장 최근에 시작된** 퍼즐 생성 detached worker. 취소된 뒤에는 nil이다.
    ///
    /// getter가 internal인 것은 `hintTask`와 같은 이유의 의도적 노출이다(6-3a 리뷰 반영) —
    /// 테스트가 `await model.generationTask?.value`로 **실제 worker 완료**를 기다린 뒤에야
    /// 단정하고 반환할 수 있게 한다. 이 프로퍼티가 없으면 테스트는 임의 sleep으로 "충분히
    /// 기다렸다"고 가정해야 하는데, 그 가정은 느린 CI 환경에서 깨지거나(false negative) 실제
    /// 경합을 놓칠 수 있다(worker가 아직 안 끝났는데 통과). setter는 계속 private로 남겨
    /// 생산 코드 쓰기 경로는 startIfNeeded/cancelGenerationAndSave 두 곳으로 제한한다.
    @ObservationIgnored private(set) var generationTask: Task<Void, Never>?
    /// **가장 최근에 시작된** 힌트 해석 Task. 취소된 뒤에는 nil이다.
    ///
    /// 보관하는 이유(생산 코드 요구): 화면 이탈 시 취소해야 한다. 보관하지 않으면
    /// 화면을 떠난 뒤 결과가 도착해 무료 힌트가 조용히 1개 소모된다.
    ///
    /// non-nil이 "해석 중"을 뜻하지는 **않는다**. 정상 완료 경로는 이 참조를 비우지 않으므로
    /// 완료된 Task가 그대로 남는다(자기 자신을 nil로 만들면, 그 사이 새 요청이 시작된 경우
    /// 새 Task의 참조를 지워 취소·대기 대상을 잃는다). 해석 중 여부는 `isResolvingHint`가
    /// 단독으로 소유한다. 이 프로퍼티의 의미는 "마지막 요청"이며,
    /// 테스트는 이 의미대로 (a) 완료 대기(`await hintTask?.value`)와
    /// (b) 게이트에 막힌 재요청이 새 Task를 만들지 않았음(참조 미교체)을 관측한다.
    /// getter가 internal인 것은 그 관측 지점을 위한 의도적 노출이다 —
    /// resolver 클로저를 주입해 생산 코드 표면을 늘리는 대신 읽기 전용 접근 하나로 대체했다.
    @ObservationIgnored private(set) var hintTask: Task<Void, Never>?
    /// undo 스택은 GameState 전체가 아니라 되돌림 대상(BoardEdit)만 담는다.
    /// 메모리 전용 프로퍼티이며 영속화(GameProgressRepository)는 GameStateSnapshot만 인코딩하므로
    /// 이 타입 변경은 저장 포맷에 영향이 없다.
    @ObservationIgnored private var undoStack: [BoardEdit] = [] {
        didSet { synchronizePresentation() }
    }
    private var isNewDrag = false
    private let requestedDifficulty: Difficulty
    private let progressRepository: any GameProgressRepository
    private let recordRepository: any GameRecordRepository
    private let gameErrorMode: GameErrorMode
    private let errorLimitEnabled: Bool
    private let userID: String?
    /// 뱅크에서 판을 서브하는 비동기 계약(6-3b). `ServePuzzleUseCase.execute`가 SwiftData
    /// MainActor 격리 경계를 await해야 하므로 동기 계약을 유지할 수 없다(설계 토론에서 확인 —
    /// MainActor 격리 호출을 동기 클로저에서 안전하게 블로킹으로 기다리는 방법이 Swift에 없다).
    ///
    /// 이 클로저 타입 자체는 `@MainActor`로 격리하지 **않는다** — 6-3a가 `generationTask`를
    /// worker 자체(=factory를 직접 실행하는 `Task.detached`)로 만든 것은 "factory 실행이
    /// MainActor를 점유하지 않는다"는 불변식을 지키기 위해서였고, `GameViewModelCancellationTests`가
    /// `Thread.isMainThread`를 직접 관측해 이를 고정한다. factory를 `@MainActor`로 선언하면
    /// 호출 자체가 MainActor로 hop되어 그 불변식이 깨진다. 대신 SwiftData가 필요한 실제
    /// 구현(`HomeView`의 뱅크 팩토리)이 MainActor 격리 coordinator를 `await`하는 순간만 hop하고,
    /// 그 바깥의 factory 호출 자체는 여전히 off-main worker에서 시작된다.
    private let puzzleFactory: @Sendable (Difficulty) async throws -> PlayablePuzzle
    private let clock: @Sendable () -> Date

    init(
        requestedDifficulty: Difficulty = .easy,
        restoredState: GameState? = nil,
        progressRepository: any GameProgressRepository,
        recordRepository: any GameRecordRepository,
        errorMode: AppSettings.ErrorMode = .immediate,
        errorLimitEnabled: Bool = true,
        userID: String? = nil,
        puzzleFactory: @escaping @Sendable (Difficulty) async throws -> PlayablePuzzle = { difficulty in
            let generated = try PuzzleGenerator.generate(difficulty: difficulty)
            return PlayablePuzzle(
                puzzle: generated.puzzle,
                solution: generated.solution,
                difficulty: generated.difficulty,
                requiresGuessing: generated.analysis.requiresGuessing,
                skeletonID: generated.skeletonID
            )
        },
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.requestedDifficulty = requestedDifficulty
        self.progressRepository = progressRepository
        self.recordRepository = recordRepository
        self.gameErrorMode = GameErrorMode.from(errorMode)
        self.errorLimitEnabled = errorLimitEnabled
        self.userID = userID
        self.puzzleFactory = puzzleFactory
        self.clock = clock
        if let restoredState {
            state = Self.normalizedRestoredState(restoredState)
            loadState = .ready
        }
        synchronizePresentation()
    }

    var values: [Int?] { boardViewState.values }
    var isGiven: [Bool] { boardViewState.isGiven }
    var pencilMarks: [Set<Int>] { boardViewState.pencilMarks }
    var inputMode: InputMode { boardViewState.inputMode }
    var fixedMode: FixedNumberMode { boardViewState.fixedMode }
    /// 힌트 시트가 열려 있는 동안에는 undo도 막는다. 시트가 지목한 보드가 바뀌면
    /// 설명과 강조가 어긋나기 때문이다.
    var canUndo: Bool { boardViewState.canUndo }
    var mistakeCount: Int { headerViewState.mistakeCount }
    var mistakeLimit: Int? { headerViewState.mistakeLimit }
    /// 툴바 배지에 표시할 **남은** 무료 힌트 수.
    /// GameToolbarView의 시그니처(`hintCount`)와 tool_hint 식별자를 유지하려고 이름을 그대로 둔다.
    var hintCount: Int { boardViewState.hintCount }
    var elapsedTimeText: String { headerViewState.elapsedTimeText }
    /// 헤더와 완료 기록이 같은 점수 정책을 사용한다. 진행 중에는 현재 시간·오답 수에 따라
    /// 파생하고, 아직 퍼즐이 준비되지 않았을 때만 0을 표시한다.
    var score: Int { headerViewState.score }

    /// 숫자패드에 표시할 "남은 개수". **보드에 놓인 개수** 기준이다(정답 여부를 보지 않는다).
    ///
    /// 정답 기준으로 바꾸지 않는 이유: 오답을 놓았을 때 이 숫자가 줄지 않으면 플레이어는
    /// 즉시 "그 입력이 틀렸다"를 알게 된다. 즉시 오답 모드를 꺼 둔 판(`errorMode == .manual`)은
    /// 오답을 표시하지 않기로 한 설정이므로 그 노출이 설정을 무력화한다.
    ///
    /// **입력 가능 여부는 이 값으로 판단하지 않는다** — `completedNumbers`가 그 책임을 갖는다.
    /// 두 개념을 한 값에서 파생시켰던 것이 버그의 원인이었다(오답 2개로 표시 개수가 0이 되어
    /// 정답 칸이 비었는데도 입력이 막혔다).
    var remainingCounts: [Int: Int] { boardViewState.remainingCounts }

    /// 더 입력할 곳이 없는 숫자 집합. 숫자패드가 이 숫자만 비활성화한다.
    ///
    /// 기준은 **정답 칸이 모두 채워졌는지**이며 `isNumberCompleted`와 같은 정의를 쓴다.
    /// 놓인 개수로 판단하면 오답이 섞였을 때 정답 칸이 남아 있는데도 입력이 막히고,
    /// 그 칸을 채울 방법이 사라진다(오답을 지워야 풀리는데 어느 칸이 오답인지 모른다).
    /// 정답 칸 하나를 지우면 이 집합에서 자동으로 빠지므로 별도 상태가 필요하지 않다.
    var completedNumbers: Set<Int> { boardViewState.completedNumbers }

    var renderStates: [CellRenderState] { boardViewState.renderStates }

    func startIfNeeded() {
        if state?.isCompleted == true {
            recordCompletionIfNeeded()
            return
        }
        if state?.isFailed == true {
            deleteTerminalProgressIfNeeded()
            return
        }
        guard state == nil, loadState == .loading, generationTask == nil else { return }
        let requested = requestedDifficulty
        let factory = puzzleFactory
        let errorMode = gameErrorMode
        let signposter = SudokuPerformanceSignposts.signposter
        let signpostID = signposter.makeSignpostID()
        let gameStartInterval = signposter.beginInterval(
            "GameStart",
            id: signpostID,
            "difficulty=\(requested.rawValue)"
        )
        // generationTask는 wrapper가 아니라 factory를 직접 실행하는 detached worker 자체다
        // (6-3a 패턴 유지). `Task.detached`이므로 MainActor 문맥을 상속하지 않는다 — factory
        // 타입 자체가 MainActor 격리가 아니므로(위 선언부 주석 참조) 이 안에서 `await factory(...)`를
        // 호출해도 MainActor를 점유하지 않는다. `GameViewModelCancellationTests`가
        // `Thread.isMainThread`로 이 불변식을 직접 고정한다. `ServePuzzleUseCase`처럼 내부에
        // SwiftData 접근이 필요한 구현은 MainActor 격리 메서드를 await하는 순간만 hop한다
        // (HomeView의 뱅크 팩토리 참고). 바깥에서 이 Task를 취소하면 실행 중인
        // factory 호출까지 그대로 취소 신호를 받는다(factory 구현이 Task.checkCancellation()을
        // 관찰하는 경우). 게시는 완료 후 MainActor.run으로만 hop하고, 그 안에서 취소를 다시
        // 확인해 "취소를 무시하는 factory가 반환해도 화면을 떠난 뒤 상태가 갱신되지 않는다"는
        // 회귀 가드를 유지한다.
        generationTask = Task.detached(priority: .userInitiated) { [weak self] in
            let outcome: Result<PlayablePuzzle, Error>
            do {
                outcome = .success(try await factory(requested))
            } catch {
                outcome = .failure(error)
            }
            let instrumentationResult = await MainActor.run { () -> String in
                guard let self else { return "discarded" }
                // post-await 취소 가드(회귀 방지): 어떤 factory 구현이 취소를 무시하고
                // 정상 반환하거나 던져도, 이 시점에 Task가 이미 취소됐으면 아무 상태도
                // 게시하지 않는다. generationTask 슬롯 정리도 취소 경로에서는 하지 않는다 —
                // cancelGenerationAndSave가 이미 슬롯을 nil로 만들었고, 여기서 다시 손대면
                // 취소 직후 시작된 다음 generation의 슬롯을 지울 위험이 있다.
                guard !Task.isCancelled else { return "cancelled" }
                switch outcome {
                case .success(let result):
                    self.state = GameState(
                        generatedPuzzle: result,
                        requestedDifficulty: requested,
                        mistakeLimit: self.errorLimitEnabled ? 3 : nil,
                        errorMode: errorMode
                    )
                    self.loadState = .ready
                    self.saveProgress()
                    self.generationTask = nil
                    return "ready"
                case .failure(is CancellationError):
                    self.generationTask = nil
                    return "cancelled"
                case .failure(is PuzzleBankUnavailableError):
                    self.loadState = .failed("잠시 후 다시 시도해 주세요. 새 퍼즐을 준비하고 있습니다.")
                    self.generationTask = nil
                    return "unavailable"
                case .failure:
                    self.loadState = .failed("퍼즐을 생성하지 못했습니다.")
                    self.generationTask = nil
                    return "failed"
                }
            }
            signposter.endInterval(
                "GameStart",
                gameStartInterval,
                "result=\(instrumentationResult, privacy: .public)"
            )
        }
    }

    func cancelGenerationAndSave() {
        // generationTask는 이제 factory를 직접 실행하는 detached worker 자체이므로(6-3a),
        // 이 cancel() 호출이 실제로 실행 중인 factory 호출에 취소 신호를 전달한다(이전 이중
        // Task 래퍼 구조에서는 바깥 취소가 안쪽 Task.detached로 전파되지 않는 결함이 있었다).
        generationTask?.cancel()
        generationTask = nil
        // 화면을 떠나면 힌트 해석도 버린다. 취소된 Task의 결과가 도착해도
        // finishHintResolution이 Task.isCancelled 가드에서 즉시 빠져나가므로 소모되지 않는다.
        // generationTask와 같은 관례로 참조까지 비운다(취소는 Task 자체에 남으므로 가드는
        // 그대로 동작한다). 비우는 근거는 "취소한 뒤에는 기다릴 요청이 없다"는 것뿐이다 —
        // hintTask가 non-nil이라고 해서 해석 중이라는 뜻은 아니다(아래 프로퍼티 주석 참조).
        // hintTask는 generationTask와 같은 패턴으로(6-3a) HintEngine.resolve를 직접 실행하는
        // detached task 자체이므로, 이 cancel()이 실행 중인 resolve 호출에 취소 신호를 그대로
        // 전달한다.
        hintTask?.cancel()
        hintTask = nil
        isResolvingHint = false
        // **열려 있는 시트는 여기서 닫지 않는다** (라운드 3 리뷰 반영).
        //
        // 이전 구현은 여기서 dismissHint()를 호출했다. 근거는 "화면을 떠나면 세션도 끝난다"와
        // "저장물이 '세션 없는 노란 강조'를 담지 않는다"였는데, 그 이득보다 실패 비용이 크다.
        //
        // - 이 함수의 호출 지점은 GameView의 `.onDisappear` 하나다. SwiftUI가 시트 표시나
        //   일시적 teardown(탭 전환, 취소된 back 제스처 등)에서 presenter에게 onDisappear를
        //   전달하는 조합이 있으면, 시트가 뜨는 즉시 세션이 비워져 바인딩이 false가 되고
        //   힌트 기능은 사용자 눈에 100% 무동작(무료 힌트만 소모)이 된다. 단위 테스트는
        //   dismissHint()를 직접 호출하므로 이 실패를 하나도 잡지 못한다.
        // - 반대로 세션을 남겨 두는 쪽에는 대응하는 손실이 없다. hintSession은 메모리 전용이고
        //   ViewModel은 GameView의 @State이므로 화면이 실제로 사라지면 세션도 함께 사라진다.
        //   일시적 teardown이었다면 복귀 시 이미 소모한 힌트의 설명을 그대로 다시 보여준다.
        // - "저장물에 세션 없는 강조가 남는다"는 조건은 백그라운드 전이
        //   (.onChange(of: scenePhase) → pauseTimerAndSave())에 **이미** 있다. 즉 이 경로를
        //   닫아도 불변식이 성립하지 않으므로, 유일한 실질 보증은 복원 시점의
        //   normalizedRestoredState이고 그 정규화는 전용 테스트
        //   (restoredStateNormalizationClearsDanglingHintHighlight)로 고정돼 있다.
        //
        // 해석 Task 취소와 저장은 화면 이탈의 본래 책임이므로 그대로 남긴다.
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
        guard isUsableIndex(index), canAcceptInteraction, var state else { return }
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
        guard isUsableIndex(index), canAcceptInteraction, var state else { return }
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
        guard isUsableNumber(number), canAcceptInteraction, var state else { return }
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
        guard isUsableNumber(number), canAcceptInteraction, var state else { return }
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
        guard var state else { return }
        edit.apply(to: &state)
        self.state = state
    }

    func handleErase() {
        guard canAcceptInteraction, var state else { return }
        let targets = state.selectedIndices.filter {
            !state.isGiven[$0] && (state.values[$0] != nil || !state.pencilMarks[$0].isEmpty)
        }
        guard !targets.isEmpty else { return }
        pushUndoEdit()
        for index in targets {
            state.values[index] = nil
            state.pencilMarks[index] = []
        }
        state.errorIndices = recalculatedErrors(for: state)
        self.state = state
        stageProgress()
    }

    func handleTogglePencil() {
        guard canAcceptInteraction, var state else { return }
        state.inputMode = state.inputMode.toggled()
        self.state = state
        stageProgress()
    }

    // MARK: - 힌트 (5단계)

    /// 힌트를 열 수 있는지. **유일한 게이트**다.
    /// 시트 오픈 경로를 툴바 → requestHint() 하나로 유지해 게이트 우회를 막는다.
    var canUseHint: Bool { boardViewState.canUseHint }

    /// 힌트 요청. 솔버는 nonisolated 동기 API이므로 Solver.swift의 규약대로 Task.detached로 감싼다.
    /// 연속 탭은 `isResolvingHint`(해석 중)와 `hintSession != nil`(시트 열림)이 함께 막는다.
    ///
    /// `hintTask`는 기존 `Task<Void, Never>` 관측 계약(`await model.hintTask?.value`)을
    /// 유지한다. generationTask와 같은 패턴으로(6-3a) wrapper와 별도 compute handle을 두지
    /// 않고, `HintEngine.resolve`를 직접 실행하는 detached task 자체를 보관한다. 바깥에서
    /// cancel()을 호출하면 실행 중인 resolve 호출이 그 신호를 그대로 받는다(resolve 내부의
    /// Task.checkCancellation()이 관찰한다). `HintEngine.resolve`가 throwing이므로(6-3a)
    /// CancellationError를 포함한 실패는 `finishHintResolution`에 전달하지 않는다
    /// (post-await 취소 가드와 동치인 조기 반환).
    func requestHint() {
        guard canRequestHint, let state else { return }
        isResolvingHint = true
        // 해석 시점의 보드를 값으로 캡처한다. 결과가 돌아왔을 때 보드가 달라졌으면 폐기한다.
        let values = state.values
        let isGiven = state.isGiven
        let solution = state.solutionBoard
        hintTask = Task.detached(priority: .userInitiated) { [weak self] in
            let outcome: Result<HintResolution, Error>
            do {
                outcome = .success(try HintEngine.resolve(values: values, isGiven: isGiven, solution: solution))
            } catch {
                outcome = .failure(error)
            }
            await MainActor.run {
                guard let self else { return }
                switch outcome {
                case .success(let resolution):
                    self.finishHintResolution(resolution, requestedValues: values)
                case .failure:
                    // CancellationError(또는 재전파된 다른 취소)는 결과를 게시하지 않는다.
                    // finishHintResolution의 Task.isCancelled 가드와 동치이지만, 실패를
                    // 세분화하지 않고 여기서 조기에 막아 취소 외의 오류도 조용히 폐기한다
                    // (힌트 실패를 사용자 오류로 노출하지 않는다는 기존 계약).
                    break
                }
            }
        }
    }

    /// 힌트 시트를 닫는다. 멱등이므로 SwiftUI 바인딩 setter와 onDismiss가 함께 호출해도 무해하다.
    func dismissHint() {
        guard hintSession != nil else { return }
        hintSession = nil
        state?.hintHighlight = .empty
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
    /// 후보 제거 기법은 플레이어가 적어둔 메모에서 지울 것이 있을 때만 적용할 수 있다.
    /// pencilMarks에 의존하는 파생값이므로 중간 표시 타입을 만들지 않고 계산 프로퍼티로 둔다.
    var canApplyHint: Bool {
        guard let session = hintSession, let state, isPlayable else { return false }
        switch session.resolution {
        case .logical(let step):
            if step.isPlacement { return true }
            return step.eliminations.contains { elimination in
                elimination.values.contains { state.pencilMarks[elimination.index].contains($0) }
            }
        case .reveal:
            return true
        case .unavailable:
            return false
        }
    }

    /// "적용". 기법 종류에 따라 하는 일이 다르다(REQUIREMENTS 05절 미결 항목 결론).
    /// - 값을 채우는 기법(Naked/Hidden Single)과 정답 공개: 해당 칸에 확정 숫자를 입력한다.
    /// - 후보만 제거하는 기법: 값을 채우지 않고 플레이어의 메모에서 지정 후보만 지운다.
    ///   없는 메모를 새로 만들지 않는다 — 힌트가 플레이어의 메모 전략을 대신 세우지 않는다는 뜻이다.
    /// 두 적용 경로 모두 "실제로 보드가 바뀌었는지"를 반환하고, 바뀌지 않았으면 시트를
    /// **닫지 않는다.** 힌트는 시트가 열리는 순간 이미 소모됐으므로(결론 E), 적용이 조용히
    /// 아무것도 하지 않은 채 시트까지 닫히면 플레이어는 무료 힌트 1개를 잃고 근거 화면도
    /// 잃는다. 시트가 남아 있으면 최소한 다시 읽고 직접 입력할 수 있다.
    func handleHintApply() {
        guard let session = hintSession, canApplyHint else { return }
        let applied: Bool
        switch session.resolution {
        case .logical(let step):
            if step.isPlacement {
                applied = applyHintPlacements(step.placements)
            } else {
                applied = applyHintEliminations(step.eliminations)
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
    /// - Task 취소: 화면 이탈·새 퍼즐 생성(`cancelGenerationAndSave`).
    /// - 세션이 이미 있음: 중복 결과.
    /// - 판이 끝남(완료·실패) 또는 아직 준비 안 됨.
    /// - 요청 시점 보드와 현재 보드가 다름: 해석 중 플레이어 입력·undo가 있었다.
    /// - `unavailable`: 공개할 빈 칸조차 없어 보여줄 것이 없다.
    private func finishHintResolution(_ resolution: HintResolution, requestedValues: [Int?]) {
        // 취소된 요청은 isResolvingHint를 건드리지 않는다. 취소 지점(cancelGenerationAndSave)이
        // 이미 false로 내렸고, 그 뒤 새로 시작된 요청의 플래그를 여기서 지우면 안 된다.
        guard !Task.isCancelled else { return }
        isResolvingHint = false
        guard var state, isPlayable, hintSession == nil else { return }
        // 해석 중 보드가 바뀌면(플레이어 입력·undo) 결과를 폐기하고 힌트를 소모하지 않는다.
        guard state.values == requestedValues else { return }
        // 공개할 빈 칸조차 없으면 보여줄 것이 없으므로 소모하지 않는다.
        // 무반응으로 끝나지 않도록 틱만 올린다(위 hintUnavailableTick 주석 참조).
        guard resolution != .unavailable else {
            hintUnavailableTick += 1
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

    /// - Returns: 메모에서 한 개라도 실제로 지워졌는지.
    private func applyHintEliminations(_ eliminations: [HintElimination]) -> Bool {
        guard let current = state else { return false }
        var updated = current
        var didChange = false
        for elimination in eliminations {
            for value in elimination.values where updated.pencilMarks[elimination.index].contains(value) {
                updated.pencilMarks[elimination.index].remove(value)
                didChange = true
            }
        }
        // canApplyHint가 이미 걸러내지만, 시트가 열린 사이 메모가 바뀌는 경로가 생기면
        // 빈 undo 항목이 쌓이지 않도록 여기서도 확인한다.
        guard didChange else { return false }
        pushUndoEdit()
        state = updated
        // 저장은 하지 않는다. 이 함수의 유일한 호출자(handleHintApply)가 바로 뒤에
        // dismissHint()를 호출하고, dismissHint()가 세션 정리·강조 비움·stage를
        // 한 지점에서 수행한다. 여기서 따로 stage하면 같은 snapshot을 연속 2회 만든다.
        return true
    }

    func tick() {
        guard var state, !state.isCompleted, !state.isFailed, loadState == .ready else { return }
        state.elapsedSeconds += 1
        self.state = state
        if state.elapsedSeconds.isMultiple(of: 10) {
            stageProgress()
        }
    }

    func pauseTimerAndSave() {
        guard state != nil else { return }
        saveProgress()
    }

    /// 판이 살아 있는지(로드 완료 + 미완료 + 미실패).
    /// 힌트 시트 표시 여부는 보지 않으므로, 시트가 열린 상태에서만 쓰는 판정
    /// (canApplyHint, finishHintResolution)이 이 값을 쓴다.
    private var isPlayable: Bool {
        guard loadState == .ready, let state else { return false }
        return !state.isCompleted && !state.isFailed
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
        guard let state else { return false }
        return canAcceptInteraction && !isResolvingHint && state.remainingFreeHints > 0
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
        guard var state = preparedState ?? self.state, !state.isCompleted, !state.isFailed else {
            return .ignored
        }
        let targets = indices.filter { isUsableIndex($0) && !state.isGiven[$0] }
        guard !targets.isEmpty else { return .ignored }
        let effectiveMode = mode ?? state.inputMode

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
            let changing = targets.filter { state.values[$0] != number || !state.pencilMarks[$0].isEmpty }
            guard !changing.isEmpty else { return .ignored }
            pushUndoEdit(undoEdit)
            for index in changing {
                let oldValue = state.values[index]
                state.values[index] = number
                state.pencilMarks[index] = []
                removePencilMark(number, fromPeersOf: index, in: &state)
                if state.errorMode == .immediate, state.solutionBoard[index] != number, oldValue != number {
                    state.mistakeCount += 1
                    if errorLimitEnabled, let limit = state.mistakeLimit, state.mistakeCount >= limit {
                        state.mistakeCount = limit
                        state.isFailed = true
                        break
                    }
                }
            }
            state.errorIndices = state.errorMode == .immediate ? recalculatedErrors(for: state) : []
            if !state.isFailed, isCompleted(state) {
                state.markCompleted(at: clock())
            } else if !state.isFailed, state.fixedMode.fixedNumber == number, isNumberCompleted(number, in: state) {
                advanceFixedMode(after: number, in: &state)
            } else if !state.isFailed, state.fixedMode.fixedNumber == number {
                state.highlightedNumber = number
            }
        }

        self.state = state
        persistAfterMutation()
        return .changed
    }

    private func removePencilMark(_ number: Int, fromPeersOf index: Int, in state: inout GameState) {
        let (row, column) = (index / 9, index % 9)
        for peer in Board.peers(row: row, column: column) {
            state.pencilMarks[peer].remove(number)
        }
    }

    private func recalculatedErrors(for state: GameState) -> Set<Int> {
        guard state.errorMode == .immediate else { return [] }
        return Set(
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
        guard let state, !state.isCompleted, !state.isFailed else { return }
        undoStack.append(BoardEdit(state: state))
    }

    private func persistAfterMutation() {
        guard let state else { return }
        if state.isCompleted {
            recordCompletionIfNeeded()
        } else if state.isFailed {
            deleteTerminalProgressIfNeeded()
        } else {
            stageProgress()
        }
    }

    /// 입력 콜백에서는 ModelContext까지만 갱신한다. SwiftData의 동기 context.save()를 매 탭마다
    /// 실행하면 메인 run loop가 막혀 다음 Long Press의 0.3초 판정 타이머가 늦어지고, 사용자가
    /// 충분히 눌렀는데도 Tap으로 오인될 수 있다. 명시적 디스크 flush는 scene 전환·화면 이탈과
    /// 최초/종료 저장 경계에서만 수행하며, 그 사이에는 ModelContext autosave가 보조한다.
    private func stageProgress() {
        guard let state, !state.isCompleted, !state.isFailed else { return }
        try? progressRepository.stageProgress(state)
    }

    private func saveProgress() {
        guard let state, !state.isCompleted, !state.isFailed else { return }
        try? progressRepository.saveProgress(state)
    }

    private func recordCompletionIfNeeded() {
        finalizeTerminalGameIfNeeded()
    }

    private func deleteTerminalProgressIfNeeded() {
        finalizeTerminalGameIfNeeded()
    }

    /// 게임 화면과 홈 복구 경로가 같은 완료 기록 정책을 사용한다.
    /// 점수 계산·기록 플래그·삭제 실패 재시도 순서는 UseCase가 단독으로 소유한다.
    private func finalizeTerminalGameIfNeeded() {
        guard let state, state.isCompleted || state.isFailed else { return }
        self.state = FinalizeTerminalGameUseCase(
            progressRepository: progressRepository,
            recordRepository: recordRepository
        ).execute(
            state: state,
            userID: userID
        )
    }

    // MARK: - Presentation projection

    /// 도메인·메모리 상태에서 두 관찰 projection을 한 곳에서 만든다. 모든 원본 프로퍼티의
    /// observer가 이 함수로 모이므로 mutation 호출자는 영향 영역을 선언하거나 revision을
    /// 보정하지 않는다. Equatable 비교 뒤 실제로 달라진 projection만 대입해 타이머 tick이
    /// 보드 소비자를 무효화하지 않는 경계를 보장한다.
    private func synchronizePresentation() {
        let board = GameBoardViewState(
            state: state,
            canUndo: canPerformUndo,
            canUseHint: canRequestHint
        )
        if board != boardViewState {
            boardViewState = board
        }

        let header: GameHeaderViewState
        if let state {
            header = GameHeaderViewState(
                mistakeCount: state.mistakeCount,
                mistakeLimit: state.mistakeLimit,
                elapsedTimeText: Self.formatElapsedTime(state.elapsedSeconds),
                score: ScoreCalculator.score(for: state)
            )
        } else {
            header = .empty
        }
        if header != headerViewState {
            headerViewState = header
        }
    }

    private func isUsableIndex(_ index: Int) -> Bool {
        (0..<81).contains(index)
    }

    private func isUsableNumber(_ number: Int) -> Bool {
        (1...9).contains(number)
    }

    private static func formatElapsedTime(_ seconds: Int) -> String {
        let minutes = seconds / 60
        let seconds = seconds % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    private static func normalizedRestoredState(_ restoredState: GameState) -> GameState {
        var normalized = restoredState
        // 힌트 강조는 열려 있는 시트 세션에 딸린 표시 상태다. 세션 없이 복원되면
        // 닫을 수 없는 강조가 남으므로 비운다(hintsUsed는 유지 → 소모는 되돌아가지 않는다).
        //
        // 5-1단계에서 저장 포맷(v3)이 이 필드를 더는 인코딩하지 않으므로 **저장 경로 가드로서는
        // 죽은 코드다.** 그래도 남기는 이유: 이 이니셜라이저는 `GameState`를 그대로 받으므로
        // 인메모리 공급자(테스트, 미래의 다른 복원 경로)에 대한 **입력 계약** 가드로 살아 있다.
        // 즉 지키는 대상이 "디스크 잔류물"에서 "인메모리 입력"으로 바뀌었다.
        normalized.hintHighlight = .empty
        // mistakeLimit과 errorMode는 모두 판 시작 시점에 동결된다. 복원 당시의 앱 설정으로
        // 어느 한쪽이라도 다시 계산하면 같은 판의 규칙이 재시작 전후로 달라진다.
        if !normalized.isCompleted,
            let limit = normalized.mistakeLimit,
            normalized.mistakeCount >= limit
        {
            normalized.mistakeCount = limit
            normalized.isFailed = true
        }
        // errorMode는 판에 동결된 값이므로(GameState 소유, 6-3b) 설정이 바뀌었다고 여기서
        // 되돌린 상태의 errorMode를 현재 설정으로 덮지 않는다. errorIndices 재계산만
        // **동결된 state.errorMode 기준**으로 다시 한다 — 이전에는 ViewModel의 별도 errorMode를
        // 기준으로 재계산했으나, 그 소유가 사라졌으므로 state 자신의 값을 쓴다.
        if normalized.errorMode == .immediate {
            normalized.errorIndices = Set(
                (0..<81).filter {
                    guard let value = normalized.values[$0] else { return false }
                    return !normalized.isGiven[$0] && value != normalized.solutionBoard[$0]
                })
        } else {
            normalized.errorIndices = []
        }
        return normalized
    }
}
