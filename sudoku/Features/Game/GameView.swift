// GameView.swift
// sudoku
//
// 게임 플레이 화면의 조립 지점. 게임 규칙은 GameViewModel이 소유한다.

import SwiftUI

struct GameView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var viewModel: GameViewModel
    private let onExit: () -> Void
    private let onStartNewGame: () -> Void

    fileprivate enum Layout {
        static let gridToControlsSpacing: CGFloat = 24
        static let toolbarToNumberPadSpacing: CGFloat = 24
        /// 가로 모드에서 조작부(도구/숫자패드) 컬럼이 넓은 화면에서도 늘어나지 않도록 두는 상한.
        static let landscapeControlsMaxWidth: CGFloat = 320
        /// 좌우 배치가 성립하려면 보드 옆에 최소한 이만큼의 조작부 폭이 남아야 한다.
        /// 이보다 좁으면 조작부가 찌그러지므로 세로로 쌓는다.
        static let sideBySideMinControlsWidth: CGFloat = 260
        /// 세로 배치의 플레이 컬럼 폭 상한. 보드가 화면의 핵심이므로 읽기 폭(560)보다 넓게 두되,
        /// 숫자패드·도구 버튼이 지나치게 늘어나지 않는 선에서 멈춘다.
        static let playAreaMaxWidth: CGFloat = 760
        /// 힌트 표면 높이. iPhone 시트 detent와 iPad popover가 같은 값을 쓴다.
        static let hintSurfaceHeight: CGFloat = 280
        /// 가로 배치 iPad popover 높이. 조작부 컬럼 폭에 맞춰 좁아진 만큼 세로로 늘려 문안을 담는다.
        static let hintLandscapePopoverHeight: CGFloat = 360
        /// 세로 배치 iPad popover 폭. 문안이 두세 줄로 읽히는 폭이다. 가로 배치에서는 보드 위로
        /// 넘어가지 않도록 조작부 컬럼 폭(`landscapeControlsMaxWidth`)을 쓴다.
        static let hintPopoverWidth: CGFloat = 520
        /// 툴바 네 버튼 중 마지막(힌트) 버튼의 중앙. popover 화살표가 이 점을 가리킨다.
        static let hintButtonAnchor = UnitPoint(x: 0.875, y: 0.5)
    }

    init(
        initialState: GameState,
        progressStore: any LocalGameProgressStore,
        recordStore: any LocalGameRecordStore,
        numberHighlightEnabled: Bool,
        onExit: @escaping () -> Void = {},
        onStartNewGame: @escaping () -> Void = {}
    ) {
        self.onExit = onExit
        self.onStartNewGame = onStartNewGame
        _viewModel = State(
            initialValue: GameViewModel(
                initialState: initialState,
                progressStore: progressStore,
                recordStore: recordStore,
                numberHighlightEnabled: numberHighlightEnabled
            )
        )
    }

    var body: some View {
        // body는 결과 화면 전환과 저장 실패 안내만 관찰한다. 보드·조작부·헤더·피드백은 각자
        // 자기 projection만 읽는 하위 View가 관찰해, 한 영역의 변화가 화면 전체를 다시 조립하지 않는다.
        let resultPresentation = viewModel.resultPresentation
        let hasUnsavedProgress = viewModel.hasUnsavedProgress
        return Group {
            if let resultPresentation {
                GameResultView(
                    result: resultPresentation,
                    persistenceErrorMessage: viewModel.terminalExitErrorMessage,
                    onExit: handleResultExit,
                    onStartNewGame: handleResultStartNewGame
                )
            } else {
                GeometryReader { proxy in
                    // 좌우 배치는 종횡비가 아니라 "보드를 정사각으로 놓고 남는 가로 폭이
                    // 조작부를 담는가"로 정한다. 정사각에 가까운 창에서는 보드가 높이에 맞춰
                    // 커지며 가로를 거의 다 먹으므로, 남는 폭이 부족하면 조작부를 아래로 쌓는다.
                    // 보드 변은 side-by-side에서 대략 가용 높이에 맞춰지므로 높이로 근사한다.
                    let boardSide = proxy.size.height
                    let remainingWidth = proxy.size.width - boardSide - Layout.gridToControlsSpacing
                    let canPlaceSideBySide = remainingWidth >= Layout.sideBySideMinControlsWidth
                    Group {
                        if canPlaceSideBySide {
                            landscapeLayout
                        } else {
                            portraitLayout
                        }
                    }
                    // 두 레이아웃 모두 가변 Spacer를 포함하므로 외곽 정렬은 배치에 영향을 주지 않는다.
                    // 힌트 세션에 따라 정렬을 바꾸지 않아 시트 표시 중 보드가 움직이지 않는다.
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .top) {
                        GameFeedbackLayer(viewModel: viewModel)
                            .padding(.top, 44)
                    }
                }
                // 명시적 저장 실패 안내. 보드를 가리지 않도록 overlay가 아니라 상단 inset으로 둔다.
                .safeAreaInset(edge: .top, spacing: 0) {
                    if hasUnsavedProgress {
                        UnsavedProgressBanner()
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("common.close", systemImage: "xmark", action: handleUserExit)
                    .accessibilityIdentifier("dismiss_game")
            }
        }
        .alert("game.exitSaveFailed.title", isPresented: exitSaveFailureBinding) {
            Button("common.retry") {
                // alert가 닫힌 뒤 재시도한다. 다시 실패하면 같은 확인이 새로 표시된다.
                Task { @MainActor in handleUserExit() }
            }
            Button("game.exitSaveFailed.discard", role: .destructive) {
                viewModel.dismissExitSaveFailure()
                onExit()
            }
        } message: {
            Text("game.exitSaveFailed.message")
        }
        .background(AppPalette.background.ignoresSafeArea())
        .environment(\.gameTypography, GameTypography.forWidth(horizontalSizeClass))
        .onDisappear { viewModel.handleDisappear() }
        // 1초 타이머. 화면 수명에 묶인 task라 View 값이 다시 만들어져도 위상이 리셋되지 않고,
        // 활성 상태가 아니면 루프를 멈췄다가 활성으로 돌아오면 다시 시작한다.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                viewModel.tick()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                viewModel.handleSceneActivated()
            } else {
                viewModel.pauseTimerAndSave()
            }
        }
    }

    /// 닫기 버튼. 진행 중인 판은 명시적 저장에 성공했을 때만 바로 닫고, 실패하면 확인을 띄운다.
    private func handleUserExit() {
        guard viewModel.prepareForUserExit() else { return }
        onExit()
    }

    private var exitSaveFailureBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isExitSaveFailurePresented },
            set: { isPresented in
                if !isPresented { viewModel.dismissExitSaveFailure() }
            }
        )
    }

    private func handleResultExit() {
        guard viewModel.prepareForResultExit() else { return }
        onExit()
    }

    private func handleResultStartNewGame() {
        guard viewModel.prepareForResultExit() else { return }
        onStartNewGame()
    }

    /// 게임판과 조작부 사이에는 최대 24pt를 두고, 남는 높이는 콘텐츠 위아래가 1:2로 나눈다.
    /// 보드가 공간을 다 차지하면(작은 화면) 세 Spacer가 함께 0으로 줄고, 넓은 화면처럼 보드가
    /// 폭 상한에 걸려 세로 여백이 남을 때만 위1:아래2 비율이 드러난다.
    /// 간격·여백은 공간이 부족하면 고정 콘텐츠보다 먼저 줄어든다.
    private var portraitLayout: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            headerSection
            gridSection
                .layoutPriority(1)
            Spacer(minLength: 0)
                .frame(
                    minHeight: 0,
                    idealHeight: Layout.gridToControlsSpacing,
                    maxHeight: Layout.gridToControlsSpacing
                )
            GameControlsSection(
                viewModel: viewModel,
                hintPopoverSize: CGSize(width: Layout.hintPopoverWidth, height: Layout.hintSurfaceHeight)
            )
            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        // 세로 모드에서 보드·헤더·조작부가 같은 폭을 공유하므로 한 컬럼으로 묶어 폭을 제한한다.
        // iPhone 폭에서는 영향이 없고, iPad처럼 넓은 화면에서만 보드가 끝까지 커지지 않고
        // 가운데로 모인다.
        .readableContentWidth(Layout.playAreaMaxWidth)
    }

    private var landscapeLayout: some View {
        VStack(spacing: 0) {
            headerSection
            HStack(spacing: 0) {
                gridSection
                    .layoutPriority(1)
                Spacer(minLength: 0)
                    .frame(
                        minWidth: 0,
                        idealWidth: Layout.gridToControlsSpacing,
                        maxWidth: Layout.gridToControlsSpacing
                    )
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    GameControlsSection(
                        viewModel: viewModel,
                        hintPopoverSize: CGSize(
                            width: Layout.landscapeControlsMaxWidth,
                            height: Layout.hintLandscapePopoverHeight
                        )
                    )
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: Layout.landscapeControlsMaxWidth)
            }
        }
    }

    private var headerSection: some View {
        GameHeaderSection(viewModel: viewModel)
    }

    private var gridSection: some View {
        GameBoardSection(viewModel: viewModel)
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

/// 보드 projection과 거부된 메모 입력만 관찰하는 경계. 조작부 변화는 보드를 다시 그리지 않는다.
private struct GameBoardSection: View {
    let viewModel: GameViewModel

    var body: some View {
        SudokuGridView(
            values: viewModel.values,
            isGiven: viewModel.isGiven,
            pencilMarkHighlight: viewModel.pencilMarkHighlight,
            renderStates: viewModel.renderStates,
            pencilMarks: viewModel.pencilMarks,
            hintCandidatePreview: viewModel.hintCandidatePreview,
            rejectedIndices: viewModel.rejectedPencilInput.indices,
            rejectionTick: viewModel.rejectedPencilInput.tick,
            onTap: viewModel.handleTap(index:),
            onDragBegin: viewModel.handleDragBegin,
            onDragSelect: viewModel.handleDragSelect(index:)
        )
        .padding(8)
    }
}

/// 조작부 projection과 힌트 세션만 관찰하는 경계. 칸 선택 변화는 툴바·숫자패드를 다시 그리지 않는다.
private struct GameControlsSection: View {
    let viewModel: GameViewModel
    /// regular 폭 popover 크기. 배치(세로·가로)마다 가릴 수 있는 공간이 달라 호출부가 정한다.
    let hintPopoverSize: CGSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private typealias Layout = GameView.Layout

    var body: some View {
        // Observation은 **body 평가 중에 읽은** 프로퍼티만 재평가 의존성으로 등록한다.
        // hintSession을 Binding의 get 클로저와 popover content 클로저에서만 읽으면 두 클로저가
        // body 이후(그래프 갱신 시점)에 호출되므로 의존성이 등록되지 않고, 표시 전이가
        // "같은 트랜잭션에서 다른 값도 함께 바뀌어 body가 무효화된다"는 우연에 의존한다.
        // canApplyHint도 같은 이유로 읽는다. 지금은 힌트가 열려 있는 동안 보드 입력과 undo가
        // 모두 막혀 세션 수명 동안 불변이지만, 그 불변은 외부 조건에 의존한다.
        _ = viewModel.hintSession
        _ = viewModel.canApplyHint
        return VStack(spacing: 0) {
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
            // 힌트는 힌트 버튼에 붙는 시스템 popover로 띄운다. regular 폭(iPad)에서는 펼칠 방향을
            // 시스템이 남은 공간에 맞춰 고른다. 방향을 아래로 고정하면 작은 iPad에서 버튼 아래 공간이
            // 모자라 내용이 화면 밖으로 잘린다. compact 폭(iPhone)에서는 낮은 detent의 시트로 바뀐다.
            .popover(
                isPresented: hintPresentationBinding,
                attachmentAnchor: .point(Layout.hintButtonAnchor)
            ) {
                hintSurface
            }

            Spacer(minLength: 0)
                .frame(
                    minHeight: 0,
                    idealHeight: Layout.toolbarToNumberPadSpacing,
                    maxHeight: Layout.toolbarToNumberPadSpacing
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

    /// 힌트 popover(iPhone에서는 시트) 표시 바인딩.
    ///
    /// setter가 필요한 이유: popover·시트는 바깥 탭이나 드래그로 닫을 때 SwiftUI가 바인딩에
    /// false를 쓴 뒤 다시 get을 읽는다. setter가 세션을 비우지 않으면 get이 계속 true를
    /// 반환해 popover가 재표시되거나 상태가 어긋난다.
    ///
    /// true 쓰기는 무시한다. 시트 오픈 경로를 툴바 → `requestHint()` 하나로 유지해
    /// `canUseHint` 게이트를 우회하는 두 번째 진입 경로를 만들지 않는다.
    /// `dismissHint()`는 멱등이므로 닫기 버튼과 setter가 함께 호출해도 부작용이 없다.
    ///
    /// get은 캡처된 과거 값이 아니라 현재 세션을 읽는다. SwiftUI가 닫힘 트랜잭션 중에 get을
    /// 다시 읽을 때 캡처값이 `true`를 돌려주면 시트가 되살아날 수 있다. 대신 "세션이 바뀌면
    /// body가 재평가되어 이 바인딩이 새로 만들어진다"는 보장은 body에서 `hintSession`을
    /// 값으로 읽어 확보한다(body 주석 참조).
    private var hintPresentationBinding: Binding<Bool> {
        Binding(
            get: { viewModel.hintSession != nil },
            set: { isPresented in
                if !isPresented { viewModel.dismissHint() }
            }
        )
    }

    /// 힌트 시트·popover 본문. 높이를 낮게 잡아 강조된 칸이 가려질 확률을 줄인다.
    /// detent와 드래그 인디케이터는 `if let` **밖의** 항상 존재하는 컨테이너에 붙인다.
    /// 안쪽에 붙이면 세션이 먼저 비워지는 프레임에서 content가 EmptyView가 되고
    /// 시트 높이 설정이 사라져 전체 화면 모달처럼 튀는 창이 생긴다.
    private var hintSurface: some View {
        let isRegularWidth = horizontalSizeClass == .regular
        let typography = GameTypography.forWidth(horizontalSizeClass)
        return Group {
            if let session = viewModel.hintSession {
                HintBottomSheetView(
                    resolution: session.resolution,
                    page: session.page,
                    canApply: viewModel.canApplyHint,
                    canGoBack: session.canGoBack,
                    onNext: viewModel.handleHintNext,
                    onBack: viewModel.handleHintBack,
                    onApply: viewModel.handleHintApply,
                    onDismiss: viewModel.dismissHint,
                    typography: typography.hint
                )
            }
        }
        // popover는 내용 크기를 따르므로 regular 폭에서만 크기를 고정한다. 시트는 detent가 높이를 정한다.
        .frame(
            width: isRegularWidth ? hintPopoverSize.width : nil,
            height: isRegularWidth ? hintPopoverSize.height : nil
        )
        .presentationDetents([.height(Layout.hintSurfaceHeight)])
        .presentationDragIndicator(.visible)
        .presentationCompactAdaptation(.sheet)
    }
}

/// 득점·오답 플로팅 피드백, 힌트 불가 토스트, 햅틱만 관찰하는 경계.
/// 입력마다 바뀌는 피드백 이벤트가 화면 전체를 다시 조립하지 않게 한다.
private struct GameFeedbackLayer: View {
    let viewModel: GameViewModel
    @Environment(AppSettings.self) private var settings

    var body: some View {
        ZStack(alignment: .top) {
            // 득점("+N")·오답 감산("−N") 플로팅 피드백. 메모리 전용 이벤트가 트리거라
            // undo/복원에서 재생되지 않는다.
            ScoreDeltaOverlay(event: viewModel.gameplayFeedback)
            // 힌트 제공 불가(unavailable) 중립 토스트(5-2). 힌트는 차감되지 않는다.
            HintToastOverlay(tick: viewModel.hintUnavailableTick)
        }
        // ViewModel은 의미 이벤트만 발행하고, 플랫폼 피드백 종류와 사용자 설정은 View가 소유한다.
        .sensoryFeedback(trigger: viewModel.gameplayFeedback) { _, event in
            guard settings.hapticEnabled else { return nil }
            switch event.kind {
            case .invalidAction, .incorrectEntry:
                return .warning
            case .mistakeLimitReached:
                return .error
            case .scoreGain:
                return .success
            }
        }
    }
}

#if DEBUG
    #Preview("게임") {
        let repository = GamePreviewStore()
        GameView(
            initialState: .preview,
            progressStore: repository,
            recordStore: repository,
            numberHighlightEnabled: true
        )
        .environment(AppSettings.transient())
    }

    @MainActor
    private final class GamePreviewStore: LocalGameProgressStore, LocalGameRecordStore {
        func loadProgresses() throws -> RestoredGameProgresses {
            RestoredGameProgresses(active: nil, terminal: [])
        }

        func saveProgress(_ state: GameState) throws {}
        func discardActiveProgresses() throws {}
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
