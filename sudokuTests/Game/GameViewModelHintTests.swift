// GameViewModelHintTests.swift
// sudokuTests
//
// 5단계 힌트 시스템의 ViewModel 계약.
//
// 비동기 seam에 대한 메모:
// `requestHint()`는 `hintTask`에 Task를 보관하고 그 안에서 `Task.detached`로 엔진을 돌린다.
// 이 테스트 스위트는 `@MainActor`이므로
//   requestHint() → (동기 코드) → await model.hintTask?.value
// 순서가 결정적이다. requestHint() 반환 직후의 동기 코드는 MainActor를 놓지 않으므로
// 해석 결과가 MainActor로 복귀하기 **전에** 반드시 실행된다.
// 따라서 sleep이나 polling 없이 경합·취소·중복 탭을 단정할 수 있고,
// 테스트를 위해 생산 코드에 resolver 주입 지점을 만들지 않는다.

import Foundation
import Testing

@testable import sudoku

@MainActor
struct GameViewModelHintTests {

    // MARK: - 소모 정책

    /// 힌트는 **시트가 열리는 순간** 1개 소모한다. 잔여가 0이면 다시 열 수 없다.
    ///
    /// 픽스처는 잔여가 정확히 1개인 상태에서 시작한다(`hintsUsed = allowance - 1`).
    /// 지급량 상수를 하드코딩하지 않는 이유: "1개만 소모한다"와 "잔여 0이면 재오픈이 막힌다"는
    /// 두 단정이 `freeHintAllowance` 값과 독립이어야 한다. 상수를 적어두면 지급량을 바꿀 때마다
    /// 이 테스트가 정책 변경을 회귀로 오보한다.
    @Test func openingHintConsumesExactlyOneFreeHintAndBlocksReopen() async {
        let repo = FakeHintStore()
        var state = Self.singleEmptyCellState()
        state.hintsUsed = GameState.freeHintAllowance - 1
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        #expect(model.hintCount == 1)
        #expect(model.canUseHint)

        model.requestHint()
        await model.hintTask?.value

        #expect(model.state.hintsUsed == GameState.freeHintAllowance)
        #expect(model.hintCount == 0)
        #expect(model.hintSession != nil)
        #expect(!model.isResolvingHint)
        let firstTask = model.hintTask

        // 시트를 닫아도 잔여는 0이므로 재오픈이 게이트에서 막힌다.
        model.dismissHint()
        #expect(!model.canUseHint)
        model.requestHint()
        // 게이트에서 막혔으므로 새 Task가 만들어지지 않는다. 여기서 `await model.hintTask?.value`를
        // 쓰면 이미 끝난 첫 Task를 기다리는 공허한 표현이 되므로 교체되지 않았음을 직접 단정한다.
        #expect(model.hintTask == firstTask)
        #expect(!model.isResolvingHint)
        #expect(model.state.hintsUsed == GameState.freeHintAllowance)
        #expect(model.hintSession == nil)
    }

    /// 보드가 꽉 차 공개할 빈 칸이 없으면 보여줄 것이 없다 → 미소모, 그리고 **회복 가능**.
    ///
    /// 픽스처는 생산 코드로 **도달 가능한** 조합이어야 한다(라운드 3 리뷰 반영).
    /// "빈 칸 없음 + 값이 전부 정답 + 미완료"는 존재하지 않는 상태다 — `input()`이 마지막 칸을
    /// 정답으로 채우면 즉시 `isCompleted`를 세운다. 실제로 이 경로를 만드는 조합은
    /// **오답 제한 없음 + 마지막 빈 칸을 오답으로 채움**이고, 그것이 문서·REQUIREMENTS가
    /// 적어 둔 재현 조건이다. 미소모의 의미(오답을 지우면 힌트가 다시 동작한다 = 결론 C의
    /// 핵심 근거)도 같은 테스트에서 함께 확인한다.
    @Test func unavailableResolutionDoesNotConsumeHintAndRecoversAfterErase() async {
        let repo = FakeHintStore()
        var state = Self.state(emptyIndices: [2])
        // 마지막 빈 칸을 오답으로 채운다 → 빈 칸 0개 + 오답 1개 + 미완료.
        state.values[2] = state.solutionBoard[2] == 9 ? 1 : state.solutionBoard[2] + 1
        state.selectedIndices = [2]
        // 오답 제한이 켜져 있으면 세 번째 오답에서 판이 실패로 끝나 힌트 게이트가 닫힌다.
        // 제한 없음 설정(REQUIREMENTS 04절)이 이 상태를 실제로 만든다.
        state.mistakeLimit = nil
        let model = GameViewModel(
            initialState: state, progressStore: repo, recordStore: repo)
        #expect(model.state.isCompleted == false)
        #expect(model.state.isFailed == false)
        #expect(model.state.values.contains(nil) == false)
        #expect(model.state.errorIndices == [2])

        model.requestHint()
        await model.hintTask?.value

        #expect(model.state.hintsUsed == 0)
        #expect(model.hintCount == GameState.freeHintAllowance)
        #expect(model.hintSession == nil)
        #expect(!model.isResolvingHint)
        #expect(model.canUseHint)
        // 무반응으로 끝나지 않도록 틱을 올린다(GameView가 햅틱 + 아이콘 튐으로 알린다).
        #expect(model.hintUnavailableTick == 1)

        // 미소모이므로 회복 가능하다: 오답을 지우면 같은 판에서 힌트가 그대로 다시 동작한다.
        model.handleErase()
        #expect(model.state.values[2] == nil)

        model.requestHint()
        await model.hintTask?.value

        #expect(model.hintSession != nil)
        #expect(model.state.hintsUsed == 1)
        // 두 번째 요청은 정상 오픈이므로 틱이 더 오르지 않는다.
        #expect(model.hintUnavailableTick == 1)
    }

