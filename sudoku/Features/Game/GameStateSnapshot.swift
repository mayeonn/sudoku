// GameStateSnapshot.swift
// sudoku
//
// public v1에서 처음 공개된 v7 진행 snapshot과 현재 v8 포맷을 함께 지원한다.
// 공개 포맷 변경은 publicV1Version fixture를 출발점으로 명시적으로 마이그레이션한다.
//
// 비파괴 복원 계약: 저장소는 `.corrupted`만 삭제한다. 따라서 공개된 버전의 `restoreState()`
// 불변식을 더 엄격하게 바꾸지 않는다. 바꿔야 하면 버전을 올리고 이전 버전 변환을 추가한다.
// 그렇지 않으면 이미 저장된 정상 payload가 손상으로 분류돼 삭제된다.

import Foundation

nonisolated struct GameStateSnapshot: Codable, Equatable, Sendable {
    static let publicV1Version = 7
    static let currentVersion = 8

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
    /// 적용한 후보 제거와 그 논리적 근거. 플레이어 메모가 아니다.
    var appliedHintSteps: [AppliedHintStepPayload]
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
        appliedHintSteps = state.appliedHintSteps.map(AppliedHintStepPayload.init)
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

    /// 먼저 경량 envelope로 `version`만 읽고, 지원하는 버전의 전용 codec으로 decode한다.
    /// public v1의 v7에는 후보 제거 원장이 없었으므로 나머지 상태를 그대로 옮기고 빈 원장으로
    /// 시작한다. 존재하지 않았던 provenance를 추정하거나 만들어 내지 않는다.
    @MainActor static func restore(from data: Data) -> RestoreResult {
        guard let envelope = try? JSONDecoder().decode(VersionEnvelope.self, from: data) else {
            return .corrupted
        }
        let decoder = JSONDecoder()
        switch envelope.version {
        case currentVersion:
            guard
                let snapshot = try? decoder.decode(GameStateSnapshot.self, from: data),
                let state = snapshot.restoreState()
            else { return .corrupted }
            return .restored(state)
        case publicV1Version:
            guard
                let snapshot = try? decoder.decode(PublicV1Snapshot.self, from: data),
                snapshot.version == publicV1Version,
                let state = GameStateSnapshot(migrating: snapshot).restoreState()
            else { return .corrupted }
            return .restored(state)
        default:
            return .unsupportedVersion(envelope.version)
        }
    }

    /// 모든 snapshot 포맷이 영구히 유지하는 계약: 최상위 `version: Int` 키. 포맷을 어떻게 바꾸든
    /// 이 키의 이름과 타입은 바꾸지 않는다.
    private struct VersionEnvelope: Decodable {
        let version: Int
    }

    /// App Store 1.0.0이 기록한 공개 v7 계약. 출시 fixture와 함께 동결하며 새 필드를 추가하지 않는다.
    private struct PublicV1Snapshot: Decodable {
        let version: Int
        let attemptID: String
        let puzzleID: String
        let skeletonID: String?
        let requestedDifficultyRaw: Int
        let difficultyRaw: Int
        let puzzleBoard: [Int?]
        let solutionBoard: [Int]
        let values: [Int?]
        let isGiven: [Bool]
        let cellScores: [Int?]
        let pencilMarks: [[Int]]
        let selectedIndices: [Int]
        let highlightedNumber: Int?
        let fixedNumber: Int?
        let inputModeRaw: String
        let errorIndices: [Int]
        let mistakeCount: Int
        let mistakeLimit: Int?
        let elapsedSeconds: Int
        let hintsUsed: Int
        let requiresGuessing: Bool
        let isCompleted: Bool
        let isFailed: Bool
        let completedAt: Date?
        let hasRecordedCompletion: Bool
    }

    /// v7의 공통 필드를 현재 검증 경계로 옮긴다. 현재 `restoreState()`가 모든 불변식을 한 번만
    /// 검사하므로 버전별 검증 코드가 서로 달라지지 않는다.
    private init(migrating snapshot: PublicV1Snapshot) {
        version = Self.currentVersion
        attemptID = snapshot.attemptID
        puzzleID = snapshot.puzzleID
        skeletonID = snapshot.skeletonID
        requestedDifficultyRaw = snapshot.requestedDifficultyRaw
        difficultyRaw = snapshot.difficultyRaw
        puzzleBoard = snapshot.puzzleBoard
        solutionBoard = snapshot.solutionBoard
        values = snapshot.values
        isGiven = snapshot.isGiven
        cellScores = snapshot.cellScores
        pencilMarks = snapshot.pencilMarks
        appliedHintSteps = []
        selectedIndices = snapshot.selectedIndices
        highlightedNumber = snapshot.highlightedNumber
        fixedNumber = snapshot.fixedNumber
        inputModeRaw = snapshot.inputModeRaw
        errorIndices = snapshot.errorIndices
        mistakeCount = snapshot.mistakeCount
        mistakeLimit = snapshot.mistakeLimit
        elapsedSeconds = snapshot.elapsedSeconds
        hintsUsed = snapshot.hintsUsed
        requiresGuessing = snapshot.requiresGuessing
        isCompleted = snapshot.isCompleted
        isFailed = snapshot.isFailed
        completedAt = snapshot.completedAt
        hasRecordedCompletion = snapshot.hasRecordedCompletion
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
            appliedHintSteps.allSatisfy({ $0.restored(solution: solutionBoard, values: values) != nil }),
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
            appliedHintSteps: appliedHintSteps.compactMap {
                $0.restored(solution: solutionBoard, values: values)
            },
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

    nonisolated struct AppliedHintStepPayload: Codable, Equatable, Sendable {
        var techniqueRaw: Int
        var evidence: [EvidencePayload]
        var constrainingHouses: [HousePayload]
        var eliminatingHouses: [HousePayload]
        var focusValues: [Int]
        var eliminations: [EliminationPayload]

        init(_ step: AppliedHintStep) {
            techniqueRaw = step.technique.rawValue
            evidence = step.evidence.map(EvidencePayload.init)
            constrainingHouses = step.constrainingHouses.map(HousePayload.init)
            eliminatingHouses = step.eliminatingHouses.map(HousePayload.init)
            focusValues = step.focusValues
            eliminations = step.eliminations.map(EliminationPayload.init)
        }

        func restored(solution: [Int], values: [Int?]) -> AppliedHintStep? {
            guard let technique = SolveTechnique(rawValue: techniqueRaw),
                technique != .nakedSingle, technique != .hiddenSingle,
                !eliminations.isEmpty,
                !focusValues.isEmpty,
                focusValues == Array(Set(focusValues)).sorted(),
                focusValues.allSatisfy(GameStateSnapshot.isValidNumber),
                let restoredEvidence = GameStateSnapshot.optionalMap(evidence, transform: { $0.restored() }),
                let restoredConstraining = GameStateSnapshot.optionalMap(constrainingHouses, transform: { $0.restored() }),
                let restoredEliminating = GameStateSnapshot.optionalMap(eliminatingHouses, transform: { $0.restored() }),
                let restoredEliminations = GameStateSnapshot.optionalMap(eliminations, transform: { $0.restored() }),
                restoredEliminations.allSatisfy({ elimination in
                    values[elimination.index] == nil
                        && !elimination.values.contains(solution[elimination.index])
                })
            else { return nil }
            let step = AppliedHintStep(
                technique: technique,
                evidence: restoredEvidence,
                constrainingHouses: restoredConstraining,
                eliminatingHouses: restoredEliminating,
                focusValues: focusValues,
                eliminations: restoredEliminations
            )
            guard step.isStructurallyValid else { return nil }
            return step
        }
    }

    nonisolated struct EvidencePayload: Codable, Equatable, Sendable {
        var index: Int
        var role: String
        var value: Int?
        var blockedIndex: Int?

        init(_ evidence: HintEvidence) {
            index = evidence.index
            switch evidence.role {
            case .pattern:
                role = "pattern"
                value = nil
                blockedIndex = nil
            case .blocks(let blockedValue, let target):
                role = "blocks"
                value = blockedValue
                blockedIndex = target
            }
        }

        func restored() -> HintEvidence? {
            guard GameStateSnapshot.isValidIndex(index) else { return nil }
            if role == "pattern", value == nil, blockedIndex == nil {
                return HintEvidence(index: index, role: .pattern)
            }
            guard role == "blocks", let value, let blockedIndex,
                GameStateSnapshot.isValidNumber(value), GameStateSnapshot.isValidIndex(blockedIndex)
            else { return nil }
            return HintEvidence(index: index, role: .blocks(value: value, blockedIndex: blockedIndex))
        }
    }

    nonisolated struct HousePayload: Codable, Equatable, Sendable {
        var kind: String
        var index: Int

        init(_ house: SolveHouse) {
            switch house {
            case .row(let index): (kind, self.index) = ("row", index)
            case .column(let index): (kind, self.index) = ("column", index)
            case .box(let index): (kind, self.index) = ("box", index)
            }
        }

        func restored() -> SolveHouse? {
            guard (0..<9).contains(index) else { return nil }
            switch kind {
            case "row": return .row(index)
            case "column": return .column(index)
            case "box": return .box(index)
            default: return nil
            }
        }
    }

    nonisolated struct EliminationPayload: Codable, Equatable, Sendable {
        var index: Int
        var values: [Int]

        init(_ elimination: HintElimination) {
            index = elimination.index
            values = elimination.values
        }

        func restored() -> HintElimination? {
            guard GameStateSnapshot.isValidIndex(index), !values.isEmpty,
                values == Array(Set(values)).sorted(),
                values.allSatisfy(GameStateSnapshot.isValidNumber)
            else { return nil }
            return HintElimination(index: index, values: values, cellCandidates: [])
        }
    }

    nonisolated private static func optionalMap<Input, Output>(
        _ values: [Input], transform: (Input) -> Output?
    ) -> [Output]? {
        var result: [Output] = []
        for value in values {
            guard let transformed = transform(value) else { return nil }
            result.append(transformed)
        }
        return result
    }
}
