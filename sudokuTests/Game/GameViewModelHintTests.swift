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
    @Test func openingHintConsumesExactlyOneFreeHintAndBlocksReopen() async {
        let repo = FakeHintRepository()
        let model = GameViewModel(restoredState: Self.singleEmptyCellState(), repository: repo)

        #expect(model.hintCount == 1)
        #expect(model.canUseHint)

        model.requestHint()
        await model.hintTask?.value

        #expect(model.state?.hintsUsed == 1)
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
        #expect(model.state?.hintsUsed == 1)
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
        let repo = FakeHintRepository()
        var state = Self.state(emptyIndices: [2])
        // 마지막 빈 칸을 오답으로 채운다 → 빈 칸 0개 + 오답 1개 + 미완료.
        state.values[2] = state.solutionBoard[2] == 9 ? 1 : state.solutionBoard[2] + 1
        state.selectedIndices = [2]
        // 오답 제한이 켜져 있으면 세 번째 오답에서 판이 실패로 끝나 힌트 게이트가 닫힌다.
        // 제한 없음 설정(REQUIREMENTS 04절)이 이 상태를 실제로 만든다.
        let model = GameViewModel(restoredState: state, repository: repo, errorLimitEnabled: false)
        #expect(model.state?.isCompleted == false)
        #expect(model.state?.isFailed == false)
        #expect(model.state?.values.contains(nil) == false)
        #expect(model.state?.errorIndices == [2])

        model.requestHint()
        await model.hintTask?.value

        #expect(model.state?.hintsUsed == 0)
        #expect(model.hintCount == 1)
        #expect(model.hintSession == nil)
        #expect(!model.isResolvingHint)
        #expect(model.canUseHint)
        // 무반응으로 끝나지 않도록 틱을 올린다(GameView가 햅틱 + 아이콘 튐으로 알린다).
        #expect(model.hintUnavailableTick == 1)

        // 미소모이므로 회복 가능하다: 오답을 지우면 같은 판에서 힌트가 그대로 다시 동작한다.
        model.handleErase()
        #expect(model.state?.values[2] == nil)

        model.requestHint()
        await model.hintTask?.value

        #expect(model.hintSession != nil)
        #expect(model.state?.hintsUsed == 1)
        // 두 번째 요청은 정상 오픈이므로 틱이 더 오르지 않는다.
        #expect(model.hintUnavailableTick == 1)
    }

    /// 정상적으로 시트가 열린 경우에는 "힌트 없음" 틱이 올라가지 않는다.
    @Test func successfulHintDoesNotRaiseUnavailableTick() async {
        let repo = FakeHintRepository()
        let model = GameViewModel(restoredState: Self.singleEmptyCellState(), repository: repo)

        model.requestHint()
        await model.hintTask?.value

        #expect(model.hintSession != nil)
        #expect(model.hintUnavailableTick == 0)
    }

    /// 해석 중 연속 탭은 두 번째 요청이 `isResolvingHint`에 막혀 소모가 1회로 유지된다.
    @Test func repeatedTapWhileResolvingConsumesOnlyOneHint() async {
        let repo = FakeHintRepository()
        let model = GameViewModel(restoredState: Self.singleEmptyCellState(), repository: repo)

        model.requestHint()
        #expect(model.isResolvingHint)
        let firstTask = model.hintTask
        #expect(!model.canUseHint) // 해석 중이므로 게이트가 닫혀 있다.
        model.requestHint() // 막힌다 → hintTask가 교체되지 않는다.
        #expect(model.hintTask == firstTask)

        await model.hintTask?.value
        #expect(model.state?.hintsUsed == 1)
    }

    // MARK: - 경합 / 취소

    /// 해석 중 보드가 바뀌면(플레이어 입력) 결과를 폐기하고 소모하지 않는다.
    @Test func boardChangedDuringResolutionDiscardsResultWithoutConsuming() async {
        let repo = FakeHintRepository()
        var state = Self.state(emptyIndices: [2, 3])
        state.selectedIndices = [2]
        let model = GameViewModel(restoredState: state, repository: repo)

        model.requestHint()
        // 해석 중에는 시트가 아직 없으므로 입력이 허용된다. 이 입력이 요청 시점 보드를 무효화한다.
        model.handleNumberTap(number: model.state!.solutionBoard[2])
        await model.hintTask?.value

        #expect(model.state?.hintsUsed == 0)
        #expect(model.hintSession == nil)
        #expect(model.canUseHint)
        // 경합 폐기는 플레이어 자신의 입력이 원인이고 그 입력이 이미 피드백을 주므로
        // "힌트 없음" 경고를 덧붙이지 않는다.
        #expect(model.hintUnavailableTick == 0)
    }

    /// 화면 이탈(`cancelGenerationAndSave`) 후 결과가 도착해도 소모하지 않는다.
    @Test func cancelledHintResolutionDoesNotConsumeOrOpenSheet() async {
        let repo = FakeHintRepository()
        let model = GameViewModel(restoredState: Self.singleEmptyCellState(), repository: repo)

        model.requestHint()
        // 취소는 참조까지 비우므로(generationTask와 같은 관례) 완료를 기다릴 Task를 먼저 잡는다.
        // 취소 후 model.hintTask를 읽어 기다리면 nil을 기다리는 무동작이 되고,
        // "결과가 도착해도 소모하지 않는다"를 실제로 확인하지 못한다.
        let task = model.hintTask
        model.cancelGenerationAndSave()
        #expect(!model.isResolvingHint)
        #expect(model.hintTask == nil)

        await task?.value

        #expect(model.state?.hintsUsed == 0)
        #expect(model.hintSession == nil)
        #expect(!model.isResolvingHint)
    }

    // MARK: - 시트가 열려 있는 동안의 차단

    @Test func openHintSheetBlocksBoardInputAndUndo() async {
        let repo = FakeHintRepository()
        var state = Self.state(emptyIndices: [2, 3])
        state.selectedIndices = [3]
        let model = GameViewModel(restoredState: state, repository: repo)

        // undo 스택을 하나 쌓아 둔다.
        model.handleNumberTap(number: model.state!.solutionBoard[3])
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
        let repo = FakeHintRepository()
        let model = GameViewModel(restoredState: Self.singleEmptyCellState(), repository: repo)

        model.requestHint()
        await model.hintTask?.value
        #expect(model.state?.hintTargetIndices.isEmpty == false)

        model.dismissHint()
        #expect(model.hintSession == nil)
        #expect(model.state?.hintTargetIndices.isEmpty == true)

        let saves = repo.savedStates.count
        model.dismissHint() // 두 번째 호출은 아무 일도 하지 않는다.
        #expect(model.hintSession == nil)
        #expect(repo.savedStates.count == saves)
    }

    /// 힌트 오픈은 선택만 비우고 숫자 강조는 유지한다.
    @Test func openingHintClearsSelectionButKeepsNumberHighlight() async {
        let repo = FakeHintRepository()
        var state = Self.singleEmptyCellState()
        state.selectedIndices = [1]
        state.highlightedNumber = 3
        let model = GameViewModel(restoredState: state, repository: repo)

        model.requestHint()
        await model.hintTask?.value

        #expect(model.state?.selectedIndices.isEmpty == true)
        #expect(model.state?.highlightedNumber == 3)
    }

    // MARK: - 페이지 전이

    @Test func sessionStartsOnPrinciplePageAndTransitionsBothWays() async {
        let repo = FakeHintRepository()
        let model = GameViewModel(restoredState: Self.singleEmptyCellState(), repository: repo)

        model.requestHint()
        await model.hintTask?.value
        #expect(model.hintSession?.page == .principle)

        model.handleHintNext()
        #expect(model.hintSession?.page == .conclusion)
        model.handleHintBack()
        #expect(model.hintSession?.page == .principle)

        // 세션이 없으면 전이는 무동작이다.
        model.dismissHint()
        model.handleHintNext()
        #expect(model.hintSession == nil)
    }

    // MARK: - 적용 3종

    /// placement 기법: 연필 모드가 켜져 있어도 확정 숫자를 채운다.
    @Test func applyingPlacementFillsConfirmedValueEvenInPencilMode() async {
        let repo = FakeHintRepository()
        var state = Self.singleEmptyCellState()
        state.inputMode = .pencil
        let model = GameViewModel(restoredState: state, repository: repo)

        model.requestHint()
        await model.hintTask?.value
        guard case .logical(let step) = model.hintSession?.resolution else {
            Issue.record("논리 단계를 기대했지만 \(String(describing: model.hintSession?.resolution))")
            return
        }
        #expect(step.isPlacement)
        #expect(model.canApplyHint)

        model.handleHintApply()

        #expect(model.state?.values[40] == model.state?.solutionBoard[40])
        #expect(model.state?.pencilMarks[40].isEmpty == true)
        #expect(model.state?.mistakeCount == 0)
        // 적용 후 시트는 닫히고 강조도 사라진다.
        #expect(model.hintSession == nil)
        #expect(model.state?.hintTargetIndices.isEmpty == true)
        // 연필 모드 자체는 유지된다(적용은 모드 전환이 아니다).
        #expect(model.state?.inputMode.isPencil == true)
    }

    /// reveal fallback: 오답이 남은 보드에서는 정답 한 칸을 공개하고 적용하면 그 칸이 채워진다.
    @Test func applyingRevealFillsSolutionValue() async {
        let repo = FakeHintRepository()
        var state = Self.state(emptyIndices: [2, 3])
        // 3번 칸에 오답을 남겨 논리 경로를 막는다(mistakeCount는 fixture로 직접 세팅).
        state.values[3] = state.solutionBoard[3] == 9 ? 1 : state.solutionBoard[3] + 1
        let model = GameViewModel(restoredState: state, repository: repo)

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
        #expect(model.state?.values[2] == model.state?.solutionBoard[2])
        #expect(model.hintSession == nil)
    }

    /// elimination 기법: 값을 채우지 않고 플레이어의 기존 메모에서 지정 후보만 지운다.
    @Test func applyingEliminationOnlyRemovesExistingPencilMarks() async {
        let repo = FakeHintRepository()
        var state = Self.xWingState()
        state.pencilMarks[50] = [4, 7]
        // 59번 칸에는 메모를 적어두지 않았다 → 새로 만들지 않는다.
        let model = GameViewModel(restoredState: state, repository: repo)

        model.requestHint()
        await model.hintTask?.value
        guard case .logical(let step) = model.hintSession?.resolution else {
            Issue.record("논리 단계를 기대했지만 \(String(describing: model.hintSession?.resolution))")
            return
        }
        #expect(!step.isPlacement)
        #expect(model.canApplyHint)

        model.handleHintApply()

        #expect(model.state?.pencilMarks[50] == [7])
        #expect(model.state?.pencilMarks[59].isEmpty == true)
        // 값은 채우지 않는다.
        #expect(model.state?.values[50] == nil)
        #expect(model.state?.values[59] == nil)
        #expect(model.hintSession == nil)

        // 되돌리면 지운 메모가 복원된다.
        model.handleUndo()
        #expect(model.state?.pencilMarks[50] == [4, 7])
        // undo는 힌트 소모와 강조를 되살리지 않는다.
        #expect(model.state?.hintsUsed == 1)
        #expect(model.state?.hintTargetIndices.isEmpty == true)
    }

    /// 지울 메모가 없는 elimination 기법은 "적용"을 비활성화하고 undo 항목도 쌓지 않는다.
    @Test func eliminationWithoutPencilMarksCannotBeApplied() async {
        let repo = FakeHintRepository()
        let model = GameViewModel(restoredState: Self.xWingState(), repository: repo)

        model.requestHint()
        await model.hintTask?.value
        guard case .logical(let step) = model.hintSession?.resolution else {
            Issue.record("논리 단계를 기대했지만 \(String(describing: model.hintSession?.resolution))")
            return
        }
        #expect(!step.isPlacement)
        #expect(!model.canApplyHint)

        let before = model.state
        model.handleHintApply() // 무동작.
        #expect(model.state == before)
        #expect(model.hintSession != nil)

        model.dismissHint()
        #expect(!model.canUndo)
    }

    // MARK: - 저장 지점

    /// elimination 적용의 저장은 `dismissHint()` 한 곳이 소유한다.
    /// applyHintEliminations가 따로 저장하면 같은 행에 연속 2회 쓴다.
    @Test func applyingEliminationPersistsExactlyOnceThroughDismiss() async {
        let repo = FakeHintRepository()
        var state = Self.xWingState()
        state.pencilMarks[50] = [4, 7]
        let model = GameViewModel(restoredState: state, repository: repo)

        model.requestHint()
        await model.hintTask?.value
        let savesAfterOpen = repo.savedStates.count

        model.handleHintApply()

        #expect(repo.savedStates.count == savesAfterOpen + 1)
        // 마지막으로 저장된 스냅샷은 메모 제거와 강조 비움을 모두 담는다.
        #expect(repo.savedStates.last?.pencilMarks[50] == [7])
        #expect(repo.savedStates.last?.hintTargetIndices.isEmpty == true)
        #expect(repo.savedStates.last?.hintsUsed == 1)
    }

    /// 화면 이탈(`cancelGenerationAndSave`)은 해석 Task만 취소하고 **열린 세션은 유지한다.**
    ///
    /// 라운드 3 리뷰로 뒤집은 계약이다. 이 함수의 호출 지점은 `GameView`의 `.onDisappear`
    /// 하나이고, SwiftUI가 시트 표시나 일시적 teardown(탭 전환 등)에서 presenter에게
    /// `onDisappear`를 전달하는 조합이 있으면 여기서 세션을 닫는 구현은 시트가 뜨는 즉시
    /// 스스로 닫히게 만든다 — 사용자에게는 힌트 기능 전체가 무동작이고 무료 힌트만 사라진다.
    /// 세션을 남기는 쪽에는 대응하는 손실이 없다(메모리 전용 상태이므로 화면이 실제로
    /// 사라지면 세션도 함께 사라지고, 일시적 teardown이면 복귀 시 그대로 다시 보인다).
    /// "세션 없는 강조가 살아나지 않는다"의 실질 보증은 아래 복원 정규화다.
    @Test func leavingScreenKeepsHintSessionAndRestoreClearsDanglingHighlight() async throws {
        let repo = FakeHintRepository()
        let model = GameViewModel(restoredState: Self.state(emptyIndices: [40, 41]), repository: repo)

        model.requestHint()
        await model.hintTask?.value
        #expect(model.state?.hintTargetIndices.isEmpty == false)

        model.cancelGenerationAndSave()

        #expect(model.hintSession != nil)
        #expect(model.state?.hintTargetIndices.isEmpty == false)
        #expect(model.hintTask == nil)
        #expect(!model.isResolvingHint)

        let saved = try #require(repo.savedStates.last)
        // 소모는 되돌리지 않는다.
        #expect(saved.hintsUsed == 1)
        // 저장물에 남은 강조는 복원 시점의 normalizedRestoredState가 비운다.
        let restored = GameViewModel(restoredState: saved, repository: FakeHintRepository())
        #expect(restored.state?.hintTargetIndices.isEmpty == true)
        #expect(restored.hintSession == nil)
        #expect(restored.state?.hintsUsed == 1)
    }

    /// 저장된 스냅샷에 "세션 없는 힌트 강조"가 남아 있어도 복원 시 비워진다.
    ///
    /// 이 정규화가 필요한 이유: 백그라운드 전이(`.onChange(of: scenePhase)` →
    /// `pauseTimerAndSave()`)와 화면 이탈(`cancelGenerationAndSave()`)은 모두 힌트 시트를
    /// 닫지 않고 저장하므로 `hintTargetIndices`가 비어 있지 않은 스냅샷이 실제로 디스크에
    /// 남는다. 그 상태를 그대로 복원하면 닫을 수단이 없는 노란 강조가 화면에 고정된다.
    /// 즉 "세션 없는 강조는 살아나지 않는다"를 실제로 지키는 **유일한** 코드가
    /// `normalizedRestoredState`이므로 여기서 직접 고정한다.
    /// `hintsUsed`는 판 단위 누적값이므로 정규화 대상이 아니다.
    @Test func restoredStateNormalizationClearsDanglingHintHighlight() {
        var restored = Self.state(emptyIndices: [40, 41])
        restored.hintTargetIndices = [40]
        restored.hintsUsed = 1

        let model = GameViewModel(restoredState: restored, repository: FakeHintRepository())

        #expect(model.state?.hintTargetIndices.isEmpty == true)
        #expect(model.hintSession == nil)
        // 소모는 유지된다 — 강조만 표시 상태이고 hintsUsed는 판 단위 누적값이다.
        #expect(model.state?.hintsUsed == 1)
        #expect(!model.canUseHint)
    }

    // MARK: - 메모 무영향 (결론 A)

    /// 힌트 결정은 플레이어의 연필 메모를 근거로 삼지 않는다.
    /// `HintEngine.resolve`의 시그니처에 pencilMarks가 없다는 타입 경계가 1차 보장이고,
    /// 이 테스트는 ViewModel 경로에서도 메모가 결과에 새지 않음을 행동으로 단정한다.
    /// (메모를 근거로 쓰면 메모를 적지 않은 플레이어가 힌트를 받지 못하거나,
    ///  잘못 지운 메모가 힌트를 오답으로 유도할 수 있다.)
    @Test func pencilMarksDoNotChangeTheResolution() async {
        let bare = GameViewModel(restoredState: Self.xWingState(), repository: FakeHintRepository())
        bare.requestHint()
        await bare.hintTask?.value

        // 같은 보드에 메모만 잔뜩 적어 둔다. 일부러 힌트가 지목할 후보와 무관한 값도 섞는다.
        var annotated = Self.xWingState()
        annotated.pencilMarks[50] = [4, 7]
        annotated.pencilMarks[59] = [1, 2, 9]
        annotated.pencilMarks[0] = [3]
        let withMarks = GameViewModel(restoredState: annotated, repository: FakeHintRepository())
        withMarks.requestHint()
        await withMarks.hintTask?.value

        #expect(bare.hintSession?.resolution == withMarks.hintSession?.resolution)
        #expect(bare.state?.hintTargetIndices == withMarks.state?.hintTargetIndices)
        // 메모 유무는 '적용' 가능 여부만 가른다(결론 B).
        #expect(!bare.canApplyHint)
        #expect(withMarks.canApplyHint)
    }

    // MARK: - undo 범위 (BoardEdit)

    /// 힌트 적용(placement)을 undo하면 보드만 돌아가고 소모한 힌트는 돌아오지 않는다.
    @Test func undoingAppliedHintDoesNotRefundTheHint() async {
        let repo = FakeHintRepository()
        // 빈 칸을 둘 남긴다. 하나만 남기면 적용이 판을 완료시켜 canUndo가 꺼지고
        // 검증하려는 "undo가 힌트를 환불하지 않는다"를 확인할 수 없다.
        let model = GameViewModel(restoredState: Self.state(emptyIndices: [40, 41]), repository: repo)

        model.requestHint()
        await model.hintTask?.value
        model.handleHintApply()
        #expect(model.state?.values[40] != nil)

        model.handleUndo()

        #expect(model.state?.values[40] == nil)
        #expect(model.state?.hintsUsed == 1)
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
        let (result, solved) = Solver.solve(board: board)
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
}

// MARK: - Fake

/// 힌트 테스트용 저장소 스텁. 저장 호출만 기록한다.
@MainActor
private final class FakeHintRepository: GameProgressRepository {
    var savedStates: [GameState] = []
    var deletedPuzzleIDs: [String] = []
    var recordedStates: [GameState] = []

    func latestProgress() throws -> GameState? { savedStates.last }

    func saveProgress(_ state: GameState) throws { savedStates.append(state) }

    func deleteProgress(puzzleID: String) throws { deletedPuzzleIDs.append(puzzleID) }

    func recordCompletion(_ state: GameState, userID: String?, score: Int) throws {
        recordedStates.append(state)
    }
}