    /// 정상적으로 시트가 열린 경우에는 "힌트 없음" 틱이 올라가지 않는다.
    @Test func successfulHintDoesNotRaiseUnavailableTick() async {
        let repo = FakeHintStore()
        let model = GameViewModel(
            initialState: Self.singleEmptyCellState(), progressStore: repo, recordStore: repo)

        model.requestHint()
        await model.hintTask?.value

        #expect(model.hintSession != nil)
        #expect(model.hintUnavailableTick == 0)
    }

    /// 해석 중 연속 탭은 두 번째 요청이 `isResolvingHint`에 막혀 소모가 1회로 유지된다.
    @Test func repeatedTapWhileResolvingConsumesOnlyOneHint() async {
        let repo = FakeHintStore()
        let model = GameViewModel(
            initialState: Self.singleEmptyCellState(), progressStore: repo, recordStore: repo)

        model.requestHint()
        #expect(model.isResolvingHint)
        let firstTask = model.hintTask
        #expect(!model.canUseHint)  // 해석 중이므로 게이트가 닫혀 있다.
        model.requestHint()  // 막힌다 → hintTask가 교체되지 않는다.
        #expect(model.hintTask == firstTask)

        await model.hintTask?.value
        #expect(model.state.hintsUsed == 1)
    }

    // MARK: - 경합 / 취소

    /// 해석 중 보드가 바뀌면(플레이어 입력) 결과를 폐기하고 소모하지 않는다.
    @Test func boardChangedDuringResolutionDiscardsResultWithoutConsuming() async {
        let repo = FakeHintStore()
        var state = Self.state(emptyIndices: [2, 3])
        state.selectedIndices = [2]
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.requestHint()
        // 해석 중에는 시트가 아직 없으므로 입력이 허용된다. 이 입력이 요청 시점 보드를 무효화한다.
        model.handleNumberTap(number: model.state.solutionBoard[2])
        await model.hintTask?.value

        #expect(model.state.hintsUsed == 0)
        #expect(model.hintSession == nil)
        #expect(model.canUseHint)
        // 경합 폐기는 플레이어 자신의 입력이 원인이고 그 입력이 이미 피드백을 주므로
        // "힌트 없음" 경고를 덧붙이지 않는다.
        #expect(model.hintUnavailableTick == 0)
    }

    /// 화면 이탈(`handleDisappear`) 후 결과가 도착해도 소모하지 않는다.
    @Test func cancelledHintResolutionDoesNotConsumeOrOpenSheet() async {
        let repo = FakeHintStore()
        let model = GameViewModel(
            initialState: Self.singleEmptyCellState(), progressStore: repo, recordStore: repo)

        model.requestHint()
        // 취소 전에 실제 hint worker를 잡아 완료까지 기다린다.
        // 취소 후 model.hintTask를 읽어 기다리면 nil을 기다리는 무동작이 되고,
        // "결과가 도착해도 소모하지 않는다"를 실제로 확인하지 못한다.
        let task = model.hintTask
        model.handleDisappear()
        #expect(!model.isResolvingHint)
        #expect(model.hintTask == nil)

        await task?.value

        #expect(model.state.hintsUsed == 0)
        #expect(model.hintSession == nil)
        #expect(!model.isResolvingHint)
    }

