// GameStateSnapshot.swift
// sudoku
//
// public v1에서 처음 공개되는 진행 snapshot 포맷. v1 출시 전 개발 포맷은 마이그레이션하지
// 않으며, 이후 포맷 변경은 publicV1Version fixture를 출발점으로 명시적으로 마이그레이션한다.
//
// 비파괴 복원 계약: 저장소는 `.corrupted`만 삭제한다. 따라서 공개된 버전의 `restoreState()`
// 불변식을 더 엄격하게 바꾸지 않는다. 바꿔야 하면 버전을 올리고 이전 버전 변환을 추가한다.
// 그렇지 않으면 이미 저장된 정상 payload가 손상으로 분류돼 삭제된다.

import Foundation

nonisolated struct GameStateSnapshot: Codable, Equatable, Sendable {
    static let publicV1Version = 7
    static let currentVersion = publicV1Version

    var version: Int
    var attemptID: String
    var puzzleID: String
    var skeletonID: String?
    var requestedDifficultyRaw: Int
    var difficultyRaw: Int
    var puzzleBoard: [Int?]
    var solutionBoard: [Int]
    var values: [Int?]
    var isGiven: [Bool]
    /// 각 칸의 봉인 점수(6-5, v6). timestamp가 아니라 **봉인 결과값**을 저장한다 — 경과초를
    /// 저장하면 "저장된 경과초 vs 실제 elapsed" 두 진실이 생겨 재확인 가드가 필요해진다.
    var cellScores: [Int?]
    var pencilMarks: [[Int]]
    var selectedIndices: [Int]
    var highlightedNumber: Int?
    var fixedNumber: Int?
    var inputModeRaw: String
    var errorIndices: [Int]
    var mistakeCount: Int
    var mistakeLimit: Int?
    var elapsedSeconds: Int
    var hintsUsed: Int
    var requiresGuessing: Bool
    var isCompleted: Bool
    var isFailed: Bool
    var completedAt: Date?
    var hasRecordedCompletion: Bool

    @MainActor init(state: GameState) {
        version = Self.currentVersion
        attemptID = state.attemptID
        puzzleID = state.puzzleID
        skeletonID = state.skeletonID
        requestedDifficultyRaw = state.requestedDifficulty.rawValue
        difficultyRaw = state.difficulty.rawValue
        puzzleBoard = state.puzzleBoard
        solutionBoard = state.solutionBoard
        values = state.values
        isGiven = state.isGiven
        cellScores = state.cellScores
        pencilMarks = state.pencilMarks.map { $0.sorted() }
        selectedIndices = state.selectedIndices.sorted()
        highlightedNumber = state.highlightedNumber
        fixedNumber = state.fixedMode.fixedNumber
        inputModeRaw = state.inputMode.isPencil ? "pencil" : "normal"
        errorIndices = state.errorIndices.sorted()
        mistakeCount = state.mistakeCount
        mistakeLimit = state.mistakeLimit
        elapsedSeconds = state.elapsedSeconds
        hintsUsed = state.hintsUsed
        requiresGuessing = state.requiresGuessing
        isCompleted = state.isCompleted
        isFailed = state.isFailed
        completedAt = state.completedAt
        hasRecordedCompletion = state.hasRecordedCompletion
    }

    /// 저장된 payload의 복원 결과. 지원하지 않는 버전과 실제 손상을 구분해 저장소가 비파괴
    /// 정책을 적용할 수 있게 한다.
    enum RestoreResult: Equatable {
        case restored(GameState)
        /// 형식은 읽을 수 있지만 이 빌드가 복원하지 못하는 버전. 상위 버전(downgrade·변환 누락)과
        /// 하위 버전 모두 포함한다. 보존해야 하며 삭제 대상이 아니다.
        case unsupportedVersion(Int)
        /// `version`이 없거나 정수가 아니거나, 현재 버전인데 decode·불변식 검증에 실패한 payload.
        case corrupted
    }

    /// 먼저 경량 envelope로 `version`만 읽고, 현재 버전일 때만 전체 decode와 불변식 검증을 한다.
    @MainActor static func restore(from data: Data) -> RestoreResult {
        guard let envelope = try? JSONDecoder().decode(VersionEnvelope.self, from: data) else {
            return .corrupted
        }
        guard envelope.version == currentVersion else {
            return .unsupportedVersion(envelope.version)
        }
        guard
            let snapshot = try? JSONDecoder().decode(GameStateSnapshot.self, from: data),
            let state = snapshot.restoreState()
        else {
            return .corrupted
        }
        return .restored(state)
    }

    /// 모든 snapshot 포맷이 영구히 유지하는 계약: 최상위 `version: Int` 키. 포맷을 어떻게 바꾸든
    /// 이 키의 이름과 타입은 바꾸지 않는다.
    private struct VersionEnvelope: Decodable {
        let version: Int
    }

    @MainActor func restoreState() -> GameState? {
        guard
            version == Self.currentVersion,
            let requested = Difficulty(rawValue: requestedDifficultyRaw),
            let actual = Difficulty(rawValue: difficultyRaw),
            puzzleBoard.count == 81,
            solutionBoard.count == 81,
            values.count == 81,
            isGiven.count == 81,
            cellScores.count == 81,
            pencilMarks.count == 81,
            puzzleBoard.allSatisfy(Self.isValidOptionalNumber),
            solutionBoard.allSatisfy(Self.isValidNumber),
            values.allSatisfy(Self.isValidOptionalNumber),
            pencilMarks.allSatisfy({ $0.allSatisfy(Self.isValidNumber) }),
            selectedIndices.allSatisfy(Self.isValidIndex),
            errorIndices.allSatisfy(Self.isValidIndex),
            isGiven == puzzleBoard.map({ $0 != nil }),
            (0..<81).allSatisfy({ index in
                guard isGiven[index], let given = puzzleBoard[index] else { return true }
                return values[index] == given && solutionBoard[index] == given
            }),
            !isCompleted || (0..<81).allSatisfy({ values[$0] == solutionBoard[$0] }),
            // cellScores 불변식: 점수가 있는 칸 ⟺ 플레이어가 정답 확정한 칸. 양수여야 한다.
            // 어긋난 저장본("점수 가진 빈 칸"·"점수 없는 정답 칸")은 복원 게이트에서 버려진다.
            (0..<81).allSatisfy({ index in
                let isPlayerCorrect = !isGiven[index] && values[index] == solutionBoard[index]
                if isPlayerCorrect {
                    return (cellScores[index] ?? -1) > 0
                } else {
                    return cellScores[index] == nil
                }
            }),
            errorIndices.allSatisfy({ index in
                guard let value = values[index] else { return false }
                return !isGiven[index] && value != solutionBoard[index]
            }),
            highlightedNumber.map(Self.isValidNumber) ?? true,
            fixedNumber.map(Self.isValidNumber) ?? true,
            inputModeRaw == "normal" || inputModeRaw == "pencil",
            mistakeCount >= 0,
            mistakeLimit.map({ $0 > 0 }) ?? true,
            elapsedSeconds >= 0,
            hintsUsed >= 0,
            !(isCompleted && isFailed),
            isCompleted ? completedAt != nil : completedAt == nil
        else { return nil }

        return GameState(
            attemptID: attemptID,
            puzzleID: puzzleID,
            skeletonID: skeletonID,
            requestedDifficulty: requested,
            difficulty: actual,
            puzzleBoard: puzzleBoard,
            solutionBoard: solutionBoard,
            values: values,
            isGiven: isGiven,
            pencilMarks: pencilMarks.map { Set($0) },
            selectedIndices: Set(selectedIndices),
            highlightedNumber: highlightedNumber,
            fixedMode: fixedNumber.map { .active(number: $0) } ?? .inactive,
            inputMode: inputModeRaw == "pencil" ? .pencil : .normal,
            cellScores: cellScores,
            errorIndices: Set(errorIndices),
            mistakeCount: mistakeCount,
            mistakeLimit: mistakeLimit,
            elapsedSeconds: elapsedSeconds,
            hintsUsed: hintsUsed,
            requiresGuessing: requiresGuessing,
            isCompleted: isCompleted,
            isFailed: isFailed,
            completedAt: completedAt,
            hasRecordedCompletion: hasRecordedCompletion
        )
    }

    nonisolated private static func isValidIndex(_ index: Int) -> Bool {
        (0..<81).contains(index)
    }

    nonisolated private static func isValidNumber(_ number: Int) -> Bool {
        (1...9).contains(number)
    }

    nonisolated private static func isValidOptionalNumber(_ number: Int?) -> Bool {
        number.map(isValidNumber) ?? true
    }
}
