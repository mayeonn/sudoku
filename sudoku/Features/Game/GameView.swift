// GameView.swift
// sudoku
//
// 게임 플레이 화면의 조립 지점. 게임 규칙은 GameViewModel이 소유한다.

import Combine
import SwiftData
import SwiftUI

struct GameView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: GameViewModel
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(
        requestedDifficulty: Difficulty = .easy,
        restoredState: GameState? = nil,
        repository: any GameProgressRepository,
        errorMode: AppSettings.ErrorMode = .immediate,
        errorLimitEnabled: Bool = true,
        userID: String? = nil,
        puzzleFactory: @escaping @Sendable (Difficulty) throws -> GeneratedPuzzle = { try PuzzleGenerator.generate(difficulty: $0) }
    ) {
        _viewModel = State(
            initialValue: GameViewModel(
                requestedDifficulty: requestedDifficulty,
                restoredState: restoredState,
                repository: repository,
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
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
                        onNext: viewModel.handleHintNext,
                        onBack: viewModel.handleHintBack,
                        onApply: viewModel.handleHintApply,
                        onDismiss: viewModel.dismissHint
                    )
                }
            }
            .presentationDetents([.height(280), .medium])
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

    private var portraitLayout: some View {
        VStack(spacing: 0) {
            headerSection
            gridSection
                .layoutPriority(1)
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
        GameHeaderView(
            score: 0,
            mistakeCount: viewModel.mistakeCount,
            mistakeLimit: viewModel.mistakeLimit,
            elapsedTimeText: viewModel.elapsedTimeText
        )
    }

    private var gridSection: some View {
        SudokuGridView(
            values: viewModel.values,
            isGiven: viewModel.isGiven,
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
                pinnedNumber: viewModel.fixedMode.fixedNumber,
                onTap: viewModel.handleNumberTap(number:),
                onLongPress: viewModel.handleNumberLongPress(number:)
            )
        }
        .padding(.vertical, 8)
    }
}

#Preview {
    let container = try! ModelContainer(
        for: PuzzleProgress.self,
        GameRecord.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
    GameView(repository: SwiftDataGameProgressRepository(context: container.mainContext))
        .environment(AppSettings())
}