    // MARK: - 시트가 열려 있는 동안의 차단

    @Test func openHintSheetBlocksBoardInputAndUndo() async {
        let repo = FakeHintStore()
        var state = Self.state(emptyIndices: [2, 3])
        state.selectedIndices = [3]
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        // undo 스택을 하나 쌓아 둔다.
        model.handleNumberTap(number: model.state.solutionBoard[3])
        #expect(model.canUndo)

        model.requestHint()
        await model.hintTask?.value
        #expect(model.hintSession != nil)

        let before = model.state
        model.handleTap(index: 2)
        model.handleNumberTap(number: 5)
        model.handleErase()
        model.handleTogglePencil()
        model.handleDragBegin()
        model.handleDragSelect(index: 4)
        model.handleNumberLongPress(number: 6)
        #expect(model.state == before)
        #expect(!model.canUndo)

        model.handleUndo()
        #expect(model.state == before)
    }

    /// 시트를 닫으면 노란 강조가 사라진다. `dismissHint()`는 멱등이다.
    @Test func dismissClearsHintHighlightAndIsIdempotent() async {
        let repo = FakeHintStore()
        let model = GameViewModel(
            initialState: Self.singleEmptyCellState(), progressStore: repo, recordStore: repo)

        model.requestHint()
        await model.hintTask?.value
        #expect(model.state.hintHighlight.isEmpty == false)

        model.dismissHint()
        #expect(model.hintSession == nil)
        #expect(model.state.hintHighlight.isEmpty == true)

        let saves = repo.savedStates.count
        model.dismissHint()  // 두 번째 호출은 아무 일도 하지 않는다.
        #expect(model.hintSession == nil)
        #expect(repo.savedStates.count == saves)
    }

    /// 힌트 오픈은 선택만 비우고 숫자 강조는 유지한다.
    @Test func openingHintClearsSelectionButKeepsNumberHighlight() async {
        let repo = FakeHintStore()
        var state = Self.singleEmptyCellState()
        state.selectedIndices = [1]
        state.highlightedNumber = 3
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.requestHint()
        await model.hintTask?.value

        #expect(model.state.selectedIndices.isEmpty == true)
        #expect(model.state.highlightedNumber == 3)
    }

    // MARK: - 페이지 전이

    /// 논리 기법에는 근거 페이지가 있으므로 3페이지를 순서대로 지난다(5-1단계).
    @Test func sessionStartsOnPrinciplePageAndTransitionsBothWays() async {
        let repo = FakeHintStore()
        let model = GameViewModel(
            initialState: Self.singleEmptyCellState(), progressStore: repo, recordStore: repo)

        model.requestHint()
        await model.hintTask?.value
        #expect(model.hintSession?.page == .principle)
        #expect(model.hintSession?.hasEvidence == true)
        #expect(model.hintSession?.canGoBack == false)
        #expect(model.hintSession?.canGoNext == true)

        model.handleHintNext()
        #expect(model.hintSession?.page == .evidence)
        #expect(model.hintSession?.canGoBack == true)

        model.handleHintNext()
        #expect(model.hintSession?.page == .conclusion)
        #expect(model.hintSession?.canGoNext == false)

        // 마지막 페이지에서 next는 무동작이다(존재하지 않는 페이지로 넘어가지 않는다).
        model.handleHintNext()
        #expect(model.hintSession?.page == .conclusion)

        model.handleHintBack()
        #expect(model.hintSession?.page == .evidence)
        model.handleHintBack()
        #expect(model.hintSession?.page == .principle)
        // 첫 페이지에서 back도 무동작이다.
        model.handleHintBack()
        #expect(model.hintSession?.page == .principle)

        // 세션이 없으면 전이는 무동작이다.
        model.dismissHint()
        model.handleHintNext()
        #expect(model.hintSession == nil)
    }

