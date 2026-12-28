// GameViewModel.swift
// sudoku
//
// Owns gameplay rules while keeping GameView's UI callback boundary intact.

import Foundation
import Observation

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

    private enum InputResult {
        case ignored, changed, rejected
    }

    private(set) var rejectedPencilInput = RejectedPencilInput()
    private(set) var state: GameState?
    private(set) var loadState: LoadState = .loading
    @ObservationIgnored private var generationTask: Task<Void, Never>?
    private var undoStack: [GameStateSnapshot] = []
    private var isNewDrag = false
    private let requestedDifficulty: Difficulty
    private let repository: any GameProgressRepository
    private let errorMode: AppSettings.ErrorMode
    private let errorLimitEnabled: Bool
    private let userID: String?
    private let puzzleFactory: @Sendable (Difficulty) throws -> GeneratedPuzzle

    init(
        requestedDifficulty: Difficulty = .easy,
        restoredState: GameState? = nil,
        repository: any GameProgressRepository,
        errorMode: AppSettings.ErrorMode = .immediate,
        errorLimitEnabled: Bool = true,
        userID: String? = nil,
        puzzleFactory: @escaping @Sendable (Difficulty) throws -> GeneratedPuzzle = { try PuzzleGenerator.generate(difficulty: $0) }
    ) {
        self.requestedDifficulty = requestedDifficulty
        self.repository = repository
        self.errorMode = errorMode
        self.errorLimitEnabled = errorLimitEnabled
        self.userID = userID
        self.puzzleFactory = puzzleFactory
        if let restoredState {
            state = Self.normalizedRestoredState(
                restoredState,
                errorMode: errorMode,
                errorLimitEnabled: errorLimitEnabled
            )
            loadState = .ready
        }
    }

    var values: [Int?] { state?.values ?? Array(repeating: nil, count: 81) }
    var isGiven: [Bool] { state?.isGiven ?? Array(repeating: false, count: 81) }
    var pencilMarks: [Set<Int>] { state?.pencilMarks ?? Array(repeating: [], count: 81) }
    var inputMode: InputMode { state?.inputMode ?? .normal }
    var fixedMode: FixedNumberMode { state?.fixedMode ?? .inactive }
    var canUndo: Bool { loadState == .ready && !(state?.isCompleted ?? true) && !(state?.isFailed ?? true) && !undoStack.isEmpty }
    var mistakeCount: Int { state?.mistakeCount ?? 0 }
    var mistakeLimit: Int? { state?.mistakeLimit }
    var hintCount: Int { state?.hintCount ?? 0 }
    var elapsedTimeText: String { Self.formatElapsedTime(state?.elapsedSeconds ?? 0) }

    var remainingCounts: [Int: Int] {
        var placed = [Int: Int]()
        for value in values {
            if let value { placed[value, default: 0] += 1 }
        }
        return Dictionary(uniqueKeysWithValues: (1...9).map { ($0, max(9 - (placed[$0] ?? 0), 0)) })
    }

    var renderStates: [CellRenderState] {
        guard let state else { return Array(repeating: .normal, count: 81) }
        return CellRenderState.resolveBoard(
            selectedIndices: state.selectedIndices,
            relatedIndices: relatedIndices,
            sameNumberIndices: sameNumberIndices,
            hintTargetIndices: state.hintTargetIndices,
            errorIndices: state.errorIndices
        )
    }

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
        generationTask = Task { [requestedDifficulty, puzzleFactory, errorLimitEnabled] in
            do {
                let requested = requestedDifficulty
                let factory = puzzleFactory
                let result = try await Task.detached(priority: .userInitiated) {
                    try factory(requested)
                }.value
                guard !Task.isCancelled else {
                    generationTask = nil
                    return
                }
                state = GameState(generatedPuzzle: result, requestedDifficulty: requested, mistakeLimit: errorLimitEnabled ? 3 : nil)
                loadState = .ready
                saveProgress()
                generationTask = nil
            } catch is CancellationError {
                generationTask = nil
            } catch {
                guard !Task.isCancelled else {
                    generationTask = nil
                    return
                }
                loadState = .failed("퍼즐을 생성하지 못했습니다.")
                generationTask = nil
            }
        }
    }

    func cancelGenerationAndSave() {
        generationTask?.cancel()
        generationTask = nil
        pauseTimerAndSave()
    }

    func handleTap(index: Int) {
        guard isUsableIndex(index), canAcceptInteraction else { return }
        let preActionState = state!
        let preActionSnapshot = GameStateSnapshot(state: preActionState)
        state!.selectedIndices = GameInputGeometry.updatedSelection(current: state!.selectedIndices, action: .tap, index: index)
        if let fixed = state!.fixedMode.fixedNumber {
            // Intended tradeoff: when a fixed-mode pencil input is fully rejected we restore the
            // pre-action state, which also rolls back the selection change made just above. So a
            // blocked cell is not left highlighted. If a future requirement wants "selection stays,
            // only the value input is blocked", revisit this rollback.
            if input(number: fixed, at: [index], undoSnapshot: preActionSnapshot) == .rejected {
                state = preActionState
            }
        } else {
            state!.highlightedNumber = state!.values[index]
        }
    }

    func handleDragBegin() {
        guard canAcceptInteraction else { return }
        isNewDrag = true
    }

    func handleDragSelect(index: Int) {
        guard isUsableIndex(index), canAcceptInteraction else { return }
        let preActionState = state!
        let preActionSnapshot = GameStateSnapshot(state: preActionState)
        let action: GameInputGeometry.SelectionAction = isNewDrag ? .dragBegin : .dragMove
        isNewDrag = false
        state!.selectedIndices = GameInputGeometry.updatedSelection(current: state!.selectedIndices, action: action, index: index)
        if let fixed = state!.fixedMode.fixedNumber {
            if input(number: fixed, at: [index], undoSnapshot: preActionSnapshot) == .rejected {
                state = preActionState
            }
        } else {
            state!.highlightedNumber = nil
        }
    }

    func handleNumberTap(number: Int) {
        guard isUsableNumber(number), canAcceptInteraction else { return }
        let preActionSnapshot = GameStateSnapshot(state: state!)
        // The fixed-mode transition (`afterTap`) and highlight are mode changes independent of the
        // value/candidate input. A fully rejected pencil input must not resurrect the fixed mode the
        // user just dismissed, so these transitions are kept even on `.rejected`. Since `input()`
        // returns `.rejected` without mutating `state`, there is nothing else to roll back here.
        state!.fixedMode = state!.fixedMode.afterTap(number: number)
        state!.highlightedNumber = number
        if !state!.selectedIndices.isEmpty {
            _ = input(number: number, at: state!.selectedIndices, undoSnapshot: preActionSnapshot)
        }
    }

    func handleNumberLongPress(number: Int) {
        guard isUsableNumber(number), canAcceptInteraction, var state else { return }
        state.fixedMode = state.fixedMode.afterLongPress(number: number)
        state.highlightedNumber = number
        state.selectedIndices = []
        self.state = state
        saveProgress()
    }

    func handleUndo() {
        guard canUndo, let snapshot = undoStack.popLast(), let restored = snapshot.restoreState() else { return }
        state = restored
        saveProgress()
    }

    func handleErase() {
        guard canAcceptInteraction, var state else { return }
        let targets = state.selectedIndices.filter { !state.isGiven[$0] && (state.values[$0] != nil || !state.pencilMarks[$0].isEmpty) }
        guard !targets.isEmpty else { return }
        pushUndoSnapshot()
        for index in targets {
            state.values[index] = nil
            state.pencilMarks[index] = []
        }
        state.errorIndices = recalculatedErrors(for: state)
        self.state = state
        saveProgress()
    }

    func handleTogglePencil() {
        guard canAcceptInteraction, var state else { return }
        state.inputMode = state.inputMode.toggled()
        self.state = state
        saveProgress()
    }

    func handleHint() {
        // Hint selection and explanation are owned by phase 5.
    }

    func tick() {
        guard var state, !state.isCompleted, !state.isFailed, loadState == .ready else { return }
        state.elapsedSeconds += 1
        self.state = state
        if state.elapsedSeconds.isMultiple(of: 10) {
            saveProgress()
        }
    }

    func pauseTimerAndSave() {
        guard state != nil else { return }
        saveProgress()
    }

    private var relatedIndices: Set<Int> {
        guard let state else { return [] }
        return Set(state.selectedIndices.flatMap { index in
            let (row, column) = (index / 9, index % 9)
            return Board.peers(row: row, column: column)
        })
    }

    private var sameNumberIndices: Set<Int> {
        guard let state, let number = state.highlightedNumber else { return [] }
        return Set((0..<81).filter { state.values[$0] == number })
    }

    private var canAcceptInteraction: Bool {
        guard loadState == .ready, let state else { return false }
        return !state.isCompleted && !state.isFailed
    }

    private func input(number: Int, at indices: Set<Int>, undoSnapshot: GameStateSnapshot? = nil) -> InputResult {
        guard var state, !state.isCompleted, !state.isFailed else { return .ignored }
        let targets = indices.filter { isUsableIndex($0) && !state.isGiven[$0] }
        guard !targets.isEmpty else { return .ignored }

        if state.inputMode.isPencil {
            let editable = targets.filter { state.values[$0] == nil }
            guard !editable.isEmpty else { return .ignored }
            // Blocking is derived purely from values already placed on the board, per index,
            // before any mutation. Toggling off an existing mark is never blocked.
            // Intended behavior: two peer empty cells selected in one drag can both receive the
            // same candidate, because neither has a placed value to block the other. This follows
            // the "only placed values block" policy and is not a bug.
            let blocked = Set(editable.filter { index in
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
            pushUndoSnapshot(undoSnapshot)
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
            pushUndoSnapshot(undoSnapshot)
            for index in changing {
                let oldValue = state.values[index]
                state.values[index] = number
                state.pencilMarks[index] = []
                removePencilMark(number, fromPeersOf: index, in: &state)
                if errorMode == .immediate, state.solutionBoard[index] != number, oldValue != number {
                    state.mistakeCount += 1
                    if errorLimitEnabled, let limit = state.mistakeLimit, state.mistakeCount >= limit {
                        state.mistakeCount = limit
                        state.isFailed = true
                        break
                    }
                }
            }
            state.errorIndices = errorMode == .immediate ? recalculatedErrors(for: state) : []
            if !state.isFailed, isCompleted(state) {
                state.isCompleted = true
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
        guard errorMode == .immediate else { return [] }
        return Set((0..<81).filter {
            guard let value = state.values[$0] else { return false }
            return !state.isGiven[$0] && value != state.solutionBoard[$0]
        })
    }

    private func isCompleted(_ state: GameState) -> Bool {
        (0..<81).allSatisfy { state.values[$0] == state.solutionBoard[$0] }
    }

    private func isNumberCompleted(_ number: Int, in state: GameState) -> Bool {
        (0..<81).filter { state.solutionBoard[$0] == number }.allSatisfy {
            state.values[$0] == number
        }
    }

    private func advanceFixedMode(after number: Int, in state: inout GameState) {
        for offset in 1...9 {
            let candidate = ((number + offset - 1) % 9) + 1
            if !isNumberCompleted(candidate, in: state) {
                state.fixedMode = .active(number: candidate)
                state.highlightedNumber = candidate
                return
            }
        }
    }

    private func pushUndoSnapshot(_ snapshot: GameStateSnapshot? = nil) {
        if let snapshot {
            undoStack.append(snapshot)
            return
        }
        guard let state, !state.isCompleted, !state.isFailed else { return }
        undoStack.append(GameStateSnapshot(state: state))
    }

    private func persistAfterMutation() {
        guard let state else { return }
        if state.isCompleted {
            recordCompletionIfNeeded()
        } else if state.isFailed {
            deleteTerminalProgressIfNeeded()
        } else {
            saveProgress()
        }
    }

    private func saveProgress() {
        guard let state, !state.isCompleted, !state.isFailed else { return }
        try? repository.saveProgress(state)
    }

    private func recordCompletionIfNeeded() {
        guard var state, state.isCompleted else { return }
        do {
            if !state.hasRecordedCompletion {
                try repository.recordCompletion(state, userID: userID, score: 0)
                state.hasRecordedCompletion = true
                self.state = state
            }
            try repository.deleteProgress(puzzleID: state.puzzleID)
        } catch {
            saveTerminalProgressForRetry(state)
        }
    }

    private func deleteTerminalProgressIfNeeded() {
        guard let state, state.isFailed || state.isCompleted else { return }
        do {
            try repository.deleteProgress(puzzleID: state.puzzleID)
        } catch {
            saveTerminalProgressForRetry(state)
        }
    }

    private func saveTerminalProgressForRetry(_ state: GameState) {
        try? repository.saveProgress(state)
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

    private static func normalizedRestoredState(
        _ restoredState: GameState,
        errorMode: AppSettings.ErrorMode,
        errorLimitEnabled: Bool
    ) -> GameState {
        var normalized = restoredState
        normalized.mistakeLimit = errorLimitEnabled ? (restoredState.mistakeLimit ?? 3) : nil
        if errorLimitEnabled, let limit = normalized.mistakeLimit, normalized.mistakeCount >= limit {
            normalized.mistakeCount = limit
            normalized.isFailed = true
        }
        if errorMode == .immediate {
            normalized.errorIndices = Set((0..<81).filter {
                guard let value = normalized.values[$0] else { return false }
                return !normalized.isGiven[$0] && value != normalized.solutionBoard[$0]
            })
        } else {
            normalized.errorIndices = []
        }
        return normalized
    }
}
