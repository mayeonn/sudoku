// GameViewModelTests.swift
// sudokuTests

import Foundation
import SwiftData
import Testing

@testable import sudoku

@MainActor
struct GameViewModelTests {
    @Test func givenCellDoesNotChange() {
        let repo = FakeGameProgressStore()
        let model = GameViewModel(
            initialState: Self.state(emptyIndices: [2]), progressStore: repo, recordStore: repo)

        model.handleTap(index: 0)
        model.handleNumberTap(number: 9)

        #expect(model.state.values[0] == 1)
        #expect(model.state.mistakeCount == 0)
    }

    @Test func normalInputRemovesPeerPencilMarks() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2, 3])
        state.pencilMarks[3] = [3]
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 3)

        #expect(model.state.values[2] == 3)
        #expect(model.state.pencilMarks[3].contains(3) == false)
        #expect(repo.savedStates.count == 1)
    }

    @Test func gameplayMutationStagesProgressAndLifecycleBoundaryFlushes() {
        let repo = FakeGameProgressStore()
        let model = GameViewModel(
            initialState: Self.state(emptyIndices: [2, 3]),
            progressStore: repo,
            recordStore: repo
        )

        model.handleTap(index: 2)
        model.handleNumberTap(number: 3)

        #expect(repo.stageProgressCallCount == 1)
        #expect(repo.saveProgressCallCount == 0)

        model.pauseTimerAndSave()

        #expect(repo.stageProgressCallCount == 1)
        #expect(repo.saveProgressCallCount == 1)
    }

    @Test func timerRefreshesOnlyHeaderObservationBoundary() {
        let repo = FakeGameProgressStore()
        let model = GameViewModel(
            initialState: Self.state(emptyIndices: [2, 3]),
            progressStore: repo,
            recordStore: repo
        )
        let boardViewState = model.boardViewState
        let controlsViewState = model.controlsViewState
        let headerViewState = model.headerViewState

        model.tick()

        #expect(model.boardViewState == boardViewState)
        #expect(model.controlsViewState == controlsViewState)
        #expect(model.headerViewState != headerViewState)
        #expect(model.headerViewState.elapsedTimeText == "00:01")
        #expect(model.state.elapsedSeconds == 1)
    }

    @Test func selectionWithoutFixedInputDoesNotCreateUndoEntry() {
        let repo = FakeGameProgressStore()
        let model = GameViewModel(
            initialState: Self.state(emptyIndices: [2, 3]),
            progressStore: repo,
            recordStore: repo
        )

        model.handleTap(index: 2)
        model.handleDragBegin()
        model.handleDragSelect(index: 3)

        #expect(!model.canUndo)
        #expect(model.state.selectedIndices == [3])
    }

    @Test func pencilInputDoesNotCreateMistake() {
        let repo = FakeGameProgressStore()
        let model = GameViewModel(
            initialState: Self.state(emptyIndices: Set(0..<81)), progressStore: repo, recordStore: repo)

        model.handleTap(index: 2)
        model.handleTogglePencil()
        model.handleNumberTap(number: 9)

        #expect(model.state.values[2] == nil)
        #expect(model.state.pencilMarks[2] == [9])
        #expect(model.state.mistakeCount == 0)
        #expect(model.state.errorIndices.isEmpty == true)
    }

    @Test func highlightedNumberSeparatesPlacedValuesFromMatchingPencilMarks() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2, 3])
        state.highlightedNumber = 2
        state.pencilMarks[2] = [2, 5]
        let model = GameViewModel(
            initialState: state,
            progressStore: repo,
            recordStore: repo
        )

        #expect(model.pencilMarkHighlight == PencilMarkHighlight(number: 2, cellIndices: [2]))
        #expect(model.renderStates[2] == .normal)
        #expect(model.renderStates.contains(.sameNumber))
    }

    @Test func disabledNumberHighlightKeepsDomainFocusButRemovesBothVisualEffects() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2, 3])
        state.highlightedNumber = 2
        state.pencilMarks[2] = [2, 5]
        let model = GameViewModel(
            initialState: state,
            progressStore: repo,
            recordStore: repo,
            numberHighlightEnabled: false
        )

        #expect(model.state.highlightedNumber == 2)
        #expect(model.pencilMarkHighlight == nil)
        #expect(!model.renderStates.contains(.sameNumber))
    }

    @Test(arguments: [4, 36, 10])
    func pencilRejectsIndependentRowColumnAndBoxPeers(peer: Int) {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: Set(0..<81).subtracting([peer]))
        let number = state.values[peer]!
        state.inputMode = .pencil
        state.selectedIndices = [0]
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleNumberTap(number: number)
        // The board, undo stack, and saves stay untouched by a rejected pencil tap, but the
        // highlight transition (a mode change, not a value input) persists — mirroring the
        // fixed-mode dismissal fix in handleNumberTap.
        #expect(model.state.values == state.values)
        #expect(model.state.pencilMarks == state.pencilMarks)
        #expect(model.state.highlightedNumber == number)
        #expect(model.rejectedPencilInput.indices == [0])
        #expect(model.rejectedPencilInput.tick == 1)
        #expect(!model.canUndo)
        #expect(repo.savedStates.isEmpty)

        model.handleNumberTap(number: number)
        #expect(model.rejectedPencilInput.tick == 2)
        model.handleUndo()
        #expect(model.rejectedPencilInput.tick == 2)
        #expect(model.state.values == state.values)
        #expect(model.state.pencilMarks == state.pencilMarks)
    }

    @Test(arguments: [false, true])
    func wrongPlacedValueBlocksUntilErasedOrReplaced(replace: Bool) {
        let repo = FakeGameProgressStore()
        let state = Self.state(emptyIndices: Set(0..<81))
        let model = GameViewModel(
            initialState: state,
            progressStore: repo, recordStore: repo
        )
        model.handleTap(index: 4)
        model.handleNumberTap(number: 9)  // The solution here is 5.
        model.handleTogglePencil()
        model.handleTap(index: 0)
        let before = model.state
        let saves = repo.savedStates.count

        model.handleNumberTap(number: 9)
        #expect(model.state.values == before.values)
        #expect(model.state.pencilMarks == before.pencilMarks)
        #expect(repo.savedStates.count == saves)
        #expect(model.rejectedPencilInput.indices == [0])

        model.handleTogglePencil()
        model.handleTap(index: 4)
        if replace {
            model.handleNumberTap(number: 5)
        } else {
            model.handleErase()
        }
        model.handleTogglePencil()
        model.handleTap(index: 0)
        model.handleNumberTap(number: 9)
        #expect(model.pencilMarks[0] == [9])
        #expect(model.rejectedPencilInput.tick == 1)
    }

    @Test func pencilPartiallyAppliesAndAllowsConflictingToggleOff() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: Set(0..<81))
        state.values[4] = 9
        state.inputMode = .pencil
        state.selectedIndices = [0, 1, 80]
        state.pencilMarks[1] = [9]
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)
        let before = model.state

        model.handleNumberTap(number: 9)

        #expect(model.pencilMarks[0].isEmpty)
        #expect(model.pencilMarks[1].isEmpty)
        #expect(model.pencilMarks[80] == [9])
        #expect(model.rejectedPencilInput.indices == [0])
        #expect(model.rejectedPencilInput.tick == 1)
        #expect(model.mistakeCount == 0)
        #expect(model.state.errorIndices == before.errorIndices)
        #expect(repo.savedStates.count == 1)
        model.handleUndo()
        #expect(model.state == before)
        #expect(!model.canUndo)
        #expect(model.rejectedPencilInput.tick == 1)

        let restored = GameViewModel(initialState: model.state, progressStore: repo, recordStore: repo)
        #expect(restored.rejectedPencilInput.tick == 0)
        #expect(restored.rejectedPencilInput.indices.isEmpty)
    }

    @Test func entirelyRejectedNumberTapPreservesUndoAndBoardButKeepsModeTransition() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: Set(0..<81))
        state.values[4] = 9
        state.inputMode = .pencil
        state.selectedIndices = [0, 1]
        state.fixedMode = .active(number: 2)
        state.highlightedNumber = 2
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)
        let original = model.state
        model.handleNumberTap(number: 2)
        let before = model.state
        let saves = repo.savedStates.count

        model.handleNumberTap(number: 9)
        // Board/pencil state and undo/save are untouched by a fully rejected number tap...
        #expect(model.state.values == before.values)
        #expect(model.state.pencilMarks == before.pencilMarks)
        #expect(model.state.selectedIndices == before.selectedIndices)
        #expect(repo.savedStates.count == saves)
        #expect(model.canUndo)
        // ...but the mode transition (fixed-mode deactivation + highlight) is NOT rolled back,
        // so tapping a number to dismiss fixed mode keeps working even when all cells are blocked.
        #expect(model.state.highlightedNumber == 9)
        #expect(model.state.fixedMode == .inactive)
        #expect(model.rejectedPencilInput.indices == [0, 1])
        model.handleUndo()
        #expect(model.state == original)
        #expect(!model.canUndo)
        #expect(model.rejectedPencilInput.tick == 1)
    }

    @Test func tappingSameNumberDismissesFixedModeEvenWhenAllCellsBlocked() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: Set(0..<81))
        state.values[4] = 9
        state.inputMode = .pencil
        state.selectedIndices = [0, 1]
        state.fixedMode = .active(number: 9)
        state.highlightedNumber = 9
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        // Cells 0 and 1 are row peers of cell 4 (value 9), so candidate 9 is fully blocked.
        model.handleNumberTap(number: 9)

        // Regression guard for the "same-number tap silently fails to dismiss fixed mode when
        // blocked" edge case: fixed mode must deactivate regardless of the rejected value input.
        #expect(model.state.fixedMode == .inactive)
        #expect(model.rejectedPencilInput.indices == [0, 1])
        #expect(model.rejectedPencilInput.tick == 1)
        #expect(model.state.pencilMarks[0].isEmpty == true)
        #expect(model.state.pencilMarks[1].isEmpty == true)
        #expect(!model.canUndo)
    }

    @Test(arguments: [false, true])
    func fixedPencilInputRejectsWithoutChangingSelection(drag: Bool) {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: Set(0..<81))
        state.values[4] = 9
        state.inputMode = .pencil
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)
        model.handleNumberLongPress(number: 9)
        let before = model.state
        let saves = repo.savedStates.count

        if drag {
            model.handleDragBegin()
            model.handleDragSelect(index: 0)
        } else {
            model.handleTap(index: 0)
        }
        #expect(model.state == before)
        #expect(repo.savedStates.count == saves)
        #expect(!model.canUndo)
        #expect(model.rejectedPencilInput.indices == [0])

        if drag {
            model.handleDragSelect(index: 80)
        } else {
            model.handleTap(index: 80)
        }
        #expect(model.pencilMarks[80] == [9])
        #expect(model.state.selectedIndices == [80])
        #expect(model.rejectedPencilInput.tick == 1)
        #expect(repo.savedStates.count == saves + 1)
        model.handleUndo()
        #expect(model.state == before)
        #expect(!model.canUndo)
        #expect(model.rejectedPencilInput.tick == 1)
    }

    @Test func conflictingPencilToggleOffDoesNotEmitRejection() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: Set(0..<81))
        state.values[4] = 9
        state.pencilMarks[0] = [9]
        state.selectedIndices = [0]
        state.inputMode = .pencil
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        #expect(model.rejectedPencilInput.tick == 0)
        model.handleNumberTap(number: 9)
        #expect(model.pencilMarks[0].isEmpty)
        #expect(model.rejectedPencilInput.tick == 0)
        #expect(repo.savedStates.count == 1)
        model.handleUndo()
        #expect(model.pencilMarks[0] == [9])
        #expect(model.rejectedPencilInput.tick == 0)
    }

    // Intended behavior: only placed board values block a candidate. Two peer empty cells
    // selected in a single drag can both receive the same candidate, because neither holds a
    // placed value to block the other. This is by design, not a bug to "fix".
    @Test func peerEmptyCellsInOneSelectionBothAcceptSameCandidate() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: Set(0..<81))
        state.inputMode = .pencil
        state.selectedIndices = [0, 1]  // Same row, peers of each other.
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleNumberTap(number: 9)

        #expect(model.pencilMarks[0] == [9])
        #expect(model.pencilMarks[1] == [9])
        #expect(model.rejectedPencilInput.tick == 0)
        #expect(model.rejectedPencilInput.indices.isEmpty)
    }

    @Test func wrongInputIncrementsOnlyWhenCellNewlyBecomesWrong() {
        let repo = FakeGameProgressStore()
        let model = GameViewModel(
            initialState: Self.state(emptyIndices: [2]), progressStore: repo, recordStore: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 4)
        model.handleNumberTap(number: 4)

        #expect(model.state.mistakeCount == 1)
        #expect(model.state.errorIndices == [2])
    }

    @Test func changingWrongValueToDifferentWrongValueIncrementsMistake() {
        let repo = FakeGameProgressStore()
        let model = GameViewModel(
            initialState: Self.state(emptyIndices: [2]), progressStore: repo, recordStore: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 4)
        model.handleNumberTap(number: 5)

        #expect(model.state.values[2] == 5)
        #expect(model.state.mistakeCount == 2)
        #expect(model.state.errorIndices == [2])
    }

    @Test func mistakeLimitFailsGameAndBlocksFurtherInput() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2, 3])
        state.mistakeLimit = 2
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 4)
        model.handleTap(index: 3)
        model.handleNumberTap(number: 5)
        model.handleTap(index: 2)
        model.handleNumberTap(number: 3)

        #expect(model.state.mistakeCount == 2)
        #expect(model.state.isFailed == true)
        #expect(model.state.values[2] == 4)
        #expect(repo.deletedPuzzleIDs == ["fixture"])
    }

    @Test func multiSelectionWrongInputStopsAtMistakeLimit() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2, 3, 4])
        state.selectedIndices = [2, 3, 4]
        state.mistakeLimit = 3
        state.mistakeCount = 2
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleNumberTap(number: 9)

        let changedCount = [2, 3, 4].filter { model.state.values[$0] == 9 }.count
        #expect(changedCount == 1)
        #expect(model.state.mistakeCount == 3)
        #expect(model.state.isFailed == true)
        #expect(repo.deletedPuzzleIDs == ["fixture"])
    }

    @Test func fixedModeAdvancesWhenPinnedNumberIsCompleted() {
        let repo = FakeGameProgressStore()
        let twoIndices = Self.indices(for: 2)
        let threeIndex = Self.indices(for: 3)[0]
        let target = twoIndices[0]
        var state = Self.state(emptyIndices: Set(twoIndices + [threeIndex]))
        for index in twoIndices.dropFirst() {
            state.values[index] = 2
        }
        state.fixedMode = .active(number: 2)
        state.highlightedNumber = 2
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleTap(index: target)

        #expect(model.state.values[target] == 2)
        #expect(model.state.fixedMode == .active(number: 3))
        #expect(model.state.highlightedNumber == 3)
    }

    @Test func fixedModeWrapsFromNineToOneWhenCompleted() {
        let repo = FakeGameProgressStore()
        let nineIndices = Self.indices(for: 9)
        let oneIndex = Self.indices(for: 1)[0]
        let target = nineIndices[0]
        var state = Self.state(emptyIndices: Set(nineIndices + [oneIndex]))
        for index in nineIndices.dropFirst() {
            state.values[index] = 9
        }
        state.fixedMode = .active(number: 9)
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleTap(index: target)

        #expect(model.state.values[target] == 9)
        #expect(model.state.fixedMode == .active(number: 1))
        #expect(model.state.highlightedNumber == 1)
    }

    @Test func fixedModeSkipsAlreadyCompletedNumbers() {
        let repo = FakeGameProgressStore()
        let threeIndices = Self.indices(for: 3)
        let fiveIndex = Self.indices(for: 5)[0]
        let target = threeIndices[0]
        var state = Self.state(emptyIndices: Set(threeIndices + [fiveIndex]))
        for index in threeIndices.dropFirst() {
            state.values[index] = 3
        }
        state.fixedMode = .active(number: 3)
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleTap(index: target)

        #expect(model.state.values[target] == 3)
        #expect(model.state.fixedMode == .active(number: 5))
        #expect(model.state.highlightedNumber == 5)
    }

    /// 오답 때문에 표시 개수가 0이 되어도 고정 모드는 넘어가지 않고,
    /// **숫자패드도 비활성화되지 않는다.**
    ///
    /// 비활성화 기준을 표시 개수에서 분리한 이유가 이 케이스다. 정답 칸이 하나 비어 있는데
    /// 숫자패드를 막으면, 오답이 표시되더라도 아직 완성되지 않은 숫자를 입력할 수 없게 된다.
    @Test func wrongValueFillingDisplayedCountDoesNotAdvanceOrDisableNumber() {
        let repo = FakeGameProgressStore()
        let twoIndices = Self.indices(for: 2)
        let missingCorrectTwo = twoIndices[0]
        let wrongTwoIndex = Self.indices(for: 3)[0]
        var state = Self.state(emptyIndices: Set(twoIndices + [wrongTwoIndex]))
        for index in twoIndices.dropFirst() {
            state.values[index] = 2
        }
        state.fixedMode = .active(number: 2)
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleTap(index: wrongTwoIndex)

        // 표시 개수는 놓인 값 기준이므로 0이다(오답을 놓았다는 사실을 숫자로 노출하지 않는다).
        #expect(model.remainingCounts[2] == 0)
        // 그러나 정답 칸이 남아 있으므로 완성이 아니고, 입력이 계속 가능해야 한다.
        #expect(model.completedNumbers.contains(2) == false)
        #expect(model.state.values[missingCorrectTwo] == nil)
        #expect(model.state.values[wrongTwoIndex] == 2)
        #expect(model.state.errorIndices == [wrongTwoIndex])
        #expect(model.state.fixedMode == .active(number: 2))
        #expect(model.state.highlightedNumber == 2)

        // 남은 정답 칸을 채우면 그때 완성된다.
        model.handleTap(index: missingCorrectTwo)
        #expect(model.completedNumbers.contains(2))
    }

    /// 실기 보고 재현: 오답 2개가 섞여 총 10개가 놓인 상태(정답 8 + 오답 2)에서
    /// 남은 정답 칸 1개에 11번째 입력이 가능해야 한다.
    @Test func eightCorrectPlusTwoWrongStillAllowsTheLastCorrectCell() {
        let repo = FakeGameProgressStore()
        let fiveIndices = Self.indices(for: 5)
        let lastCorrect = fiveIndices[0]
        // 5의 정답이 아닌 칸 두 곳(오답 5를 놓을 자리).
        let wrongCells = Array(Self.indices(for: 6).prefix(2))
        var state = Self.state(emptyIndices: Set(fiveIndices + wrongCells))
        // 정답 8개 채움.
        for index in fiveIndices.dropFirst() {
            state.values[index] = 5
        }
        // 오답 2개 채움(직접 대입해 mistakeCount 누적을 피한다 — 여기서 보려는 것은 입력 게이트다).
        for index in wrongCells {
            state.values[index] = 5
        }
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        // 놓인 개수는 10개다.
        #expect(model.values.filter { $0 == 5 }.count == 10)
        // 정답 칸이 하나 비어 있으므로 완성이 아니다 → 패드가 활성이어야 한다.
        #expect(model.completedNumbers.contains(5) == false)

        // 11번째 입력이 실제로 들어간다.
        model.handleTap(index: lastCorrect)
        model.handleNumberTap(number: 5)

        #expect(model.state.values[lastCorrect] == 5)
        #expect(model.values.filter { $0 == 5 }.count == 11)
        // 이제 정답 칸이 다 찼으므로 완성이다.
        #expect(model.completedNumbers.contains(5))
    }

    /// 정답 칸을 지우면 완성이 풀려 다시 입력할 수 있어야 한다.
    /// 별도 상태 없이 `isNumberCompleted` 파생값이라 자동으로 성립한다는 것을 고정한다.
    @Test func erasingCorrectCellReenablesCompletedNumber() {
        let repo = FakeGameProgressStore()
        let twoIndices = Self.indices(for: 2)
        let target = twoIndices[0]
        // 2와 무관한 칸을 하나 더 비워 둔다. 2를 완성해도 판이 끝나지 않게 해야
        // `handleErase`가 `canAcceptInteraction` 게이트를 통과한다(완료된 판은 입력 차단).
        let threeIndex = Self.indices(for: 3)[0]
        var state = Self.state(emptyIndices: Set(twoIndices + [threeIndex]))
        for index in twoIndices.dropFirst() {
            state.values[index] = 2
        }
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleTap(index: target)
        model.handleNumberTap(number: 2)
        #expect(model.completedNumbers.contains(2))
        #expect(model.remainingCounts[2] == 0)

        // 방금 채운 정답 칸을 지운다(탭으로 선택이 그 칸에 남아 있다).
        model.handleErase()

        #expect(model.state.values[target] == nil)
        #expect(model.completedNumbers.contains(2) == false)
        #expect(model.remainingCounts[2] == 1)
    }

    /// 완성 집합은 빈 칸이 있는 숫자만 제외한다(픽스처는 빈 칸 외 전부 정답으로 채워져 있다).
    @Test func completedNumbersExcludesOnlyNumbersWithEmptyCorrectCells() {
        let repo = FakeGameProgressStore()
        let state = Self.state(emptyIndices: [2, 3])
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        let incomplete = Set([state.solutionBoard[2], state.solutionBoard[3]])
        for number in 1...9 {
            #expect(
                model.completedNumbers.contains(number) == !incomplete.contains(number),
                "숫자 \(number)의 완성 판정이 어긋난다")
        }
    }

    /// 버그 픽스: 고정 숫자를 다 써서 다음 숫자로 자동 전환될 때 **마지막으로 입력한 칸의
    /// 선택 포커스가 남아 있었다.** `.selected`는 우선순위가 가장 높은 강조(오답 제외)라
    /// 이미 끝난 숫자를 계속 가리켰다. `handleNumberLongPress`와 같은 규칙으로 통일했다.
    @Test func fixedModeAdvanceClearsSelectionFocus() {
        let repo = FakeGameProgressStore()
        let twoIndices = Self.indices(for: 2)
        let threeIndex = Self.indices(for: 3)[0]
        let target = twoIndices[0]
        var state = Self.state(emptyIndices: Set(twoIndices + [threeIndex]))
        for index in twoIndices.dropFirst() {
            state.values[index] = 2
        }
        state.fixedMode = .active(number: 2)
        state.highlightedNumber = 2
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleTap(index: target)

        // 전환은 기존 동작 그대로.
        #expect(model.state.fixedMode == .active(number: 3))
        #expect(model.state.highlightedNumber == 3)
        // 선택 포커스는 비워진다 → 마지막 입력 칸이 .selected로 남지 않는다.
        #expect(model.state.selectedIndices.isEmpty == true)
        #expect(model.renderStates[target] != .selected)
        #expect(repo.savedStates.last?.selectedIndices.isEmpty == true)
    }

    /// 전환이 **일어나지 않는** 경우에는 선택이 유지된다.
    /// 선택을 비우는 것이 "고정 숫자가 바뀔 때"에 묶여 있음을 고정한다.
    @Test func fixedModeKeepsSelectionWhenNumberIsNotCompleted() {
        let repo = FakeGameProgressStore()
        let twoIndices = Self.indices(for: 2)
        let target = twoIndices[0]
        // 정답 칸 두 개를 비워 두면 하나를 채워도 완성되지 않는다.
        var state = Self.state(emptyIndices: Set(twoIndices))
        for index in twoIndices.dropFirst(2) {
            state.values[index] = 2
        }
        state.fixedMode = .active(number: 2)
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleTap(index: target)

        #expect(model.state.values[target] == 2)
        #expect(model.state.fixedMode == .active(number: 2))
        #expect(model.state.selectedIndices == [target])
    }

    @Test func undoRestoresValuesPencilsAndErrors() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2, 3])
        state.pencilMarks[3] = [4]
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 4)
        model.handleUndo()

        #expect(model.state.values[2] == nil)
        #expect(model.state.pencilMarks[3] == [4])
        // undo는 보드를 되돌리지만 판 단위 누적값은 되돌리지 않는다. 이전 구현은 undo 스냅샷이
        // mistakeCount 증가보다 먼저 쌓여 오답 수가 0으로 돌아갔고, 그 결과 오답 제한을
        // undo로 무한히 우회할 수 있었다. 이 테스트가 그 우회를 고정하고 있었으므로 값을 고쳤다.
        #expect(model.state.mistakeCount == 1)
        #expect(model.state.errorIndices.isEmpty == true)
    }

    @Test func undoDoesNotRollBackMistakeCountOrLetPlayerBypassMistakeLimit() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2, 3, 4])
        state.mistakeLimit = 2
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 4)  // 오답 1
        model.handleUndo()
        #expect(model.state.mistakeCount == 1)
        #expect(model.state.values[2] == nil)

        model.handleTap(index: 3)
        model.handleNumberTap(number: 5)  // 오답 2 → 제한 도달
        #expect(model.state.mistakeCount == 2)
        #expect(model.state.isFailed == true)
    }

    @Test func undoDoesNotRollBackElapsedTime() {
        let repo = FakeGameProgressStore()
        let model = GameViewModel(
            initialState: Self.state(emptyIndices: [2, 3]), progressStore: repo, recordStore: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 4)
        model.tick()
        model.tick()
        model.handleUndo()

        #expect(model.state.elapsedSeconds == 2)
    }

    @Test func boardEditRestoresOnlyReversibleFields() {
        var state = Self.state(emptyIndices: [2, 3])
        state.selectedIndices = [2]
        state.highlightedNumber = 7
        state.inputMode = .pencil
        state.pencilMarks[3] = [5]
        let edit = BoardEdit(state: state)

        // 되돌림 대상이 아닌 누적값·종료 상태를 모두 바꾼 뒤 apply한다.
        var mutated = state
        mutated.values[2] = 9
        mutated.selectedIndices = [80]
        mutated.pencilMarks[3] = []
        mutated.appliedHintSteps = [Self.appliedStep(index: 3, values: [4])]
        mutated.inputMode = .normal
        mutated.mistakeCount = 3
        mutated.elapsedSeconds = 99
        mutated.hintsUsed = 1
        mutated.hintHighlight = HintHighlight(targetIndices: [40], evidenceIndices: [41])
        mutated.isCompleted = true
        mutated.isFailed = true
        mutated.hasRecordedCompletion = true
        edit.apply(to: &mutated)

        // 되돌림 대상은 복원된다.
        #expect(mutated.values[2] == nil)
        #expect(mutated.selectedIndices == [2])
        #expect(mutated.pencilMarks[3] == [5])
        #expect(mutated.appliedHintEliminations[3].isEmpty)
        #expect(mutated.inputMode == .pencil)
        // 누적값·종료 상태는 BoardEdit에 존재하지 않으므로 타입 경계에서 보존된다.
        #expect(mutated.mistakeCount == 3)
        #expect(mutated.elapsedSeconds == 99)
        #expect(mutated.hintsUsed == 1)
        #expect(mutated.hintHighlight == HintHighlight(targetIndices: [40], evidenceIndices: [41]))
        #expect(mutated.isCompleted)
        #expect(mutated.isFailed)
        #expect(mutated.hasRecordedCompletion)
    }

    @Test func undoAfterNumberTapRestoresPreActionModeAndHighlight() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2, 3])
        state.selectedIndices = [2]
        state.highlightedNumber = 4
        state.fixedMode = .active(number: 4)
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleNumberTap(number: 3)
        model.handleUndo()

        #expect(model.state.values[2] == nil)
        #expect(model.state.selectedIndices == [2])
        #expect(model.state.highlightedNumber == 4)
        #expect(model.state.fixedMode == .active(number: 4))
    }

    @Test func undoAfterFixedModeCellTapRestoresPreActionSelection() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2, 3])
        state.selectedIndices = [3]
        state.highlightedNumber = 3
        state.fixedMode = .active(number: 3)
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleTap(index: 2)
        model.handleUndo()

        #expect(model.state.values[2] == nil)
        #expect(model.state.selectedIndices == [3])
        #expect(model.state.highlightedNumber == 3)
        #expect(model.state.fixedMode == .active(number: 3))
    }

    @Test func undoAfterFixedModeDragRestoresPreActionSelection() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2, 3, 4])
        state.selectedIndices = [4]
        state.highlightedNumber = 3
        state.fixedMode = .active(number: 3)
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleDragBegin()
        model.handleDragSelect(index: 2)
        model.handleUndo()

        #expect(model.state.values[2] == nil)
        #expect(model.state.selectedIndices == [4])
        #expect(model.state.highlightedNumber == 3)
        #expect(model.state.fixedMode == .active(number: 3))
    }

    @Test func eraseClearsValueAndError() {
        let repo = FakeGameProgressStore()
        let model = GameViewModel(
            initialState: Self.state(emptyIndices: [2]), progressStore: repo, recordStore: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 4)
        model.handleErase()

        #expect(model.state.values[2] == nil)
        #expect(model.state.errorIndices.isEmpty == true)
        #expect(model.state.mistakeCount == 1)
    }

    @Test func failedGameIgnoresGameplayInteractions() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2, 3])
        state.selectedIndices = [2]
        state.highlightedNumber = 3
        state.fixedMode = .active(number: 3)
        state.isFailed = true
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleTap(index: 3)
        model.handleDragBegin()
        model.handleDragSelect(index: 3)
        model.handleNumberTap(number: 4)
        model.handleNumberLongPress(number: 5)
        model.handleTogglePencil()
        model.handleErase()

        #expect(model.state == state)
        #expect(repo.savedStates.isEmpty)
    }

    /// 6-1단계: 완료 시 **계산된 점수**가 기록된다. 이전에는 `score: 0`이 하드코딩돼 있었다.
    @Test func completionRecordsCalculatedScore() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2])
        state.elapsedSeconds = 600
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: state.solutionBoard[2])

        #expect(model.state.isCompleted == true)
        let recorded = repo.recordedStates.last
        #expect(repo.recordedScores.count == 1)
        // 기록된 점수가 그 시점 상태에서 파생된 값과 일치한다(0이 아니다).
        #expect(repo.recordedScores.last == recorded?.score)
        #expect(model.score == repo.recordedScores.last)
        #expect((repo.recordedScores.last ?? 0) > 0)
    }

    /// 오답이 있으면 기록되는 점수가 더 낮다. 점수 입력이 실제로 연결됐는지를 행동으로 확인한다.
    @Test func recordedScoreReflectsMistakes() {
        func recordScore(mistakes: Int) -> Int {
            let repo = FakeGameProgressStore()
            var state = Self.state(emptyIndices: [2])
            state.elapsedSeconds = 600
            state.mistakeCount = mistakes
            state.mistakeLimit = nil  // 오답 수를 직접 세팅하므로 제한으로 실패하지 않게 둔다
            let model = GameViewModel(
                initialState: state, progressStore: repo, recordStore: repo)
            model.handleTap(index: 2)
            model.handleNumberTap(number: state.solutionBoard[2])
            return repo.recordedScores.last ?? -1
        }

        #expect(recordScore(mistakes: 0) > recordScore(mistakes: 3))
    }

    @Test func completionDeletesProgressAndRecordsGameOnce() {
        let repo = FakeGameProgressStore()
        let model = GameViewModel(
            initialState: Self.state(emptyIndices: [2]), progressStore: repo, recordStore: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 3)
        model.handleUndo()

        #expect(model.state.isCompleted == true)
        #expect(repo.deletedPuzzleIDs == ["fixture"])
        #expect(repo.recordedStates.count == 1)
    }

    @Test func restoredStatePreservesFrozenMistakeLimit() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2])
        state.values[2] = 4
        state.errorIndices = [2]
        state.mistakeLimit = 3

        let model = GameViewModel(
            initialState: state,
            progressStore: repo, recordStore: repo
        )
        #expect(model.state.errorIndices == [2])
        #expect(model.state.mistakeLimit == 3)
    }

    @Test func restoredStateRecalculatesImmediateErrors() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2])
        state.values[2] = 4
        state.errorIndices = []
        state.mistakeLimit = nil

        let model = GameViewModel(
            initialState: state,
            progressStore: repo, recordStore: repo
        )

        #expect(model.state.errorIndices == [2])
        #expect(model.state.mistakeLimit == nil)
    }

    @Test func restoredStateWithDisabledMistakeLimitStaysUnlimited() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2])
        state.values[2] = 4
        state.errorIndices = []
        state.mistakeLimit = nil
        state.mistakeCount = 4

        let model = GameViewModel(
            initialState: state,
            progressStore: repo, recordStore: repo
        )

        #expect(model.state.mistakeCount == 4)
        #expect(model.state.mistakeLimit == nil)
        #expect(model.state.isFailed == false)
        #expect(model.state.errorIndices == [2])
        #expect(repo.deletedPuzzleIDs.isEmpty)
    }

    @Test func modeChangesAreSaved() {
        let repo = FakeGameProgressStore()
        let model = GameViewModel(
            initialState: Self.state(emptyIndices: [2]), progressStore: repo, recordStore: repo)

        model.handleTogglePencil()
        model.handleNumberLongPress(number: 7)

        #expect(repo.savedStates.count == 2)
        #expect(repo.savedStates[0].inputMode == .pencil)
        #expect(repo.savedStates[1].fixedMode == .active(number: 7))
    }

    @Test func longPressFixedModeClearsSelectionFocus() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2, 3])
        state.selectedIndices = [2]
        state.highlightedNumber = 3
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleNumberLongPress(number: 7)

        #expect(model.state.selectedIndices.isEmpty == true)
        #expect(model.state.fixedMode == .active(number: 7))
        #expect(model.state.highlightedNumber == 7)
        #expect(repo.savedStates.last?.selectedIndices.isEmpty == true)
    }

    @Test func completionRecordFailureKeepsProgressRetryable() {
        let repo = FakeGameProgressStore()
        repo.recordCompletionError = TestRepositoryError.forced
        let model = GameViewModel(
            initialState: Self.state(emptyIndices: [2]), progressStore: repo, recordStore: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 3)

        #expect(model.state.isCompleted == true)
        #expect(repo.deletedPuzzleIDs.isEmpty)
        #expect(repo.savedStates.last?.isCompleted == true)
        #expect(repo.savedStates.last?.hasRecordedCompletion == false)
    }

    /// 6-1 회귀: 완료 기록 실패로 남은 터미널 진행을 홈이 정리할 때도 0점이 아니라
    /// 동일한 점수 정책을 사용해야 한다. 두 호출은 실제 게임 완료와 홈 재진입을 각각 재현한다.
    @Test func terminalCompletionRetryRecordsCalculatedScore() throws {
        let repo = FakeGameProgressStore()
        repo.recordCompletionError = TestRepositoryError.forced
        var completedState = Self.state(emptyIndices: [2])
        completedState.values[2] = completedState.solutionBoard[2]
        // 정답 확정 칸은 봉인 점수를 가져야 cellScores 불변식을 만족한다(스냅샷 왕복 통과).
        completedState.cellScores[2] = ScoreCalculator.cellScore(
            elapsedSeconds: 600, difficulty: completedState.difficulty)
        completedState.isCompleted = true
        completedState.completedAt = Date(timeIntervalSince1970: 1_000)
        completedState.elapsedSeconds = 600
        completedState.mistakeCount = 2
        let finalizer = FinalizeTerminalGameUseCase(progressStore: repo, recordStore: repo)

        let stateAfterFailure = finalizer.execute(state: completedState)

        #expect(stateAfterFailure.hasRecordedCompletion == false)
        #expect(repo.savedStates.last == stateAfterFailure)
        #expect(repo.recordedScores.isEmpty)
        #expect(repo.deletedPuzzleIDs.isEmpty)

        repo.recordCompletionError = nil
        let restoredState = try #require(try repo.latestProgress())
        let stateAfterRetry = finalizer.execute(state: restoredState)

        #expect(stateAfterRetry.hasRecordedCompletion == true)
        #expect(repo.recordedScores == [ScoreCalculator.score(for: restoredState)])
        #expect(repo.recordedScores[0] > 0)
        #expect(repo.deletedPuzzleIDs == [restoredState.attemptID])
    }

    @Test func deleteFailureKeepsRecordedTerminalProgressForCleanupRetry() {
        let repo = FakeGameProgressStore()
        repo.deleteProgressError = TestRepositoryError.forced
        let model = GameViewModel(
            initialState: Self.state(emptyIndices: [2]), progressStore: repo, recordStore: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 3)

        #expect(repo.recordedStates.count == 1)
        #expect(repo.savedStates.last?.isCompleted == true)
        #expect(repo.savedStates.last?.hasRecordedCompletion == true)
    }

    @Test func deleteFailureRetryDoesNotRecordCompletionTwice() throws {
        let repo = FakeGameProgressStore()
        repo.deleteProgressError = TestRepositoryError.forced
        var state = Self.state(emptyIndices: [2])
        state.values[2] = state.solutionBoard[2]
        state.isCompleted = true
        state.completedAt = Date(timeIntervalSince1970: 1_000)
        let finalizer = FinalizeTerminalGameUseCase(progressStore: repo, recordStore: repo)

        finalizer.execute(state: state)
        let checkpoint = try #require(try repo.latestProgress())
        #expect(checkpoint.hasRecordedCompletion == true)
        #expect(repo.recordedStates.count == 1)

        repo.deleteProgressError = nil
        finalizer.execute(state: checkpoint)

        #expect(repo.recordedStates.count == 1)
        #expect(repo.deletedPuzzleIDs == [state.attemptID])
    }

    @Test func failedGameDeleteFailureRemainsRetryableWithoutCompletionRecord() throws {
        let repo = FakeGameProgressStore()
        repo.deleteProgressError = TestRepositoryError.forced
        var state = Self.state(emptyIndices: [2])
        state.isFailed = true
        let finalizer = FinalizeTerminalGameUseCase(progressStore: repo, recordStore: repo)

        finalizer.execute(state: state)
        let checkpoint = try #require(try repo.latestProgress())
        #expect(checkpoint.isFailed == true)
        #expect(repo.recordedStates.isEmpty)

        repo.deleteProgressError = nil
        finalizer.execute(state: checkpoint)

        #expect(repo.recordedStates.isEmpty)
        #expect(repo.deletedPuzzleIDs == [state.attemptID])
    }

    @Test func terminalCheckpointFailurePreventsRecordAndDelete() {
        let repo = FakeGameProgressStore()
        repo.saveProgressError = TestRepositoryError.forced
        var state = Self.state(emptyIndices: [2])
        state.values[2] = state.solutionBoard[2]
        state.isCompleted = true
        state.completedAt = Date(timeIntervalSince1970: 1_000)

        let returned = FinalizeTerminalGameUseCase(progressStore: repo, recordStore: repo).execute(
            state: state
        )

        #expect(returned == state)
        #expect(repo.recordedStates.isEmpty)
        #expect(repo.deletedPuzzleIDs.isEmpty)
    }

    @Test func terminalFinalizerIgnoresActiveState() {
        let repo = FakeGameProgressStore()
        let state = Self.state(emptyIndices: [2])

        let returned = FinalizeTerminalGameUseCase(progressStore: repo, recordStore: repo).execute(
            state: state
        )

        #expect(returned == state)
        #expect(repo.savedStates.isEmpty)
        #expect(repo.recordedStates.isEmpty)
        #expect(repo.deletedPuzzleIDs.isEmpty)
    }

    // MARK: - 난이도별 신기록 판정 (issue #4)

    /// 완료 기록을 만든다. attemptID/점수/시간/난이도를 지정해 축하 비교의 입력을 구성한다.
    private static func completedRecord(
        attemptID: String,
        difficulty: Difficulty,
        score: Int,
        elapsedSeconds: Int = 300
    ) -> CompletedGameRecord {
        CompletedGameRecord(
            id: attemptID,
            puzzleID: "puzzle-\(attemptID)",
            difficulty: difficulty,
            elapsedSeconds: elapsedSeconds,
            mistakeCount: 0,
            hintsUsed: 0,
            completedAt: Date(timeIntervalSince1970: 1_000),
            requiresGuessing: false,
            score: score
        )
    }

    /// 지정 attemptID로 완료 직전 상태를 만든다. 정답 한 칸(index 2)을 채우고 봉인 점수를 둬
    /// cellScores 불변식을 만족시킨다.
    private static func completedState(attemptID: String, elapsedSeconds: Int = 300) -> GameState {
        var state = Self.state(emptyIndices: [2])
        state.attemptID = attemptID
        state.elapsedSeconds = elapsedSeconds
        state.values[2] = state.solutionBoard[2]
        state.cellScores[2] = ScoreCalculator.cellScore(
            elapsedSeconds: state.elapsedSeconds, difficulty: state.difficulty)
        state.isCompleted = true
        state.completedAt = Date(timeIntervalSince1970: 2_000)
        return state
    }

    @Test func firstCompletionForDifficultyIsBestScore() {
        // 같은 난이도 첫 기록은 비교 대상이 없으니 최고 점수로 축하한다.
        let repo = FakeGameProgressStore()
        let finalizer = FinalizeTerminalGameUseCase(progressStore: repo, recordStore: repo)

        let result = finalizer.executeReportingStatus(state: Self.completedState(attemptID: "first"))

        #expect(result.celebration == .bestScore)
    }

    @Test func higherScoreThanPriorBestIsBestScore() {
        let repo = FakeGameProgressStore()
        let newState = Self.completedState(attemptID: "new")
        let newScore = ScoreCalculator.score(for: newState)
        // 점수는 경신, 시간은 기존이 더 빨라 최단 시간이 아니게 한다 → bestScore만 성립.
        repo.recordedStates = [
            Self.completedRecord(
                attemptID: "old", difficulty: newState.difficulty, score: newScore - 1,
                elapsedSeconds: newState.elapsedSeconds - 10)
        ]
        let finalizer = FinalizeTerminalGameUseCase(progressStore: repo, recordStore: repo)

        let result = finalizer.executeReportingStatus(state: newState)

        #expect(result.celebration == .bestScore)
    }

    @Test func fasterTimeOnlyIsBestTime() {
        let repo = FakeGameProgressStore()
        let newState = Self.completedState(attemptID: "new", elapsedSeconds: 100)
        let newScore = ScoreCalculator.score(for: newState)
        // 시간은 경신(100 < 300), 점수는 기존이 더 높아 bestScore가 아니게 한다 → bestTime만 성립.
        repo.recordedStates = [
            Self.completedRecord(
                attemptID: "old", difficulty: newState.difficulty, score: newScore + 1,
                elapsedSeconds: 300)
        ]
        let finalizer = FinalizeTerminalGameUseCase(progressStore: repo, recordStore: repo)

        let result = finalizer.executeReportingStatus(state: newState)

        #expect(result.celebration == .bestTime)
    }

    @Test func bestScoreOutranksBestTimeWhenBothHold() {
        let repo = FakeGameProgressStore()
        let newState = Self.completedState(attemptID: "new", elapsedSeconds: 100)
        let newScore = ScoreCalculator.score(for: newState)
        // 점수·시간 둘 다 경신. 우선순위상 bestScore가 선택된다.
        repo.recordedStates = [
            Self.completedRecord(
                attemptID: "old", difficulty: newState.difficulty, score: newScore - 1,
                elapsedSeconds: 300)
        ]
        let finalizer = FinalizeTerminalGameUseCase(progressStore: repo, recordStore: repo)

        let result = finalizer.executeReportingStatus(state: newState)

        #expect(result.celebration == .bestScore)
    }

    @Test func neitherScoreNorTimeImprovedIsNoCelebration() {
        let repo = FakeGameProgressStore()
        let newState = Self.completedState(attemptID: "new")
        let newScore = ScoreCalculator.score(for: newState)
        // 점수 동점·시간 더 빠른 기존 기록 → 경신 없음.
        repo.recordedStates = [
            Self.completedRecord(
                attemptID: "old", difficulty: newState.difficulty, score: newScore,
                elapsedSeconds: newState.elapsedSeconds - 10)
        ]
        let finalizer = FinalizeTerminalGameUseCase(progressStore: repo, recordStore: repo)

        let result = finalizer.executeReportingStatus(state: newState)

        #expect(result.celebration == nil)
    }

    @Test func priorBestInOtherDifficultyDoesNotBlockBestScore() {
        let repo = FakeGameProgressStore()
        let newState = Self.completedState(attemptID: "new")  // .easy
        // 다른 난이도(.hard)에 기록이 있어도 이 난이도의 첫 기록이면 최고 점수로 축하한다.
        repo.recordedStates = [
            Self.completedRecord(attemptID: "hard", difficulty: .hard, score: 999_999)
        ]
        let finalizer = FinalizeTerminalGameUseCase(progressStore: repo, recordStore: repo)

        let result = finalizer.executeReportingStatus(state: newState)

        #expect(result.celebration == .bestScore)
    }

    @Test func idempotentRetryDoesNotReportCelebrationAgain() throws {
        // 삭제 실패로 완료 기록이 남은 상태에서 재시도하면, 두 번째 패스는 insert를 건너뛰므로
        // 축하를 다시 보고하지 않는다(이미 저장된 자기 기록과 비교해 경신이 아니게 된다).
        let repo = FakeGameProgressStore()
        repo.deleteProgressError = TestRepositoryError.forced
        let finalizer = FinalizeTerminalGameUseCase(progressStore: repo, recordStore: repo)

        let first = finalizer.executeReportingStatus(state: Self.completedState(attemptID: "retry"))
        #expect(first.celebration == .bestScore)
        #expect(repo.recordedStates.count == 1)

        repo.deleteProgressError = nil
        let checkpoint = try #require(try repo.latestProgress())
        let second = finalizer.executeReportingStatus(state: checkpoint)

        #expect(second.celebration == nil)
        #expect(repo.recordedStates.count == 1)
    }

    @Test func snapshotRejectsInvalidStoredValues() {
        var snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        snapshot.selectedIndices = [81]
        #expect(snapshot.restoreState() == nil)

        snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        snapshot.fixedNumber = 10
        #expect(snapshot.restoreState() == nil)

        snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        snapshot.pencilMarks[2] = [0]
        #expect(snapshot.restoreState() == nil)

        // 적용된 후보 제거가 정답 후보를 지운 상태는 이후 힌트를 건너뛰게 하므로 거부한다.
        snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        snapshot.appliedHintSteps = [
            GameStateSnapshot.AppliedHintStepPayload(
                Self.appliedStep(index: 2, values: [snapshot.solutionBoard[2]]))
        ]
        #expect(snapshot.restoreState() == nil)

        // 값이 채워진 칸에는 후보 제거 상태가 남을 수 없다. 이후 erase에서 되살아나는 것을 막는다.
        snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        snapshot.appliedHintSteps = [
            GameStateSnapshot.AppliedHintStepPayload(Self.appliedStep(index: 0, values: [2]))
        ]
        #expect(snapshot.restoreState() == nil)

        // 적용 원장에는 후보 제거 기법만 들어간다. placement 기법을 가장한 payload는 거부한다.
        snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        var invalidAppliedStep = GameStateSnapshot.AppliedHintStepPayload(
            Self.appliedStep(index: 2, values: [1]))
        invalidAppliedStep.techniqueRaw = SolveTechnique.nakedSingle.rawValue
        snapshot.appliedHintSteps = [invalidAppliedStep]
        #expect(snapshot.restoreState() == nil)

        // 기법 이름만 맞아도 패턴 칸 수 등 기법 구조가 맞지 않으면 provenance로 복원하지 않는다.
        snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        var malformedAppliedStep = GameStateSnapshot.AppliedHintStepPayload(
            Self.appliedStep(index: 2, values: [1]))
        malformedAppliedStep.evidence.removeLast()
        snapshot.appliedHintSteps = [malformedAppliedStep]
        #expect(snapshot.restoreState() == nil)

        snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        snapshot.isGiven[2] = true
        #expect(snapshot.restoreState() == nil)

        snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        snapshot.values[0] = 9
        #expect(snapshot.restoreState() == nil)

        snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        snapshot.isCompleted = true
        #expect(snapshot.restoreState() == nil)

        snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        snapshot.inputModeRaw = "invalid"
        #expect(snapshot.restoreState() == nil)

        snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        snapshot.hintsUsed = -1
        #expect(snapshot.restoreState() == nil)

        // 알 수 없는 상위 버전은 거부한다.
        snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        snapshot.version = GameStateSnapshot.currentVersion + 1
        #expect(snapshot.restoreState() == nil)

        // 현재 snapshot 타입의 직접 검증은 버전 불일치를 거부한다. 공개 v7 변환은 raw Data를
        // 받는 `GameStateSnapshot.restore(from:)`의 버전별 codec 경계에서만 수행한다.
        snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        snapshot.version = GameStateSnapshot.currentVersion - 1
        #expect(snapshot.restoreState() == nil)

        // cellScores 불변식 위반: 점수를 가진 빈 칸은 거부한다.
        snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        snapshot.cellScores[2] = 500  // 칸 2는 비어 있는데 점수가 있다 → 불일치
        #expect(snapshot.restoreState() == nil)

        // cellScores 불변식 위반: 정답 확정 칸인데 점수가 없다.
        var filled = Self.state(emptyIndices: [2])
        filled.values[2] = filled.solutionBoard[2]  // 정답 확정
        snapshot = GameStateSnapshot(state: filled)
        snapshot.cellScores[2] = nil  // 점수 없음 → 불일치
        #expect(snapshot.restoreState() == nil)
    }

    /// 봉인된 cellScores가 저장·복원 왕복에서 보존된다(불변식을 만족하는 상태).
    @Test func snapshotRoundTripsSealedCellScores() throws {
        var state = Self.state(emptyIndices: [2])
        state.values[2] = state.solutionBoard[2]  // 정답 확정
        state.cellScores[2] = 777
        let data = try JSONEncoder().encode(GameStateSnapshot(state: state))
        let restored = try #require(
            try JSONDecoder().decode(GameStateSnapshot.self, from: data).restoreState())
        #expect(restored.cellScores[2] == 777)
        #expect(restored == state)
    }

    /// 새로 기록하는 payload에는 제거된 키가 없다(합성 encode가 되살리지 않는다).
    @Test func snapshotEncodesCurrentVersionWithoutRemovedKeys() throws {
        let encoded = try JSONEncoder().encode(GameStateSnapshot(state: Self.state(emptyIndices: [2])))
        let payload = try #require(
            try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        #expect(payload["version"] as? Int == GameStateSnapshot.currentVersion)
        #expect(payload["hintTargetIndices"] == nil)
        #expect(payload["errorModeRaw"] == nil)
        // 왕복이 성립한다.
        let decoded = try JSONDecoder().decode(GameStateSnapshot.self, from: encoded)
        #expect(decoded.version == GameStateSnapshot.currentVersion)
        #expect(decoded.restoreState() != nil)
    }

    @Test func snapshotPreservesUnknownFutureVersionSoItIsRejected() throws {
        let state = Self.state(emptyIndices: [2])
        let baseline = try JSONEncoder().encode(GameStateSnapshot(state: state))
        var payload = try #require(
            try JSONSerialization.jsonObject(with: baseline) as? [String: Any]
        )
        payload["version"] = GameStateSnapshot.currentVersion + 1

        let decoded = try JSONDecoder().decode(
            GameStateSnapshot.self,
            from: try JSONSerialization.data(withJSONObject: payload)
        )

        // 상위 버전을 현재 버전으로 덮어쓰면 알 수 없는 포맷을 잘못 수용하게 된다.
        #expect(decoded.version == GameStateSnapshot.currentVersion + 1)
        #expect(decoded.restoreState() == nil)
    }

    @Test func snapshotRoundTripsState() throws {
        var state = Self.state(emptyIndices: [2, 3])
        state.selectedIndices = [2, 3]
        state.highlightedNumber = 7
        state.fixedMode = .active(number: 7)
        state.inputMode = .pencil
        state.pencilMarks[2] = [1, 7]
        state.values[3] = 9
        state.errorIndices = [3]
        state.elapsedSeconds = 125

        let data = try JSONEncoder().encode(GameStateSnapshot(state: state))
        let restored = try #require(try JSONDecoder().decode(GameStateSnapshot.self, from: data).restoreState())

        #expect(restored == state)
    }

    /// 적용한 후보 제거는 저장·복원되고, 빈 상태도 현재 출시 전 포맷에 명시적으로 기록한다.
    @Test func snapshotRoundTripsAppliedHintSteps() throws {
        var state = Self.state(emptyIndices: [2, 3])
        state.appliedHintSteps = [Self.appliedStep(index: 2, values: [1, 6])]
        let data = try JSONEncoder().encode(GameStateSnapshot(state: state))
        let restored = try #require(
            try JSONDecoder().decode(GameStateSnapshot.self, from: data).restoreState())
        #expect(restored.appliedHintEliminations[2] == [1, 6])
        #expect(restored == state)

        let emptyPayload = try #require(
            try JSONSerialization.jsonObject(
                with: try JSONEncoder().encode(GameStateSnapshot(state: Self.state(emptyIndices: [2])))
            ) as? [String: Any]
        )
        #expect((emptyPayload["appliedHintSteps"] as? [[String: Any]])?.isEmpty == true)
    }

    @Test func completionCapturesInjectedClockExactlyOnce() {
        let repo = FakeGameProgressStore()
        let completedAt = Date(timeIntervalSince1970: 12_345)
        let model = GameViewModel(
            initialState: Self.state(emptyIndices: [2]),
            progressStore: repo,
            recordStore: repo,
            clock: { completedAt }
        )

        model.handleTap(index: 2)
        model.handleNumberTap(number: 3)

        #expect(model.state.completedAt == completedAt)
        #expect(repo.recordedStates.first?.completedAt == completedAt)
    }

    @Test func snapshotRejectsCompletedAndFailedAtTheSameTime() {
        var completed = Self.state(emptyIndices: [2])
        completed.values[2] = completed.solutionBoard[2]
        completed.markCompleted(at: Date(timeIntervalSince1970: 1))
        var snapshot = GameStateSnapshot(state: completed)
        snapshot.isFailed = true

        #expect(snapshot.restoreState() == nil)
    }

    @Test func swiftDataCompletionRecordIsIdempotentForAttempt() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: PuzzleProgress.self, GameRecord.self, configurations: configuration)
        let repository = SwiftDataGameRecordStore(context: container.mainContext)
        var state = Self.state(emptyIndices: [2])
        state.skeletonID = "skeleton-fixture"
        state.values[2] = 3
        state.isCompleted = true
        state.completedAt = Date(timeIntervalSince1970: 1_000)
        let record = try #require(CompletedGameRecord(state: state, score: 0))

        try repository.save(record)
        try repository.save(record)

        let records = try container.mainContext.fetch(FetchDescriptor<GameRecord>())
        #expect(records.count == 1)
        #expect(records.first?.id == "fixture")
        #expect(records.first?.skeletonID == "skeleton-fixture")
        #expect(try repository.fetchAll().first?.skeletonID == "skeleton-fixture")
    }

    @Test func latestProgressSkipsCleanupRowsAndReturnsOlderValidProgress() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: PuzzleProgress.self, GameRecord.self, configurations: configuration)
        let repository = SwiftDataGameProgressStore(context: container.mainContext)
        let encoder = JSONEncoder()

        var validState = Self.state(emptyIndices: [2])
        validState.attemptID = "attempt-valid"
        validState.puzzleID = "valid"
        let validProgress = PuzzleProgress(
            state: validState,
            snapshotData: try encoder.encode(GameStateSnapshot(state: validState))
        )
        validProgress.updatedAt = Date(timeIntervalSince1970: 100)

        var failedState = Self.state(emptyIndices: [2])
        failedState.attemptID = "attempt-failed"
        failedState.puzzleID = "failed"
        failedState.isFailed = true
        let failedProgress = PuzzleProgress(
            state: failedState,
            snapshotData: try encoder.encode(GameStateSnapshot(state: failedState))
        )
        failedProgress.updatedAt = Date(timeIntervalSince1970: 200)

        var completedState = Self.state(emptyIndices: [2])
        completedState.attemptID = "attempt-completed"
        completedState.puzzleID = "completed"
        completedState.values[2] = completedState.solutionBoard[2]
        // 정답 확정 칸은 봉인 점수를 가져야 cellScores 불변식을 만족한다(스냅샷 왕복 통과).
        completedState.cellScores[2] = ScoreCalculator.cellScore(
            elapsedSeconds: 0, difficulty: completedState.difficulty)
        completedState.markCompleted(at: Date(timeIntervalSince1970: 150))
        let completedProgress = PuzzleProgress(
            state: completedState,
            snapshotData: try encoder.encode(GameStateSnapshot(state: completedState))
        )
        completedProgress.updatedAt = Date(timeIntervalSince1970: 250)

        var corruptState = Self.state(emptyIndices: [2])
        corruptState.attemptID = "attempt-corrupt"
        corruptState.puzzleID = "corrupt"
        let corruptProgress = PuzzleProgress(state: corruptState, snapshotData: Data([0]))
        corruptProgress.updatedAt = Date(timeIntervalSince1970: 300)

        container.mainContext.insert(validProgress)
        container.mainContext.insert(failedProgress)
        container.mainContext.insert(completedProgress)
        container.mainContext.insert(corruptProgress)
        try container.mainContext.save()

        let restored = try repository.loadProgresses()
        let remaining = try container.mainContext.fetch(FetchDescriptor<PuzzleProgress>())

        #expect(restored.active?.puzzleID == "valid")
        #expect(restored.terminal.map(\.puzzleID) == ["completed", "failed"])
        #expect(Set(remaining.map(\.puzzleID)) == ["valid", "failed", "completed"])
    }

    // MARK: - 6-5 칸 소유 점수

    /// 정답 칸을 확정하면 그 순간 경과초로 칸점수가 봉인되고 판 점수가 그만큼 오른다.
    @Test func correctCellSealsScoreAtPlacementTime() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2, 3])
        state.elapsedSeconds = 10
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        let before = model.score
        model.handleTap(index: 2)
        model.handleNumberTap(number: state.solutionBoard[2])

        let expectedCell = ScoreCalculator.cellScore(elapsedSeconds: 10, difficulty: .easy)
        #expect(model.state.cellScores[2] == expectedCell)
        #expect(model.score == before + expectedCell)
    }

    /// 봉인 점수가 그 순간 경과초에 의존한다(순서/경로 의존). 10초 봉인 > 100초 봉인.
    @Test func sealedScoreDependsOnPlacementTime() {
        func sealedAt(seconds: Int) -> Int {
            let repo = FakeGameProgressStore()
            var state = Self.state(emptyIndices: [2, 3])
            state.elapsedSeconds = seconds
            let model = GameViewModel(
                initialState: state, progressStore: repo, recordStore: repo)
            model.handleTap(index: 2)
            model.handleNumberTap(number: state.solutionBoard[2])
            return model.state.cellScores[2] ?? -1
        }
        #expect(sealedAt(seconds: 10) > sealedAt(seconds: 100))
    }

    /// undo하면 봉인 점수가 보드와 함께 사라진다(판 점수 복귀).
    @Test func undoRemovesSealedScoreWithBoard() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2, 3])
        state.elapsedSeconds = 10
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        let before = model.score
        model.handleTap(index: 2)
        model.handleNumberTap(number: state.solutionBoard[2])
        #expect(model.score > before)

        model.handleUndo()
        #expect(model.state.cellScores[2] == nil)
        #expect(model.score == before)
    }

    /// erase하면 봉인 점수가 사라지고, 재입력은 그 시점 경과초로 다시 봉인한다 — 파밍 이득 없음.
    @Test func eraseThenReenterIsNotFarmableAndRebasesScore() {
        let repo = FakeGameProgressStore()
        var state = Self.state(emptyIndices: [2, 3])
        state.elapsedSeconds = 10
        let model = GameViewModel(initialState: state, progressStore: repo, recordStore: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: state.solutionBoard[2])
        let firstSeal = model.state.cellScores[2]
        #expect(firstSeal != nil)

        // 지우면 그 칸 점수가 빠진다.
        model.handleTap(index: 2)
        model.handleErase()
        #expect(model.state.cellScores[2] == nil)

        // 시간이 흐른 뒤 재입력하면 더 낮은 점수로 재봉인(파밍 손해). 한 칸은 한 번만 기여.
        model.tick()
        model.tick()
        model.handleTap(index: 2)
        model.handleNumberTap(number: state.solutionBoard[2])
        let secondSeal = model.state.cellScores[2]
        #expect(secondSeal != nil)
        #expect(secondSeal! < firstSeal!)
        // 봉인 슬롯은 하나뿐이라 누적되지 않는다(점수는 재봉인값 하나만 반영).
        #expect(model.state.cellScores.compactMap { $0 }.count == 1)
    }

    private static func state(emptyIndices: Set<Int>) -> GameState {
        let solution = solvedValues()
        let puzzle = solution.enumerated().map { emptyIndices.contains($0.offset) ? nil : Optional($0.element) }
        return GameState(
            attemptID: "fixture",
            puzzleID: "puzzle-fixture",
            requestedDifficulty: .easy,
            difficulty: .easy,
            puzzleBoard: puzzle,
            solutionBoard: solution,
            isGiven: puzzle.map { $0 != nil },
            requiresGuessing: false
        )
    }

    private static func appliedStep(index: Int, values: [Int]) -> AppliedHintStep {
        let rowStart = (index / 9) * 9
        let patternIndices = (rowStart..<(rowStart + 9)).filter { $0 != index }.prefix(2)
        var focusValues = Array(Set(values)).sorted()
        if focusValues.count == 1 {
            focusValues.append(focusValues[0] == 9 ? 8 : 9)
            focusValues.sort()
        }
        return AppliedHintStep(
            technique: .nakedPair,
            evidence: patternIndices.map { HintEvidence(index: $0, role: .pattern) },
            constrainingHouses: [.row(index / 9)],
            eliminatingHouses: [.row(index / 9)],
            focusValues: focusValues,
            eliminations: [HintElimination(index: index, values: values.sorted(), cellCandidates: [])]
        )
    }

    private static func solvedValues() -> [Int] {
        (0..<81).map { index in
            let row = index / 9
            let column = index % 9
            return ((row * 3 + row / 3 + column) % 9) + 1
        }
    }

    private static func indices(for number: Int) -> [Int] {
        solvedValues().enumerated().compactMap { $0.element == number ? $0.offset : nil }
    }
}