    /// 정답 공개 경로는 근거가 없으므로 2페이지로 흐른다.
    /// 근거 페이지를 건너뛰는 것이 뷰의 분기가 아니라 전이 규칙의 결과임을 고정한다.
    @Test func revealSessionSkipsEvidencePage() async {
        let repo = FakeHintStore()
        var state = Self.state(emptyIndices: [40, 41])
        // 오답을 하나 넣으면 논리 경로가 막히고 reveal로 강등된다.
        state.values[41] = state.solutionBoard[41] == 9 ? 1 : state.solutionBoard[41] + 1
        state.mistakeLimit = nil
        let model = GameViewModel(
            initialState: state, progressStore: repo, recordStore: repo)

        model.requestHint()
        await model.hintTask?.value

        guard case .reveal = model.hintSession?.resolution else {
            Issue.record("정답 공개를 기대했지만 \(String(describing: model.hintSession?.resolution))")
            return
        }
        #expect(model.hintSession?.hasEvidence == false)
        #expect(model.hintSession?.page == .principle)

        model.handleHintNext()
        #expect(model.hintSession?.page == .conclusion)
        model.handleHintBack()
        #expect(model.hintSession?.page == .principle)
    }

    /// 세션이 대상과 근거를 역할별로 나눠 갖는다. 두 집합은 겹치지 않는다(대상 우선).
    @Test func hintHighlightSplitsTargetAndEvidence() async {
        let repo = FakeHintStore()
        let model = GameViewModel(
            initialState: Self.singleEmptyCellState(), progressStore: repo, recordStore: repo)

        model.requestHint()
        await model.hintTask?.value

        let highlight = model.state.hintHighlight
        #expect(highlight.targetIndices == [40])
        #expect(highlight.evidenceIndices.isEmpty == false)
        #expect(highlight.evidenceIndices.contains(40) == false)
        // 렌더 상태도 두 역할로 갈린다.
        #expect(model.renderStates[40] == .hintTarget)
        let evidenceIndex = highlight.evidenceIndices.min()
        #expect(evidenceIndex != nil)
        if let evidenceIndex {
            #expect(model.renderStates[evidenceIndex] == .hintEvidence)
        }
    }

    // MARK: - 적용 3종

    /// placement 기법: 연필 모드가 켜져 있어도 확정 숫자를 채운다.
    @Test func applyingPlacementFillsConfirmedValueEvenInPencilMode() async {
        let repo = FakeHintStore()
        var state = Self.singleEmptyCellState()
        state.inputMode = .pencil
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.requestHint()
        await model.hintTask?.value
        guard case .logical(let step) = model.hintSession?.resolution else {
            Issue.record("논리 단계를 기대했지만 \(String(describing: model.hintSession?.resolution))")
            return
        }
        #expect(step.isPlacement)
        #expect(model.canApplyHint)

        model.handleHintApply()

        #expect(model.state.values[40] == model.state.solutionBoard[40])
        #expect(model.state.pencilMarks[40].isEmpty == true)
        #expect(model.state.mistakeCount == 0)
        // 적용 후 시트는 닫히고 강조도 사라진다.
        #expect(model.hintSession == nil)
        #expect(model.state.hintHighlight.isEmpty == true)
        // 연필 모드 자체는 유지된다(적용은 모드 전환이 아니다).
        #expect(model.state.inputMode.isPencil == true)
    }

    /// reveal fallback: 오답이 남은 보드에서는 정답 한 칸을 공개하고 적용하면 그 칸이 채워진다.
    @Test func applyingRevealFillsSolutionValue() async {
        let repo = FakeHintStore()
        var state = Self.state(emptyIndices: [2, 3])
        // 3번 칸에 오답을 남겨 논리 경로를 막는다(mistakeCount는 fixture로 직접 세팅).
        state.values[3] = state.solutionBoard[3] == 9 ? 1 : state.solutionBoard[3] + 1
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.requestHint()
        await model.hintTask?.value
        guard case .reveal(let reveal) = model.hintSession?.resolution else {
            Issue.record("정답 공개를 기대했지만 \(String(describing: model.hintSession?.resolution))")
            return
        }
        // 오답 위치(3)를 지목하지 않는다.
        #expect(reveal.index == 2)
        #expect(model.canApplyHint)

        model.handleHintApply()
        #expect(model.state.values[2] == model.state.solutionBoard[2])
        #expect(model.hintSession == nil)
    }

