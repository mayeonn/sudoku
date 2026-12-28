// GameView.swift
// sudoku
//
// 게임 플레이 화면의 조립 지점. 게임 규칙은 GameViewModel이 소유한다.

import Combine
import SwiftUI

struct GameView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: GameViewModel
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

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
        }
    ) {
        _viewModel = State(
            initialValue: GameViewModel(
                requestedDifficulty: requestedDifficulty,
                restoredState: restoredState,
                progressRepository: progressRepository,
                recordRepository: recordRepository,
                errorMode: errorMode,
                errorLimitEnabled: errorLimitEnabled,
                userID: userID,
                puzzleFactory: puzzleFactory
            )
        )
    }

    var body: some View {
        // Observation은 **body 평가 중에 읽은** 프로퍼티만 재평가 의존성으로 등록한다.
        // hintSession을 Binding의 get 클로저와 시트 content 클로저에서만 읽으면 두 클로저가
        // body 이후(그래프 갱신 시점)에 호출되므로 의존성이 등록되지 않고, 시트 표시 전이가
        // "같은 트랜잭션에서 state도 함께 바뀌어 body가 무효화된다"는 우연에 의존한다.
        // 여기서 값으로 한 번 읽어 그 결합을 없앤다. 읽은 값은 아래 시트 content가 그대로 쓴다.
        //
        // canApplyHint도 같은 이유로 body에서 읽는다. 지금은 시트가 열려 있는 동안 보드 입력과
        // undo가 모두 막혀 이 값이 세션 수명 동안 불변이므로 관측되는 실패가 없지만,
        // 그 불변은 "입력 차단이 계속 유지된다"는 외부 조건에 의존한다. 시트 중 메모 편집을
        // 허용하거나 canApplyHint에 다른 항이 추가되면 "적용" 버튼의 활성 상태가 갱신되지 않는다.
        // 시트 표시에 필요한 상태는 예외 없이 body에서 값으로 읽는다는 규칙으로 통일한다.
        let hintSession = viewModel.hintSession
        let canApplyHint = viewModel.canApplyHint
        return GeometryReader { proxy in
            let isLandscape = proxy.size.width > proxy.size.height
            Group {
                switch viewModel.loadState {
                case .loading:
                    ProgressView("퍼즐 생성 중")
                case .failed(let message):
                    ContentUnavailableView(
                        "게임을 시작할 수 없습니다",
                        systemImage: "exclamationmark.triangle",
                        description: Text(message)
                    )
                case .ready:
                    if isLandscape {
                        landscapeLayout
                    } else {
                        portraitLayout
                    }
                }
            }
            // 정렬을 힌트 세션에 따라 바꾸지 않는다. 두 레이아웃 모두 `Spacer`로 세로를
            // 채우므로 이 alignment는 배치에 영향을 주지 않는다(portrait는 그리드-컨트롤 사이,
            // landscape는 controls 열이 흡수한다). 시트 표시가 배치를 건드리지 않는 것이
            // 5-1단계 실기 피드백("시트가 뜰 때 보드가 움직인다")에 대한 처방이다.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(AppPalette.background.ignoresSafeArea())
        .toolbar(.hidden, for: .tabBar)
        .sensoryFeedback(.warning, trigger: viewModel.rejectedPencilInput.tick) { _, _ in
            settings.hapticEnabled
        }
        // 힌트를 열 수 없었을 때(보드가 꽉 차 공개할 빈 칸이 없음) 시트도 강조도 없으므로
        // 버튼이 고장난 것처럼 보인다. 소모하지 않는 설계를 유지하면서 요청이 접수됐음만 알린다.
        .sensoryFeedback(.warning, trigger: viewModel.hintUnavailableTick) { _, _ in
            settings.hapticEnabled
        }
        // 힌트 시트는 시스템 .sheet로 띄운다. 커스텀 오버레이는 관측된 실패가 없는 한 만들지 않는다.
        // detent를 낮게 잡아 강조된 셀이 시트에 가려질 확률을 줄인다.
        // 5-1단계에서 `.medium`을 뺐다 — 그 detent에서는 위 상단 정렬로도 하단 2행이 가려지고,
        // 유일한 존재 이유("잘린 문안을 더 보려고 끌어올린다")는 시트 본문 ScrollView가 없앴다.
        .sheet(isPresented: hintSheetBinding, onDismiss: viewModel.dismissHint) {
            // detent와 드래그 인디케이터는 `if let` **밖의** 항상 존재하는 컨테이너에 붙인다.
            // 안쪽에 붙이면 세션이 먼저 비워지는 프레임에서 content가 EmptyView가 되고
            // 시트 높이 설정이 사라져 전체 화면 모달처럼 튀는 창이 생긴다.
            Group {
                // body에서 읽은 값을 그대로 쓴다(위 의존성 등록 주석 참조).
                if let session = hintSession {
                    HintBottomSheetView(
                        resolution: session.resolution,
                        page: session.page,
                        language: settings.language,
                        canApply: canApplyHint,
                        canGoBack: session.canGoBack,
                        onNext: viewModel.handleHintNext,
                        onBack: viewModel.handleHintBack,
                        onApply: viewModel.handleHintApply,
                        onDismiss: viewModel.dismissHint
                    )
                }
            }
            .presentationDetents([.height(280)])
            .presentationDragIndicator(.visible)
        }
        .onAppear { viewModel.startIfNeeded() }
        .onDisappear { viewModel.cancelGenerationAndSave() }
        .onReceive(timer) { _ in
            guard scenePhase == .active else { return }
            viewModel.tick()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                viewModel.pauseTimerAndSave()
            }
        }
    }

    /// 힌트 시트 표시 바인딩.
    ///
    /// setter가 필요한 이유: `.sheet(isPresented:)`는 드래그로 닫을 때 SwiftUI가 바인딩에
    /// false를 쓴 뒤 다시 get을 읽는다. setter가 세션을 비우지 않으면 get이 계속 true를
    /// 반환해 시트가 재표시되거나 상태가 어긋난다. onDismiss만으로는 부족하다.
    ///
    /// true 쓰기는 무시한다. 시트 오픈 경로를 툴바 → `requestHint()` 하나로 유지해
    /// `canUseHint` 게이트를 우회하는 두 번째 진입 경로를 만들지 않는다.
    /// `dismissHint()`는 멱등이므로 setter와 onDismiss가 함께 호출해도 부작용이 없다.
    ///
    /// get은 캡처된 과거 값이 아니라 현재 세션을 읽는다. SwiftUI가 닫힘 트랜잭션 중에 get을
    /// 다시 읽을 때 캡처값이 `true`를 돌려주면 시트가 되살아날 수 있다. 대신 "세션이 바뀌면
    /// body가 재평가되어 이 바인딩이 새로 만들어진다"는 보장은 body에서 `hintSession`을
    /// 값으로 읽어 확보한다(body 주석 참조).
    private var hintSheetBinding: Binding<Bool> {
        Binding(
            get: { viewModel.hintSession != nil },
            set: { isPresented in
                if !isPresented { viewModel.dismissHint() }
            }
        )
    }

    /// 보드는 위, 컨트롤·배너는 아래로 고정한다. 남는 세로 여유는 그 사이에 둔다.
    ///
    /// `Spacer`가 필요한 이유(5-1단계 실기 피드백): 이 VStack에는 세로로 늘어나는 자식이
    /// 하나도 없어서(`gridSection`은 `aspectRatio(1, .fit)`, 컨트롤은 `maxWidth`만, 배너는
    /// 고정 높이) 스택 높이가 자식 합이고 화면 중앙에 떠 있었다. 그래서 그리드 하단이
    /// `(H − C)/2`만큼 내려와 힌트 시트에 가려졌다.
    ///
    /// 처음에는 힌트 세션 동안에만 상단 정렬로 바꿨는데, 실기에서 시트가 뜰 때 보드가 움직이는
    /// 것이 관측됐다(정렬 변경이 시트 표시 트랜잭션의 애니메이션에 얹힌다). 조건에 따라 배치가
    /// 달라지는 구조 자체가 원인이므로 **분기를 없애고 항상 이 배치를 쓴다.** 힌트가 열려도
    /// 레이아웃이 바뀌지 않으므로 움직임이 원리적으로 발생하지 않는다.
    ///
    /// 여유를 그리드와 컨트롤 **사이**에 두는 이유: 배너 위에 두면 넘버패드와 배너 사이가
    /// 빈 구멍으로 보이고, 배너는 `.ignoresSafeArea(edges: .bottom)`으로 화면 바닥에 붙는
    /// 전제이므로 아래로 밀 수 없다. 그리드는 폭 제한이라 `Spacer` 추가로 크기가 바뀌지 않는다
    /// (`layoutPriority(1)`이 그리드에 먼저 제안을 배정하고 `Spacer`가 잔여를 흡수한다).
    private var portraitLayout: some View {
        VStack(spacing: 0) {
            headerSection
            gridSection
                .layoutPriority(1)
            Spacer(minLength: 0)
            controlsSection
            AdBannerPlaceholderView()
        }
    }

    private var landscapeLayout: some View {
        VStack(spacing: 0) {
            headerSection
            HStack(spacing: 12) {
                gridSection
                    .layoutPriority(1)
                VStack(spacing: 12) {
                    Spacer(minLength: 0)
                    controlsSection
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: 320)
            }
            AdBannerPlaceholderView()
        }
    }

    private var headerSection: some View {
        GameHeaderSection(viewModel: viewModel)
    }

    private var gridSection: some View {
        SudokuGridView(
            values: viewModel.values,
            isGiven: viewModel.isGiven,
            pencilMarkHighlight: viewModel.pencilMarkHighlight,
            renderStates: viewModel.renderStates,
            pencilMarks: viewModel.pencilMarks,
            rejectedIndices: viewModel.rejectedPencilInput.indices,
            rejectionTick: viewModel.rejectedPencilInput.tick,
            onTap: viewModel.handleTap(index:),
            onDragBegin: viewModel.handleDragBegin,
            onDragSelect: viewModel.handleDragSelect(index:)
        )
        .padding(8)
    }

    private var controlsSection: some View {
        VStack(spacing: 12) {
            GameToolbarView(
                isPencilMode: viewModel.inputMode.isPencil,
                canUndo: viewModel.canUndo,
                hintCount: viewModel.hintCount,
                // 버튼 활성 여부는 잔여 개수가 아니라 게이트(canUseHint)를 그대로 따른다.
                // 개수만 보면 해석 중·시트 열림·판 종료 상태에서 버튼이 활성인데 탭이 삼켜진다.
                isHintEnabled: viewModel.canUseHint,
                hintUnavailableTick: viewModel.hintUnavailableTick,
                onUndo: viewModel.handleUndo,
                onErase: viewModel.handleErase,
                onTogglePencil: viewModel.handleTogglePencil,
                onHint: viewModel.requestHint
            )

            NumberPadView(
                remainingCounts: viewModel.remainingCounts,
                completedNumbers: viewModel.completedNumbers,
                pinnedNumber: viewModel.fixedMode.fixedNumber,
                onTap: viewModel.handleNumberTap(number:),
                onLongPress: viewModel.handleNumberLongPress(number:)
            )
        }
        .padding(.vertical, 8)
    }
}