@MainActor
private final class FakeGameProgressStore: LocalGameProgressStore, LocalGameRecordStore {
    var savedStates: [GameState] = []
    var deletedPuzzleIDs: [String] = []
    var recordedStates: [CompletedGameRecord] = []
    /// 기록된 점수. 6-1단계까지 이 인자는 버려지고 있었고(호출부가 `score: 0` 하드코딩),
    /// 그래서 점수가 실제로 저장되는지를 확인할 관측 지점이 없었다.
    var recordedScores: [Int] = []
    var saveProgressError: Error?
    var recordCompletionError: Error?
    var deleteProgressError: Error?
    private(set) var stageProgressCallCount = 0
    private(set) var saveProgressCallCount = 0

    func loadProgresses() throws -> RestoredGameProgresses {
        RestoredGameProgresses(
            active: savedStates.last(where: { !$0.isCompleted && !$0.isFailed }),
            terminal: savedStates.filter { $0.isCompleted || $0.isFailed }
        )
    }

    func latestProgress() throws -> GameState? {
        savedStates.last
    }

    func stageProgress(_ state: GameState) throws {
        stageProgressCallCount += 1
        if let saveProgressError {
            throw saveProgressError
        }
        savedStates.append(state)
    }

    func saveProgress(_ state: GameState) throws {
        saveProgressCallCount += 1
        if let saveProgressError {
            throw saveProgressError
        }
        savedStates.append(state)
    }