    /// elimination 기법: 값을 채우지 않고 플레이어의 기존 메모에서 지정 후보만 지운다.
    /// elimination 기법 적용(5-2): 메모가 **있는** 칸은 지정 후보만 지우고, 값은 채우지 않는다.
    @Test func applyingEliminationRemovesFromExistingPencilMarks() async {
        let repo = FakeHintStore()
        var state = Self.xWingState()
        state.pencilMarks[50] = [4, 7]
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.requestHint()
        await model.hintTask?.value
        guard case .logical(let step) = model.hintSession?.resolution else {
            Issue.record("논리 단계를 기대했지만 \(String(describing: model.hintSession?.resolution))")
            return
        }
        #expect(!step.isPlacement)
        #expect(model.canApplyHint)

        model.handleHintApply()

        // 메모가 있던 칸은 지정 후보(4)만 빠진다.
        #expect(model.state.pencilMarks[50] == [7])
        #expect(model.state.appliedHintEliminations[50].contains(4))
        // 값은 채우지 않는다.
        #expect(model.state.values[50] == nil)
        #expect(model.hintSession == nil)

        // 되돌리면 지운 메모와 엔진 누적이 함께 복원된다.
        model.handleUndo()
        #expect(model.state.pencilMarks[50] == [4, 7])
        #expect(model.state.appliedHintEliminations[50].isEmpty)
        // undo는 힌트 소모와 강조를 되살리지 않는다.
        #expect(model.state.hintsUsed == 1)
        #expect(model.state.hintHighlight.isEmpty == true)
    }

    /// 5-2: 메모가 **없는** 제거 대상 칸도 적용할 수 있다. 적용하면 그 칸의 유효 후보를 먼저
    /// 채운 뒤 지정 후보를 지운다(객관적 사실을 드러낼 뿐 플레이어 추론을 대신하지 않는다).
    @Test func applyingEliminationFillsEmptyCellWithCandidatesThenRemoves() async {
        let repo = FakeHintStore()
        // 어떤 칸에도 메모를 적지 않았다.
        let model = GameViewModel(initialState: Self.xWingState(), progressStore: repo, recordStore: repo)

        model.requestHint()
        await model.hintTask?.value
        guard case .logical(let step) = model.hintSession?.resolution else {
            Issue.record("논리 단계를 기대했지만 \(String(describing: model.hintSession?.resolution))")
            return
        }
        #expect(!step.isPlacement)
        // 메모가 없어도 적용 가능하다(이전 "적용 불가" 계약을 5-2가 대체).
        #expect(model.canApplyHint)

        // 제거 대상 칸 하나와 그 칸에서 지워지는 값·유효 후보를 집는다.
        guard let elimination = step.eliminations.first else {
            Issue.record("elimination을 기대했지만 비어 있다")
            return
        }
        let index = elimination.index
        let removed = Set(elimination.values)
        let candidates = Set(elimination.cellCandidates)
        #expect(!candidates.isEmpty)
        #expect(removed.isSubset(of: candidates))

        let before = model.state
        model.handleHintApply()

        // 빈 칸이 유효 후보로 채워진 뒤 제거 대상만 빠진 상태가 된다.
        #expect(model.state.pencilMarks[index] == candidates.subtracting(removed))
        // 값은 채우지 않는다.
        #expect(model.state.values[index] == nil)
        #expect(model.hintSession == nil)

        #expect(model.state.appliedHintEliminations[index].isSuperset(of: removed))

        // 채움 + 제거 + 엔진 기록이 한 BoardEdit이라 undo 한 번에 적용 전으로 되돌아간다.
        model.handleUndo()
        #expect(model.state.pencilMarks == before.pencilMarks)
        #expect(model.state.appliedHintEliminations == before.appliedHintEliminations)
        // undo는 힌트 소모를 되살리지 않는다.
        #expect(model.state.hintsUsed == 1)
    }