/// 타이머가 갱신될 때 이 작은 View만 다시 평가되게 하는 Observation 경계.
/// GameView.body가 `headerViewState` 계산값을 직접 읽으면 그 의존성이 부모에 등록되어
/// 1초마다 그리드·숫자패드까지 다시 조립된다.
private struct GameHeaderSection: View {
    let viewModel: GameViewModel

    var body: some View {
        GameHeaderView(
            score: viewModel.score,
            mistakeCount: viewModel.mistakeCount,
            mistakeLimit: viewModel.mistakeLimit,
            elapsedTimeText: viewModel.elapsedTimeText
        )
    }
}

#if DEBUG
#Preview("게임") {
    let repository = GamePreviewRepository()
    GameView(
        restoredState: .preview,
        progressRepository: repository,
        recordRepository: repository
    )
        .environment(AppSettings())
}

@MainActor
private final class GamePreviewRepository: GameProgressRepository, GameRecordRepository {
    func loadProgresses() throws -> RestoredGameProgresses {
        RestoredGameProgresses(active: nil, terminal: [])
    }

    func saveProgress(_ state: GameState) throws {}
    func deleteProgress(attemptID: String) throws {}
    func save(_ record: CompletedGameRecord) throws {}
    func fetchAll() throws -> [CompletedGameRecord] { [] }
}

private extension GameState {
    static var preview: GameState {
        let solution = (0..<81).map { index in
            let row = index / 9
            let column = index % 9
            return ((row * 3 + row / 3 + column) % 9) + 1
        }
        let emptyIndices: Set<Int> = [4, 10, 25, 39, 40, 41, 42, 70]
        let puzzle = solution.enumerated().map { index, value in
            emptyIndices.contains(index) ? nil : value
        }

        return GameState(
            attemptID: "preview-attempt",
            puzzleID: "preview-puzzle",
            requestedDifficulty: .normal,
            difficulty: .normal,
            puzzleBoard: puzzle,
            solutionBoard: solution,
            selectedIndices: [40],
            highlightedNumber: solution[40],
            elapsedSeconds: 83,
            requiresGuessing: false
        )
    }
}
#endif