    func discardActiveProgresses() throws {
        if let deleteProgressError {
            throw deleteProgressError
        }
        savedStates.removeAll { !$0.isCompleted && !$0.isFailed }
    }

    func deleteProgress(attemptID: String) throws {
        if let deleteProgressError {
            throw deleteProgressError
        }
        deletedPuzzleIDs.append(attemptID)
    }

    func save(_ record: CompletedGameRecord) throws {
        if let recordCompletionError {
            throw recordCompletionError
        }
        recordedStates.append(record)
        recordedScores.append(record.score)
    }

    func fetchAll() throws -> [CompletedGameRecord] { recordedStates }
}

private enum TestRepositoryError: Error {
    case forced
}

/// 테스트 전용 타임아웃 오류. 취소 전파 회귀로 신호가 영원히 오지 않을 때, 테스트를
/// 900초 상한까지 매달아 두는 대신 즉시 실패시킨다(GameViewModelCancellationTests의
/// 동명 목적을 가진 SignalTimeoutError와 같은 패턴).
private struct AsyncSemaphoreTimeoutError: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

private final class AsyncSemaphore: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)

    func signal() {
        semaphore.signal()
    }

    /// 신호가 올 때까지 현재 스레드를 막는다(off-main 컨텍스트 전용). 회귀로 신호가
    /// 영원히 오지 않으면 bounded timeout 후 fatalError로 멈춰, 900초 watchdog까지
    /// 매달리는 대신 즉시 원인을 드러낸다. 이 메서드는 CPU-bound factory 클로저 안에서
    /// 동기적으로 호출되어 throw를 전파할 수 없으므로(non-throwing factory 시그니처),
    /// SignalTimeoutError를 throw하는 대신 fatalError로 실패를 알린다.
    func wait(timeoutSeconds: TimeInterval = 10) {
        guard semaphore.wait(timeout: .now() + timeoutSeconds) == .success else {
            fatalError("AsyncSemaphore.wait timed out after \(timeoutSeconds)s — 취소 전파 회귀 가능성")
        }
    }

    /// MainActor를 막지 않는 비차단 대기. bounded timeout 내에 신호가 오지 않으면 throw한다.
    func waitAsync(timeoutSeconds: TimeInterval = 10) async throws {
        let didSignal = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = self.semaphore.wait(timeout: .now() + timeoutSeconds)
                continuation.resume(returning: result == .success)
            }
        }
        guard didSignal else {
            throw AsyncSemaphoreTimeoutError(message: "신호를 \(timeoutSeconds)초 안에 받지 못했다(타임아웃)")
        }
    }
}