    /// 실기기에서 관측한 Naked Pair 보드의 직접 회귀 테스트.
    ///
    /// 힌트 미리보기에는 R6C6의 6과 R6C9의 2가 보이지만, 미리보기는 실제 메모를 덮어
    /// 그리므로 저장 메모에 두 숫자가 있다는 뜻은 아니다. 두 칸에 제거 대상이 빠진 부분
    /// 메모가 있으면 예전 구현은 지울 것이 없어 Apply를 무동작으로 처리했다.
    @Test func applyingObservedNakedPairWithPartialNotesAdvancesNextHint() async {
        let repo = FakeHintStore()
        var state = Self.observedNakedPairState()
        // R6C6(index 50)에는 6이, R6C9(index 53)에는 2가 없는 부분 메모를 재현한다.
        state.pencilMarks[50] = [3, 5]
        state.pencilMarks[53] = [3, 5]
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.requestHint()
        await model.hintTask?.value
        guard case .logical(let first) = model.hintSession?.resolution else {
            Issue.record("논리 단계를 기대했지만 \(String(describing: model.hintSession?.resolution))")
            return
        }
        #expect(first.technique == .nakedPair)
        #expect(first.eliminations.contains { $0.index == 50 && $0.values == [6] })
        #expect(first.eliminations.contains { $0.index == 53 && $0.values == [2] })
        #expect(model.hintCandidatePreview[50]?.removed == [6])
        #expect(model.hintCandidatePreview[53]?.removed == [2])

        model.handleHintApply()

        #expect(model.hintSession == nil)
        #expect(model.hintCandidatePreview.isEmpty)
        #expect(model.state.pencilMarks[50] == [3, 5])
        #expect(model.state.pencilMarks[53] == [3, 5])
        #expect(model.state.appliedHintEliminations[50].contains(6))
        #expect(model.state.appliedHintEliminations[53].contains(2))

        model.requestHint()
        await model.hintTask?.value
        guard case .logical(let second) = model.hintSession?.resolution else {
            Issue.record("다음 논리 단계를 기대했지만 \(String(describing: model.hintSession?.resolution))")
            return
        }
        #expect(
            second.eliminations.contains { elimination in
                (elimination.index == 50 && elimination.values.contains(6))
                    || (elimination.index == 53 && elimination.values.contains(2))
            } == false)
    }

    // MARK: - 저장 지점

    /// elimination 적용의 저장은 `dismissHint()` 한 곳이 소유한다.
    /// applyHintEliminations가 따로 저장하면 같은 행에 연속 2회 쓴다.
    @Test func applyingEliminationPersistsExactlyOnceThroughDismiss() async {
        let repo = FakeHintStore()
        var state = Self.xWingState()
        state.pencilMarks[50] = [4, 7]
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.requestHint()
        await model.hintTask?.value
        let savesAfterOpen = repo.savedStates.count

        model.handleHintApply()

        #expect(repo.savedStates.count == savesAfterOpen + 1)
        // 마지막으로 저장된 스냅샷은 메모 제거와 강조 비움을 모두 담는다.
        #expect(repo.savedStates.last?.pencilMarks[50] == [7])
        #expect(repo.savedStates.last?.hintHighlight.isEmpty == true)
        #expect(repo.savedStates.last?.hintsUsed == 1)
    }

    /// 화면 이탈(`handleDisappear`)은 해석 Task만 취소하고 **열린 세션은 유지한다.**
    ///
    /// 라운드 3 리뷰로 뒤집은 계약이다. 이 함수의 호출 지점은 `GameView`의 `.onDisappear`
    /// 하나이고, SwiftUI가 시트 표시나 일시적 teardown(탭 전환 등)에서 presenter에게
    /// `onDisappear`를 전달하는 조합이 있으면 여기서 세션을 닫는 구현은 시트가 뜨는 즉시
    /// 스스로 닫히게 만든다 — 사용자에게는 힌트 기능 전체가 무동작이고 무료 힌트만 사라진다.
    /// 세션을 남기는 쪽에는 대응하는 손실이 없다(메모리 전용 상태이므로 화면이 실제로
    /// 사라지면 세션도 함께 사라지고, 일시적 teardown이면 복귀 시 그대로 다시 보인다).
    /// "세션 없는 강조가 살아나지 않는다"의 실질 보증은 아래 복원 정규화다.
    @Test func leavingScreenKeepsHintSessionAndRestoreClearsDanglingHighlight() async throws {
        let repo = FakeHintStore()
        let model = GameViewModel(
            initialState: Self.state(emptyIndices: [40, 41]), progressStore: repo, recordStore: repo)

        model.requestHint()
        await model.hintTask?.value
        #expect(model.state.hintHighlight.isEmpty == false)

        model.handleDisappear()

        #expect(model.hintSession != nil)
        #expect(model.state.hintHighlight.isEmpty == false)
        #expect(model.hintTask == nil)
        #expect(!model.isResolvingHint)

        let saved = try #require(repo.savedStates.last)
        // 소모는 되돌리지 않는다.
        #expect(saved.hintsUsed == 1)
        // 강조가 남은 GameState를 그대로 복원해도 normalizedRestoredState가 비운다.
        // 5-1단계 이후 이 경로는 **인메모리**다 — `GameStateSnapshot`에는 강조 필드가 없으므로
        // 디스크를 거치면 강조가 애초에 실리지 않는다(FakeHintStore는 GameState를 그대로 보관).
        let restored = GameViewModel(
            initialState: saved, progressStore: FakeHintStore(), recordStore: FakeHintStore())
        #expect(restored.state.hintHighlight.isEmpty == true)
        #expect(restored.hintSession == nil)
        #expect(restored.state.hintsUsed == 1)
    }

    /// "세션 없는 힌트 강조"가 담긴 `GameState`로 복원해도 강조가 비워진다.
    ///
    /// 5-1단계에서 이 정규화가 지키는 대상이 바뀌었다. 저장 포맷(v3)이 강조를 더는 인코딩하지
    /// 않으므로 **디스크 잔류물 가드로서는 죽은 코드**다. 그러나
    /// `GameViewModel(initialState:)`는 `GameState`를 그대로 받으므로 인메모리 공급자에 대한
    /// **입력 계약** 가드로 살아 있고, 이 테스트가 그 계약을 직접 고정한다.
    /// `hintsUsed`는 판 단위 누적값이므로 정규화 대상이 아니다.
    @Test func restoredStateNormalizationClearsDanglingHintHighlight() {
        var restored = Self.state(emptyIndices: [40, 41])
        restored.hintHighlight = HintHighlight(targetIndices: [40], evidenceIndices: [41])
        // 지급량을 모두 쓴 상태로 복원한다. `!canUseHint`가 확인하려는 것은
        // "정규화가 소모를 되돌리지 않는다"이므로 잔여가 0이어야 의미가 있고,
        // 지급량 상수를 하드코딩하면 정책 변경이 회귀로 오보된다.
        restored.hintsUsed = GameState.freeHintAllowance

        let model = GameViewModel(
            initialState: restored, progressStore: FakeHintStore(), recordStore: FakeHintStore())

        #expect(model.state.hintHighlight.isEmpty == true)
        #expect(model.hintSession == nil)
        // 소모는 유지된다 — 강조만 표시 상태이고 hintsUsed는 판 단위 누적값이다.
        #expect(model.state.hintsUsed == GameState.freeHintAllowance)
        #expect(!model.canUseHint)
    }

    // MARK: - 메모 무영향 (결론 A)

    /// 힌트 결정은 플레이어의 연필 메모를 근거로 삼지 않는다.
    /// `HintEngine.resolve`의 시그니처에 pencilMarks가 없다는 타입 경계가 1차 보장이고,
    /// 이 테스트는 ViewModel 경로에서도 메모가 결과에 새지 않음을 행동으로 단정한다.
    /// (메모를 근거로 쓰면 메모를 적지 않은 플레이어가 힌트를 받지 못하거나,
    ///  잘못 지운 메모가 힌트를 오답으로 유도할 수 있다.)
    @Test func pencilMarksDoNotChangeTheResolution() async {
        let bare = GameViewModel(
            initialState: Self.xWingState(), progressStore: FakeHintStore(),
            recordStore: FakeHintStore())
        bare.requestHint()
        await bare.hintTask?.value

        // 같은 보드에 메모만 잔뜩 적어 둔다. 일부러 힌트가 지목할 후보와 무관한 값도 섞는다.
        var annotated = Self.xWingState()
        annotated.pencilMarks[50] = [4, 7]
        annotated.pencilMarks[59] = [1, 2, 9]
        annotated.pencilMarks[0] = [3]
        let withMarks = GameViewModel(
            initialState: annotated, progressStore: FakeHintStore(), recordStore: FakeHintStore())
        withMarks.requestHint()
        await withMarks.hintTask?.value

        #expect(bare.hintSession?.resolution == withMarks.hintSession?.resolution)
        #expect(bare.state.hintHighlight == withMarks.state.hintHighlight)
        // 5-2: 메모 유무와 무관하게 둘 다 적용 가능하다(메모 없는 칸은 적용 시 유효 후보를
        // 채운 뒤 지운다). 메모는 여전히 '결정'에 영향을 주지 않는다 — 위 resolution 동일성이 보장.
        #expect(bare.canApplyHint)
        #expect(withMarks.canApplyHint)
    }

    // MARK: - undo 범위 (BoardEdit)

    /// 힌트 적용(placement)을 undo하면 보드만 돌아가고 소모한 힌트는 돌아오지 않는다.
    /// 잔여 1개에서 시작해 소모 뒤 잔여 0·게이트 닫힘까지 함께 확인한다
    /// (지급량 상수와 독립적으로 성립하도록 `freeHintAllowance` 기준으로 단정한다).
    @Test func undoingAppliedHintDoesNotRefundTheHint() async {
        let repo = FakeHintStore()
        // 빈 칸을 둘 남긴다. 하나만 남기면 적용이 판을 완료시켜 canUndo가 꺼지고
        // 검증하려는 "undo가 힌트를 환불하지 않는다"를 확인할 수 없다.
        var state = Self.state(emptyIndices: [40, 41])
        state.hintsUsed = GameState.freeHintAllowance - 1
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.requestHint()
        await model.hintTask?.value
        model.handleHintApply()
        #expect(model.state.values[40] != nil)

        model.handleUndo()

        #expect(model.state.values[40] == nil)
        #expect(model.state.hintsUsed == GameState.freeHintAllowance)
        #expect(model.hintCount == 0)
        #expect(!model.canUseHint)
    }

    // MARK: - 픽스처

    /// 40번 칸만 비어 있는 보드. HintEngine은 naked single placement를 제시한다.
    private static func singleEmptyCellState() -> GameState {
        state(emptyIndices: [40])
    }

    private static func state(emptyIndices: Set<Int>) -> GameState {
        let solution = solvedValues()
        let puzzle = solution.enumerated().map {
            emptyIndices.contains($0.offset) ? nil : Optional($0.element)
        }
        return GameState(
            puzzleID: "hint-fixture",
            requestedDifficulty: .easy,
            difficulty: .easy,
            puzzleBoard: puzzle,
            solutionBoard: solution,
            isGiven: puzzle.map { $0 != nil },
            requiresGuessing: false
        )
    }

    private static func solvedValues() -> [Int] {
        (0..<81).map { index in
            let row = index / 9
            let column = index % 9
            return ((row * 3 + row / 3 + column) % 9) + 1
        }
    }

    /// SolverTests의 X-Wing 픽스처. 첫 논리 단계가 후보 제거만 하는 기법이다.
    /// given 값이 모두 정답과 일치하므로 HintEngine의 오답 강등 경로를 타지 않는다.
    private static func xWingState() -> GameState {
        let raw = "200039675000060492690702831406020000102980006930600120000090260520306010069210503"
        let puzzle: [Int?] = Array(raw).map { $0 == "0" ? nil : Int(String($0)) }
        let board = Board(cells: puzzle.map { Cell(value: $0, isGiven: $0 != nil) })
        // 고정 fixture이므로 취소·실패 가능성이 없다. try!는 이 전제를 명시한다
        // (Solver.solve가 6-3a에서 throwing으로 전환됐다).
        let (result, solved) = try! Solver.solve(board: board)
        precondition(result == .solved, "X-Wing 픽스처는 풀 수 있어야 한다")
        let solution = solved!.cells.map { $0.value! }
        return GameState(
            puzzleID: "hint-xwing-fixture",
            requestedDifficulty: .hard,
            difficulty: .hard,
            puzzleBoard: puzzle,
            solutionBoard: solution,
            isGiven: puzzle.map { $0 != nil },
            requiresGuessing: false
        )
    }

    /// 2026-10-08 실기기 스크린샷의 확정 숫자를 그대로 옮긴 Naked Pair fixture.
    /// 첫 힌트는 R6C6의 6과 R6C9의 2를 제거한다.
    private static func observedNakedPairState() -> GameState {
        let raw = "402730600083014700070090034300002047057040000804170900749361050000409376030007419"
        let solutionRaw = "492735681583614792176298534361952847957846123824173965749361258215489376638527419"
        let puzzle: [Int?] = Array(raw).map { $0 == "0" ? nil : Int(String($0)) }
        let solution = Array(solutionRaw).compactMap { Int(String($0)) }
        return GameState(
            puzzleID: "observed-naked-pair-fixture",
            requestedDifficulty: .hard,
            difficulty: .hard,
            puzzleBoard: puzzle,
            solutionBoard: solution,
            isGiven: puzzle.map { $0 != nil },
            requiresGuessing: false
        )
    }
}

// MARK: - Fake

/// 힌트 테스트용 저장소 스텁. 저장 호출만 기록한다.
@MainActor
private final class FakeHintStore: LocalGameProgressStore, LocalGameRecordStore {
    var savedStates: [GameState] = []
    var deletedPuzzleIDs: [String] = []
    var recordedStates: [CompletedGameRecord] = []

    func loadProgresses() throws -> RestoredGameProgresses {
        RestoredGameProgresses(active: savedStates.last, terminal: [])
    }

    func saveProgress(_ state: GameState) throws { savedStates.append(state) }

    func discardActiveProgresses() throws {
        savedStates.removeAll { !$0.isCompleted && !$0.isFailed }
    }

    func deleteProgress(attemptID: String) throws { deletedPuzzleIDs.append(attemptID) }

    func save(_ record: CompletedGameRecord) throws { recordedStates.append(record) }

    func fetchAll() throws -> [CompletedGameRecord] { recordedStates }
}
