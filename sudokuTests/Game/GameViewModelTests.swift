// GameViewModelTests.swift
// sudokuTests

import Foundation
import SwiftData
import Testing

@testable import sudoku

@MainActor
struct GameViewModelTests {
    @Test func givenCellDoesNotChange() {
        let repo = FakeGameProgressRepository()
        let model = GameViewModel(restoredState: Self.state(emptyIndices: [2]), repository: repo)

        model.handleTap(index: 0)
        model.handleNumberTap(number: 9)

        #expect(model.state?.values[0] == 1)
        #expect(model.state?.mistakeCount == 0)
    }

    @Test func normalInputRemovesPeerPencilMarks() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: [2, 3])
        state.pencilMarks[3] = [3]
        let model = GameViewModel(restoredState: state, repository: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 3)

        #expect(model.state?.values[2] == 3)
        #expect(model.state?.pencilMarks[3].contains(3) == false)
        #expect(repo.savedStates.count == 1)
    }

    @Test func pencilInputDoesNotCreateMistake() {
        let repo = FakeGameProgressRepository()
        let model = GameViewModel(restoredState: Self.state(emptyIndices: Set(0..<81)), repository: repo)

        model.handleTap(index: 2)
        model.handleTogglePencil()
        model.handleNumberTap(number: 9)

        #expect(model.state?.values[2] == nil)
        #expect(model.state?.pencilMarks[2] == [9])
        #expect(model.state?.mistakeCount == 0)
        #expect(model.state?.errorIndices.isEmpty == true)
    }

    @Test(arguments: [4, 36, 10])
    func pencilRejectsIndependentRowColumnAndBoxPeers(peer: Int) {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: Set(0..<81).subtracting([peer]))
        let number = state.values[peer]!
        state.inputMode = .pencil
        state.selectedIndices = [0]
        let model = GameViewModel(restoredState: state, repository: repo)

        model.handleNumberTap(number: number)
        // The board, undo stack, and saves stay untouched by a rejected pencil tap, but the
        // highlight transition (a mode change, not a value input) persists — mirroring the
        // fixed-mode dismissal fix in handleNumberTap.
        #expect(model.state?.values == state.values)
        #expect(model.state?.pencilMarks == state.pencilMarks)
        #expect(model.state?.highlightedNumber == number)
        #expect(model.rejectedPencilInput.indices == [0])
        #expect(model.rejectedPencilInput.tick == 1)
        #expect(!model.canUndo)
        #expect(repo.savedStates.isEmpty)

        model.handleNumberTap(number: number)
        #expect(model.rejectedPencilInput.tick == 2)
        model.handleUndo()
        #expect(model.rejectedPencilInput.tick == 2)
        #expect(model.state?.values == state.values)
        #expect(model.state?.pencilMarks == state.pencilMarks)
    }

    @Test(arguments: [AppSettings.ErrorMode.immediate, .manual], [false, true])
    func wrongPlacedValueBlocksUntilErasedOrReplaced(mode: AppSettings.ErrorMode, replace: Bool) {
        let repo = FakeGameProgressRepository()
        let model = GameViewModel(
            restoredState: Self.state(emptyIndices: Set(0..<81)),
            repository: repo,
            errorMode: mode
        )
        model.handleTap(index: 4)
        model.handleNumberTap(number: 9)  // The solution here is 5.
        model.handleTogglePencil()
        model.handleTap(index: 0)
        let before = model.state
        let saves = repo.savedStates.count

        model.handleNumberTap(number: 9)
        #expect(model.state?.values == before?.values)
        #expect(model.state?.pencilMarks == before?.pencilMarks)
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
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: Set(0..<81))
        state.values[4] = 9
        state.inputMode = .pencil
        state.selectedIndices = [0, 1, 80]
        state.pencilMarks[1] = [9]
        let model = GameViewModel(restoredState: state, repository: repo)
        let before = model.state

        model.handleNumberTap(number: 9)

        #expect(model.pencilMarks[0].isEmpty)
        #expect(model.pencilMarks[1].isEmpty)
        #expect(model.pencilMarks[80] == [9])
        #expect(model.rejectedPencilInput.indices == [0])
        #expect(model.rejectedPencilInput.tick == 1)
        #expect(model.mistakeCount == 0)
        #expect(model.state?.errorIndices == before?.errorIndices)
        #expect(repo.savedStates.count == 1)
        model.handleUndo()
        #expect(model.state == before)
        #expect(!model.canUndo)
        #expect(model.rejectedPencilInput.tick == 1)

        let restored = GameViewModel(restoredState: model.state, repository: repo)
        #expect(restored.rejectedPencilInput.tick == 0)
        #expect(restored.rejectedPencilInput.indices.isEmpty)
    }

    @Test func entirelyRejectedNumberTapPreservesUndoAndBoardButKeepsModeTransition() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: Set(0..<81))
        state.values[4] = 9
        state.inputMode = .pencil
        state.selectedIndices = [0, 1]
        state.fixedMode = .active(number: 2)
        state.highlightedNumber = 2
        let model = GameViewModel(restoredState: state, repository: repo)
        let original = model.state
        model.handleNumberTap(number: 2)
        let before = model.state
        let saves = repo.savedStates.count

        model.handleNumberTap(number: 9)
        // Board/pencil state and undo/save are untouched by a fully rejected number tap...
        #expect(model.state?.values == before?.values)
        #expect(model.state?.pencilMarks == before?.pencilMarks)
        #expect(model.state?.selectedIndices == before?.selectedIndices)
        #expect(repo.savedStates.count == saves)
        #expect(model.canUndo)
        // ...but the mode transition (fixed-mode deactivation + highlight) is NOT rolled back,
        // so tapping a number to dismiss fixed mode keeps working even when all cells are blocked.
        #expect(model.state?.highlightedNumber == 9)
        #expect(model.state?.fixedMode == .inactive)
        #expect(model.rejectedPencilInput.indices == [0, 1])
        model.handleUndo()
        #expect(model.state == original)
        #expect(!model.canUndo)
        #expect(model.rejectedPencilInput.tick == 1)
    }

    @Test func tappingSameNumberDismissesFixedModeEvenWhenAllCellsBlocked() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: Set(0..<81))
        state.values[4] = 9
        state.inputMode = .pencil
        state.selectedIndices = [0, 1]
        state.fixedMode = .active(number: 9)
        state.highlightedNumber = 9
        let model = GameViewModel(restoredState: state, repository: repo)

        // Cells 0 and 1 are row peers of cell 4 (value 9), so candidate 9 is fully blocked.
        model.handleNumberTap(number: 9)

        // Regression guard for the "same-number tap silently fails to dismiss fixed mode when
        // blocked" edge case: fixed mode must deactivate regardless of the rejected value input.
        #expect(model.state?.fixedMode == .inactive)
        #expect(model.rejectedPencilInput.indices == [0, 1])
        #expect(model.rejectedPencilInput.tick == 1)
        #expect(model.state?.pencilMarks[0].isEmpty == true)
        #expect(model.state?.pencilMarks[1].isEmpty == true)
        #expect(!model.canUndo)
    }

    @Test(arguments: [false, true])
    func fixedPencilInputRejectsWithoutChangingSelection(drag: Bool) {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: Set(0..<81))
        state.values[4] = 9
        state.inputMode = .pencil
        let model = GameViewModel(restoredState: state, repository: repo)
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
        #expect(model.state?.selectedIndices == [80])
        #expect(model.rejectedPencilInput.tick == 1)
        #expect(repo.savedStates.count == saves + 1)
        model.handleUndo()
        #expect(model.state == before)
        #expect(!model.canUndo)
        #expect(model.rejectedPencilInput.tick == 1)
    }

    @Test func conflictingPencilToggleOffDoesNotEmitRejection() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: Set(0..<81))
        state.values[4] = 9
        state.pencilMarks[0] = [9]
        state.selectedIndices = [0]
        state.inputMode = .pencil
        let model = GameViewModel(restoredState: state, repository: repo)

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
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: Set(0..<81))
        state.inputMode = .pencil
        state.selectedIndices = [0, 1]  // Same row, peers of each other.
        let model = GameViewModel(restoredState: state, repository: repo)

        model.handleNumberTap(number: 9)

        #expect(model.pencilMarks[0] == [9])
        #expect(model.pencilMarks[1] == [9])
        #expect(model.rejectedPencilInput.tick == 0)
        #expect(model.rejectedPencilInput.indices.isEmpty)
    }

    @Test func wrongInputIncrementsOnlyWhenCellNewlyBecomesWrong() {
        let repo = FakeGameProgressRepository()
        let model = GameViewModel(restoredState: Self.state(emptyIndices: [2]), repository: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 4)
        model.handleNumberTap(number: 4)

        #expect(model.state?.mistakeCount == 1)
        #expect(model.state?.errorIndices == [2])
    }

    @Test func changingWrongValueToDifferentWrongValueIncrementsMistake() {
        let repo = FakeGameProgressRepository()
        let model = GameViewModel(restoredState: Self.state(emptyIndices: [2]), repository: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 4)
        model.handleNumberTap(number: 5)

        #expect(model.state?.values[2] == 5)
        #expect(model.state?.mistakeCount == 2)
        #expect(model.state?.errorIndices == [2])
    }

    @Test func mistakeLimitFailsGameAndBlocksFurtherInput() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: [2, 3])
        state.mistakeLimit = 2
        let model = GameViewModel(restoredState: state, repository: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 4)
        model.handleTap(index: 3)
        model.handleNumberTap(number: 5)
        model.handleTap(index: 2)
        model.handleNumberTap(number: 3)

        #expect(model.state?.mistakeCount == 2)
        #expect(model.state?.isFailed == true)
        #expect(model.state?.values[2] == 4)
        #expect(repo.deletedPuzzleIDs == ["fixture"])
    }

    @Test func multiSelectionWrongInputStopsAtMistakeLimit() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: [2, 3, 4])
        state.selectedIndices = [2, 3, 4]
        state.mistakeLimit = 3
        state.mistakeCount = 2
        let model = GameViewModel(restoredState: state, repository: repo)

        model.handleNumberTap(number: 9)

        let changedCount = [2, 3, 4].filter { model.state?.values[$0] == 9 }.count
        #expect(changedCount == 1)
        #expect(model.state?.mistakeCount == 3)
        #expect(model.state?.isFailed == true)
        #expect(repo.deletedPuzzleIDs == ["fixture"])
    }

    @Test func fixedModeAdvancesWhenPinnedNumberIsCompleted() {
        let repo = FakeGameProgressRepository()
        let twoIndices = Self.indices(for: 2)
        let threeIndex = Self.indices(for: 3)[0]
        let target = twoIndices[0]
        var state = Self.state(emptyIndices: Set(twoIndices + [threeIndex]))
        for index in twoIndices.dropFirst() {
            state.values[index] = 2
        }
        state.fixedMode = .active(number: 2)
        state.highlightedNumber = 2
        let model = GameViewModel(restoredState: state, repository: repo)

        model.handleTap(index: target)

        #expect(model.state?.values[target] == 2)
        #expect(model.state?.fixedMode == .active(number: 3))
        #expect(model.state?.highlightedNumber == 3)
    }

    @Test func fixedModeWrapsFromNineToOneWhenCompleted() {
        let repo = FakeGameProgressRepository()
        let nineIndices = Self.indices(for: 9)
        let oneIndex = Self.indices(for: 1)[0]
        let target = nineIndices[0]
        var state = Self.state(emptyIndices: Set(nineIndices + [oneIndex]))
        for index in nineIndices.dropFirst() {
            state.values[index] = 9
        }
        state.fixedMode = .active(number: 9)
        let model = GameViewModel(restoredState: state, repository: repo)

        model.handleTap(index: target)

        #expect(model.state?.values[target] == 9)
        #expect(model.state?.fixedMode == .active(number: 1))
        #expect(model.state?.highlightedNumber == 1)
    }

    @Test func fixedModeSkipsAlreadyCompletedNumbers() {
        let repo = FakeGameProgressRepository()
        let threeIndices = Self.indices(for: 3)
        let fiveIndex = Self.indices(for: 5)[0]
        let target = threeIndices[0]
        var state = Self.state(emptyIndices: Set(threeIndices + [fiveIndex]))
        for index in threeIndices.dropFirst() {
            state.values[index] = 3
        }
        state.fixedMode = .active(number: 3)
        let model = GameViewModel(restoredState: state, repository: repo)

        model.handleTap(index: target)

        #expect(model.state?.values[target] == 3)
        #expect(model.state?.fixedMode == .active(number: 5))
        #expect(model.state?.highlightedNumber == 5)
    }

    @Test func fixedModeDoesNotAdvanceWhenDisplayedCountIsFullOnlyBecauseOfWrongValue() {
        let repo = FakeGameProgressRepository()
        let twoIndices = Self.indices(for: 2)
        let missingCorrectTwo = twoIndices[0]
        let wrongTwoIndex = Self.indices(for: 3)[0]
        var state = Self.state(emptyIndices: Set(twoIndices + [wrongTwoIndex]))
        for index in twoIndices.dropFirst() {
            state.values[index] = 2
        }
        state.fixedMode = .active(number: 2)
        let model = GameViewModel(restoredState: state, repository: repo)

        model.handleTap(index: wrongTwoIndex)

        #expect(model.remainingCounts[2] == 0)
        #expect(model.state?.values[missingCorrectTwo] == nil)
        #expect(model.state?.values[wrongTwoIndex] == 2)
        #expect(model.state?.errorIndices == [wrongTwoIndex])
        #expect(model.state?.fixedMode == .active(number: 2))
        #expect(model.state?.highlightedNumber == 2)
    }

    @Test func undoRestoresValuesPencilsAndErrors() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: [2, 3])
        state.pencilMarks[3] = [4]
        let model = GameViewModel(restoredState: state, repository: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 4)
        model.handleUndo()

        #expect(model.state?.values[2] == nil)
        #expect(model.state?.pencilMarks[3] == [4])
        // undo는 보드를 되돌리지만 판 단위 누적값은 되돌리지 않는다. 이전 구현은 undo 스냅샷이
        // mistakeCount 증가보다 먼저 쌓여 오답 수가 0으로 돌아갔고, 그 결과 오답 제한을
        // undo로 무한히 우회할 수 있었다. 이 테스트가 그 우회를 고정하고 있었으므로 값을 고쳤다.
        #expect(model.state?.mistakeCount == 1)
        #expect(model.state?.errorIndices.isEmpty == true)
    }

    @Test func undoDoesNotRollBackMistakeCountOrLetPlayerBypassMistakeLimit() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: [2, 3, 4])
        state.mistakeLimit = 2
        let model = GameViewModel(restoredState: state, repository: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 4)  // 오답 1
        model.handleUndo()
        #expect(model.state?.mistakeCount == 1)
        #expect(model.state?.values[2] == nil)

        model.handleTap(index: 3)
        model.handleNumberTap(number: 5)  // 오답 2 → 제한 도달
        #expect(model.state?.mistakeCount == 2)
        #expect(model.state?.isFailed == true)
    }

    @Test func undoDoesNotRollBackElapsedTime() {
        let repo = FakeGameProgressRepository()
        let model = GameViewModel(restoredState: Self.state(emptyIndices: [2, 3]), repository: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 4)
        model.tick()
        model.tick()
        model.handleUndo()

        #expect(model.state?.elapsedSeconds == 2)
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
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: [2, 3])
        state.selectedIndices = [2]
        state.highlightedNumber = 4
        state.fixedMode = .active(number: 4)
        let model = GameViewModel(restoredState: state, repository: repo)

        model.handleNumberTap(number: 3)
        model.handleUndo()

        #expect(model.state?.values[2] == nil)
        #expect(model.state?.selectedIndices == [2])
        #expect(model.state?.highlightedNumber == 4)
        #expect(model.state?.fixedMode == .active(number: 4))
    }

    @Test func undoAfterFixedModeCellTapRestoresPreActionSelection() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: [2, 3])
        state.selectedIndices = [3]
        state.highlightedNumber = 3
        state.fixedMode = .active(number: 3)
        let model = GameViewModel(restoredState: state, repository: repo)

        model.handleTap(index: 2)
        model.handleUndo()

        #expect(model.state?.values[2] == nil)
        #expect(model.state?.selectedIndices == [3])
        #expect(model.state?.highlightedNumber == 3)
        #expect(model.state?.fixedMode == .active(number: 3))
    }

    @Test func undoAfterFixedModeDragRestoresPreActionSelection() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: [2, 3, 4])
        state.selectedIndices = [4]
        state.highlightedNumber = 3
        state.fixedMode = .active(number: 3)
        let model = GameViewModel(restoredState: state, repository: repo)

        model.handleDragBegin()
        model.handleDragSelect(index: 2)
        model.handleUndo()

        #expect(model.state?.values[2] == nil)
        #expect(model.state?.selectedIndices == [4])
        #expect(model.state?.highlightedNumber == 3)
        #expect(model.state?.fixedMode == .active(number: 3))
    }

    @Test func eraseClearsValueAndError() {
        let repo = FakeGameProgressRepository()
        let model = GameViewModel(restoredState: Self.state(emptyIndices: [2]), repository: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 4)
        model.handleErase()

        #expect(model.state?.values[2] == nil)
        #expect(model.state?.errorIndices.isEmpty == true)
        #expect(model.state?.mistakeCount == 1)
    }

    @Test func failedGameIgnoresGameplayInteractions() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: [2, 3])
        state.selectedIndices = [2]
        state.highlightedNumber = 3
        state.fixedMode = .active(number: 3)
        state.isFailed = true
        let model = GameViewModel(restoredState: state, repository: repo)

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

    @Test func completionDeletesProgressAndRecordsGameOnce() {
        let repo = FakeGameProgressRepository()
        let model = GameViewModel(restoredState: Self.state(emptyIndices: [2]), repository: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 3)
        model.handleUndo()

        #expect(model.state?.isCompleted == true)
        #expect(repo.deletedPuzzleIDs == ["fixture"])
        #expect(repo.recordedStates.count == 1)
    }

    @Test func restoredStateNormalizesCurrentErrorSettings() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: [2])
        state.values[2] = 4
        state.errorIndices = [2]
        state.mistakeLimit = 3

        let model = GameViewModel(
            restoredState: state,
            repository: repo,
            errorMode: .manual,
            errorLimitEnabled: false
        )

        #expect(model.state?.errorIndices.isEmpty == true)
        #expect(model.state?.mistakeLimit == nil)
    }

    @Test func restoredStateRecalculatesImmediateErrors() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: [2])
        state.values[2] = 4
        state.errorIndices = []
        state.mistakeLimit = nil

        let model = GameViewModel(
            restoredState: state,
            repository: repo,
            errorMode: .immediate,
            errorLimitEnabled: true
        )

        #expect(model.state?.errorIndices == [2])
        #expect(model.state?.mistakeLimit == 3)
    }

    @Test func restoredStateAtEnabledMistakeLimitBecomesFailedAndDeletesProgress() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: [2])
        state.values[2] = 4
        state.errorIndices = []
        state.mistakeLimit = nil
        state.mistakeCount = 4

        let model = GameViewModel(
            restoredState: state,
            repository: repo,
            errorMode: .immediate,
            errorLimitEnabled: true
        )
        model.startIfNeeded()

        #expect(model.state?.mistakeCount == 3)
        #expect(model.state?.isFailed == true)
        #expect(model.state?.errorIndices == [2])
        #expect(repo.deletedPuzzleIDs == ["fixture"])
    }

    @Test func modeChangesAreSaved() {
        let repo = FakeGameProgressRepository()
        let model = GameViewModel(restoredState: Self.state(emptyIndices: [2]), repository: repo)

        model.handleTogglePencil()
        model.handleNumberLongPress(number: 7)

        #expect(repo.savedStates.count == 2)
        #expect(repo.savedStates[0].inputMode == .pencil)
        #expect(repo.savedStates[1].fixedMode == .active(number: 7))
    }

    @Test func longPressFixedModeClearsSelectionFocus() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: [2, 3])
        state.selectedIndices = [2]
        state.highlightedNumber = 3
        let model = GameViewModel(restoredState: state, repository: repo)

        model.handleNumberLongPress(number: 7)

        #expect(model.state?.selectedIndices.isEmpty == true)
        #expect(model.state?.fixedMode == .active(number: 7))
        #expect(model.state?.highlightedNumber == 7)
        #expect(repo.savedStates.last?.selectedIndices.isEmpty == true)
    }

    @Test func completionRecordFailureKeepsProgressRetryable() {
        let repo = FakeGameProgressRepository()
        repo.recordCompletionError = TestRepositoryError.forced
        let model = GameViewModel(restoredState: Self.state(emptyIndices: [2]), repository: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 3)

        #expect(model.state?.isCompleted == true)
        #expect(repo.deletedPuzzleIDs.isEmpty)
        #expect(repo.savedStates.last?.isCompleted == true)
        #expect(repo.savedStates.last?.hasRecordedCompletion == false)
    }

    @Test func restoredCompletedProgressRetriesRecordThenDeletes() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: [2])
        state.values[2] = 3
        state.isCompleted = true
        let model = GameViewModel(restoredState: state, repository: repo)

        model.startIfNeeded()

        #expect(repo.recordedStates.count == 1)
        #expect(repo.deletedPuzzleIDs == ["fixture"])
        #expect(model.state?.hasRecordedCompletion == true)
    }

    @Test func completedProgressWithRecordedCompletionOnlyRetriesDelete() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: [2])
        state.values[2] = 3
        state.isCompleted = true
        state.hasRecordedCompletion = true
        let model = GameViewModel(restoredState: state, repository: repo)

        model.startIfNeeded()

        #expect(repo.recordedStates.isEmpty)
        #expect(repo.deletedPuzzleIDs == ["fixture"])
    }

    @Test func restoredFailedProgressRetriesDeleteWithoutSavingActiveProgress() {
        let repo = FakeGameProgressRepository()
        var state = Self.state(emptyIndices: [2])
        state.isFailed = true
        let model = GameViewModel(restoredState: state, repository: repo)

        model.startIfNeeded()

        #expect(repo.deletedPuzzleIDs == ["fixture"])
        #expect(repo.savedStates.isEmpty)
    }

    @Test func deleteFailureKeepsRecordedTerminalProgressForCleanupRetry() {
        let repo = FakeGameProgressRepository()
        repo.deleteProgressError = TestRepositoryError.forced
        let model = GameViewModel(restoredState: Self.state(emptyIndices: [2]), repository: repo)

        model.handleTap(index: 2)
        model.handleNumberTap(number: 3)

        #expect(repo.recordedStates.count == 1)
        #expect(repo.savedStates.last?.isCompleted == true)
        #expect(repo.savedStates.last?.hasRecordedCompletion == true)
    }

    @Test func cancelGenerationSkipsGeneratedProgress() async throws {
        let repo = FakeGameProgressRepository()
        let factoryStarted = AsyncSemaphore()
        let releaseFactory = AsyncSemaphore()
        let factoryPuzzleBoard = Self.state(emptyIndices: [2]).puzzleBoard.map { Cell(value: $0, isGiven: $0 != nil) }
        let factorySolutionBoard = Self.solvedValues().map { Cell(value: $0) }
        let model = GameViewModel(
            restoredState: nil,
            repository: repo,
            puzzleFactory: { difficulty in
                factoryStarted.signal()
                releaseFactory.wait()
                return GeneratedPuzzle(
                    puzzle: Board(cells: factoryPuzzleBoard),
                    solution: Board(cells: factorySolutionBoard),
                    difficulty: difficulty,
                    analysis: DifficultyAnalysis(
                        difficulty: difficulty,
                        techniqueCounts: [:],
                        totalSteps: 0,
                        highestTechnique: nil,
                        outcome: .solvedLogically
                    )
                )
            }
        )

        model.startIfNeeded()
        await factoryStarted.waitAsync()
        model.cancelGenerationAndSave()
        releaseFactory.signal()
        try await Task.sleep(nanoseconds: 50_000_000)

        #expect(model.state == nil)
        #expect(repo.savedStates.isEmpty)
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

        // 현재 포맷 버전은 3이다. 알 수 없는 상위 버전은 거부한다.
        snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        snapshot.version = 4
        #expect(snapshot.restoreState() == nil)

        // 정규화를 거치지 않은 v2 인메모리 값도 거부한다. `restorableVersions = [3]`이
        // 지키는 불변식은 "정규화를 통과하지 않은 v2 상태는 메모리에도 존재하지 않는다"다.
        snapshot = GameStateSnapshot(state: Self.state(emptyIndices: [2]))
        snapshot.version = 2
        #expect(snapshot.restoreState() == nil)
    }

    /// **v2 → v3 정규화(5-1단계).** 디스크에 남아 있는 실제 데이터는 전부 `hintTargetIndices`
    /// 키를 포함한 v2 payload다. v3에서 그 키를 포맷에서 제거했으므로, 남아 있는 키를 관대하게
    /// 무시하고 정상 복원되는지를 원시 JSON으로 고정한다. 이 경로가 깨지면
    /// `GameProgressRepository.latestProgress()`가 진행 중 퍼즐 행을 삭제한다.
    ///
    /// 산문("KeyedDecodingContainer는 대응 프로퍼티가 없는 키를 무시한다")에 의존하지 않고
    /// 실제 payload로 확인한다. 5단계의 v1 정규화 테스트와 같은 방식이다.
    @Test func snapshotIgnoresLegacyHintHighlightKeyAndNormalizesToV3() throws {
        let baseline = try JSONEncoder().encode(GameStateSnapshot(state: Self.state(emptyIndices: [2])))
        var payload = try #require(
            try JSONSerialization.jsonObject(with: baseline) as? [String: Any]
        )
        // v2 디스크 데이터를 재현한다: 버전 2 + 제거된 키가 남아 있음(범위 밖 값 포함).
        payload["version"] = 2
        payload["hintTargetIndices"] = [2, 81, -1]

        let decoded = try JSONDecoder().decode(
            GameStateSnapshot.self,
            from: try JSONSerialization.data(withJSONObject: payload)
        )

        #expect(decoded.version == 3)
        let restored = try #require(decoded.restoreState())
        // 강조는 실리지 않는다. 범위 밖 값 때문에 진행이 버려지지도 않는다.
        #expect(restored.hintHighlight.isEmpty)
        #expect(restored.puzzleID == decoded.puzzleID)
        #expect(restored.values[2] == nil)
    }

    /// 새로 기록하는 payload에는 제거된 키가 없다(합성 encode가 되살리지 않는다).
    @Test func snapshotEncodesVersion3WithoutHintHighlightKey() throws {
        let encoded = try JSONEncoder().encode(GameStateSnapshot(state: Self.state(emptyIndices: [2])))
        let payload = try #require(
            try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        #expect(payload["version"] as? Int == 3)
        #expect(payload["hintTargetIndices"] == nil)
        // 왕복이 성립한다.
        let decoded = try JSONDecoder().decode(GameStateSnapshot.self, from: encoded)
        #expect(decoded.version == 3)
        #expect(decoded.restoreState() != nil)
    }

    @Test func snapshotMigratesLegacyRemainingHintCountToUsedCount() throws {
        // v1은 hintCount에 "남은 무료 힌트 수"를 저장했다(기본 1).
        var state = Self.state(emptyIndices: [2])
        state.hintsUsed = 0
        let baseline = try JSONEncoder().encode(GameStateSnapshot(state: state))
        var payload = try #require(
            try JSONSerialization.jsonObject(with: baseline) as? [String: Any]
        )
        payload["hintsUsed"] = nil
        payload["version"] = 1

        // 남은 1개 = 아직 안 씀
        payload["hintCount"] = 1
        var migrated = try JSONDecoder().decode(
            GameStateSnapshot.self,
            from: try JSONSerialization.data(withJSONObject: payload)
        )
        // v1은 1 → 2 → 3으로 **두 홉을 이어** 적용된다. 이 단정이 그 연쇄를 값으로 확인하는
        // 유일한 지점이다(각 홉을 따로 검증할 관측 지점이 없다).
        #expect(migrated.version == 3)
        #expect(migrated.hintsUsed == 0)
        // 잔여값은 현재 지급량에서 파생되므로 `freeHintAllowance` 기준으로 단정한다.
        // v1 해석에 쓰이는 지급량(legacyV1FreeHintAllowance = 1)은 동결 상수이고
        // 위 hintsUsed 단정이 그 마이그레이션을 직접 고정한다.
        #expect(migrated.restoreState()?.remainingFreeHints == GameState.freeHintAllowance)

        // 남은 0개 = 이미 1개 씀
        payload["hintCount"] = 0
        migrated = try JSONDecoder().decode(
            GameStateSnapshot.self,
            from: try JSONSerialization.data(withJSONObject: payload)
        )
        #expect(migrated.version == 3)
        #expect(migrated.hintsUsed == 1)
        #expect(migrated.restoreState()?.remainingFreeHints == GameState.freeHintAllowance - 1)
    }

    @Test func snapshotPreservesUnknownFutureVersionSoItIsRejected() throws {
        let state = Self.state(emptyIndices: [2])
        let baseline = try JSONEncoder().encode(GameStateSnapshot(state: state))
        var payload = try #require(
            try JSONSerialization.jsonObject(with: baseline) as? [String: Any]
        )
        payload["version"] = 4

        let decoded = try JSONDecoder().decode(
            GameStateSnapshot.self,
            from: try JSONSerialization.data(withJSONObject: payload)
        )

        // 상위 버전을 현재 버전으로 덮어쓰면 알 수 없는 포맷을 잘못 수용하게 된다.
        #expect(decoded.version == 4)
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

    @Test func swiftDataCompletionRecordIsIdempotentForPuzzleAndUser() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: PuzzleProgress.self, GameRecord.self, configurations: configuration)
        let repository = SwiftDataGameProgressRepository(context: container.mainContext)
        var state = Self.state(emptyIndices: [2])
        state.values[2] = 3
        state.isCompleted = true

        try repository.recordCompletion(state, userID: "user", score: 0)
        try repository.recordCompletion(state, userID: "user", score: 0)

        let records = try container.mainContext.fetch(FetchDescriptor<GameRecord>())
        #expect(records.count == 1)
        #expect(records.first?.id == "user:fixture")
    }

    @Test func latestProgressSkipsCleanupRowsAndReturnsOlderValidProgress() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: PuzzleProgress.self, GameRecord.self, configurations: configuration)
        let repository = SwiftDataGameProgressRepository(context: container.mainContext)
        let encoder = JSONEncoder()

        var validState = Self.state(emptyIndices: [2])
        validState.puzzleID = "valid"
        let validProgress = PuzzleProgress(
            state: validState,
            snapshotData: try encoder.encode(GameStateSnapshot(state: validState))
        )
        validProgress.updatedAt = Date(timeIntervalSince1970: 100)

        var failedState = Self.state(emptyIndices: [2])
        failedState.puzzleID = "failed"
        failedState.isFailed = true
        let failedProgress = PuzzleProgress(
            state: failedState,
            snapshotData: try encoder.encode(GameStateSnapshot(state: failedState))
        )
        failedProgress.updatedAt = Date(timeIntervalSince1970: 200)

        var corruptState = Self.state(emptyIndices: [2])
        corruptState.puzzleID = "corrupt"
        let corruptProgress = PuzzleProgress(state: corruptState, snapshotData: Data([0]))
        corruptProgress.updatedAt = Date(timeIntervalSince1970: 300)

        container.mainContext.insert(validProgress)
        container.mainContext.insert(failedProgress)
        container.mainContext.insert(corruptProgress)
        try container.mainContext.save()

        let restored = try repository.latestProgress()
        let remaining = try container.mainContext.fetch(FetchDescriptor<PuzzleProgress>())

        #expect(restored?.puzzleID == "valid")
        #expect(Set(remaining.map(\.puzzleID)) == ["valid"])
    }

    private static func state(emptyIndices: Set<Int>) -> GameState {
        let solution = solvedValues()
        let puzzle = solution.enumerated().map { emptyIndices.contains($0.offset) ? nil : Optional($0.element) }
        return GameState(
            puzzleID: "fixture",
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

    private static func indices(for number: Int) -> [Int] {
        solvedValues().enumerated().compactMap { $0.element == number ? $0.offset : nil }
    }
}

@MainActor
private final class FakeGameProgressRepository: GameProgressRepository {
    var savedStates: [GameState] = []
    var deletedPuzzleIDs: [String] = []
    var recordedStates: [GameState] = []
    var recordCompletionError: Error?
    var deleteProgressError: Error?

    func latestProgress() throws -> GameState? {
        savedStates.last
    }

    func saveProgress(_ state: GameState) throws {
        savedStates.append(state)
    }

    func deleteProgress(puzzleID: String) throws {
        if let deleteProgressError {
            throw deleteProgressError
        }
        deletedPuzzleIDs.append(puzzleID)
    }

    func recordCompletion(_ state: GameState, userID: String?, score: Int) throws {
        if let recordCompletionError {
            throw recordCompletionError
        }
        recordedStates.append(state)
    }
}

private enum TestRepositoryError: Error {
    case forced
}

private final class AsyncSemaphore: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)

    func signal() {
        semaphore.signal()
    }

    func wait() {
        self.semaphore.wait()
    }

    func waitAsync() async {
        await Task.detached {
            self.semaphore.wait()
        }.value
    }
}
