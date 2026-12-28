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
        model.handleNumberTap(number: 9) // The solution here is 5.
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
        state.selectedIndices = [0, 1] // Same row, peers of each other.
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
        #expect(model.state?.mistakeCount == 0)
        #expect(model.state?.errorIndices.isEmpty == true)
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
        snapshot.version = 2
        #expect(snapshot.restoreState() == nil)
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
