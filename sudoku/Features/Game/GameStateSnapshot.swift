// GameStateSnapshot.swift
// sudoku
//
// Codable storage format for in-progress games.
//
// 버전 이력:
// - 1: `hintCount`가 "남은 무료 힌트 수"(기본 1)였다.
// - 2: `hintsUsed`("이 판에서 소모한 힌트 수", 0에서 시작)로 대체했다.
//   디코딩 시 v1 데이터를 v2로 정규화하므로(아래 init(from:)) 검증 경로에는 버전 분기가 없다.
// - 3: `hintTargetIndices`를 **포맷에서 제거**했다(5-1단계).
//   힌트 강조는 시트 세션에 딸린 표시 상태이고 복원 직후 무조건 비워지던 값이다.
//   5-1단계가 근거 강조를 더하면서 "복원 즉시 버려질 필드"가 두 개가 되고 정규화·검증
//   보정도 필드마다 한 줄씩 늘어나므로, 필드를 남기는 대신 저장 표면에서 없앴다.
//   그 결과 `normalizedRestoredState`의 비움과 `restoreState()`의 sanitize가 필요 없어진다.
//   v2 → v3 환산은 데이터 변환이 없다. 남아 있는 키를 읽지 않으면 그게 전부다
//   (`KeyedDecodingContainer`는 대응 프로퍼티가 없는 키를 무시한다).
// - 4: 완료 시각 `completedAt`을 추가했다. v1~v3 완료 행만 저장 행의 updatedAt을 fallback으로 쓴다.
// - 5(6-3b): `attemptID` · `skeletonID` · `errorModeRaw`를 추가했다.
//   `attemptID`는 v1~v4의 `puzzleID`(당시 판 단위였다)를 그대로 승계하고, 새 `puzzleID`는
//   저장된 puzzleBoard의 안정 해시로 다시 계산한다. `skeletonID`는 legacy 판이 뱅크 기원이
//   아니므로 nil이다. `errorModeRaw`는 스냅샷 자체가 알 수 없는
//   외부 설정값이므로 `init(from:)` 안에서 채울 수 없다 — legacy 행은 일단 `nil`로 디코딩되고
//   `GameProgressRepository.loadProgresses()`가 load 트랜잭션에서 현재 설정을 1회 주입한 뒤
//   즉시 v5로 재저장한다(아래 `decodeVersion` 참고). v5 정식 데이터의 `errorModeRaw`가
//   누락되거나 알 수 없는 값이면 legacy 보정 없이 구조 오류로 거부한다(9-3절 합의).
//
// 버전을 올리고 `restorableVersions = [5]`로 좁히는 것이 맞는 이유:
// 이 집합의 의미는 "**정규화 후** 도달 가능한 버전"이다. v1 payload는 지금도 복원되지만
// `1 ∉ restorableVersions`다 — 정규화가 버전을 옮겨 놓기 때문이다. 2 → 3 홉을 넣으면
// 디코딩 후 `version == 2`가 도달 불가능해지므로 `2`를 남기면 죽은 항목이 된다.
// 죽은 항목으로 끝나지도 않는다: 훗날 누군가 2 → 3 홉을 지우면 `2`가 정규화되지 않은
// v2 payload를 정상 v3로 수용해 사라진 필드 계약을 검증 없이 통과시킨다.
//
// 이 타입은 **영속화 전용**이다. undo 스택은 BoardEdit을 쓰며 이 타입에 의존하지 않는다.
//
// CodingKeys 규칙(빌드 실패로 확인된 제약):
// Swift는 `CodingKeys`의 **모든 case가 저장 프로퍼티와 1:1로 대응할 때만** `encode(to:)`를
// 합성한다. 프로퍼티가 없는 case를 하나라도 섞으면
// "CodingKey case '...' does not match any stored properties" 노트와 함께
// `does not conform to protocol 'Encodable'`로 컴파일이 깨진다.
// 그래서 legacy 전용 키는 `CodingKeys`에 넣지 않고 `LegacyCodingKeys`로 분리한다.
// 이렇게 두면 encode는 계속 합성 구현이 담당하므로, 앞으로 필드를 추가할 때
// 수동 `encode(to:)`에 한 줄 빠뜨려 저장이 조용히 누락되는 드리프트도 생기지 않는다.

import Foundation

struct GameStateSnapshot: Codable, Equatable {
    /// 새로 기록하는 저장 포맷 버전.
    static let currentVersion = 5

    /// `restoreState()`가 수용하는 버전 집합. 의미는 "정규화 후 도달 가능한 버전"이다(위 이력 참고).
    private static let restorableVersions: Set<Int> = [5]

    /// v1이 `hintCount`에 저장한 "남은 무료 힌트 수"의 당시 지급량.
    ///
    /// `GameState.freeHintAllowance`를 쓰지 않는 이유: 9단계에서 무료 지급량이 바뀌면
    /// 과거 v1 데이터의 의미가 소급 변경돼 이미 힌트를 쓴 판이 미사용으로 되살아난다.
    /// 마이그레이션 상수는 그 버전이 기록된 시점의 값으로 동결한다.
    private static let legacyV1FreeHintAllowance = 1

    /// v1 정규화가 **도달하는** 버전. 역시 동결한다.
    /// **마이그레이션은 버전당 한 홉씩 추가한다.**
    private static let legacyV1MigrationTargetVersion = 2

    var version: Int
    /// v5부터의 판 identity. v1~v4에서 당시 `puzzleID`(판 단위)를 승계한다.
    var attemptID: String
    var puzzleID: String
    /// 뱅크 기원 판의 canonical 골격 id. legacy 승계 판은 nil이다.
    var skeletonID: String?
    var requestedDifficultyRaw: Int
    var difficultyRaw: Int
    var puzzleBoard: [Int?]
    var solutionBoard: [Int]
    var values: [Int?]
    var isGiven: [Bool]
    var pencilMarks: [[Int]]
    var selectedIndices: [Int]
    var highlightedNumber: Int?
    var fixedNumber: Int?
    var inputModeRaw: String
    var errorIndices: [Int]
    var mistakeCount: Int
    var mistakeLimit: Int?
    /// v5부터의 동결된 오답 처리 정책. legacy 승계 행은 디코딩 시점에는 nil이고
    /// `GameProgressRepository.loadProgresses()`가 load 트랜잭션에서 1회 주입한다.
    var errorModeRaw: String?
    var elapsedSeconds: Int
    var hintsUsed: Int
    var requiresGuessing: Bool
    var isCompleted: Bool
    var isFailed: Bool
    var completedAt: Date?
    var hasRecordedCompletion: Bool

    init(state: GameState) {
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
        pencilMarks = state.pencilMarks.map { $0.sorted() }
        selectedIndices = state.selectedIndices.sorted()
        highlightedNumber = state.highlightedNumber
        fixedNumber = state.fixedMode.fixedNumber
        inputModeRaw = state.inputMode.isPencil ? "pencil" : "normal"
        // state.hintHighlight는 인코딩하지 않는다 — 저장 표면에 그 필드가 없다(v3).
        errorIndices = state.errorIndices.sorted()
        mistakeCount = state.mistakeCount
        mistakeLimit = state.mistakeLimit
        errorModeRaw = state.errorMode.rawValue
        elapsedSeconds = state.elapsedSeconds
        hintsUsed = state.hintsUsed
        requiresGuessing = state.requiresGuessing
        isCompleted = state.isCompleted
        isFailed = state.isFailed
        completedAt = state.completedAt
        hasRecordedCompletion = state.hasRecordedCompletion
    }

    /// 저장된 데이터를 디코딩한다. v1은 이 지점에서 v2로 정규화한다.
    ///
    /// 단순 키 rename(hintCount → hintsUsed)을 하지 않는 이유: v1 payload에는 `hintsUsed`
    /// 키가 없으므로 `decode`가 throw하고, 호출자가 그 실패를 진행 행 삭제로 처리해
    /// 플레이어의 진행 중 퍼즐이 사라진다. 그래서 디코딩 단계에서 정규화한다.
    ///
    /// 미래 버전(6 이상)은 정규화하지 않고 그대로 보존한다. 그래야
    /// restoreState()의 버전 검사가 알 수 없는 포맷을 거부할 수 있다.
    ///
    /// 환산은 **버전당 한 홉**이다. v1 payload는 1 → 2 → 3 → 4 → 5로 이어 적용된다.
    /// v4 → v5 홉은 `attemptID = 기존 puzzleID`, `puzzleID = puzzleBoard 안정 해시`,
    /// `skeletonID = nil`, `errorModeRaw = nil`로 옮긴다. `errorModeRaw` 주입은 이
    /// 이니셜라이저의 책임이 아니다(외부 설정 의존).
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let storedVersion = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        if storedVersion <= 1 {
            // v1의 hintCount는 "남은 무료 힌트 수"였다. 소모량으로 환산한다.
            // legacy 키는 CodingKeys와 분리된 두 번째 keyed container로만 읽는다(위 주석 참조).
            // 필드가 없던 더 오래된 데이터는 미사용(전량 잔여)으로 간주한다.
            let legacyContainer = try decoder.container(keyedBy: LegacyCodingKeys.self)
            let legacyRemaining =
                try legacyContainer.decodeIfPresent(Int.self, forKey: .hintCount)
                ?? Self.legacyV1FreeHintAllowance
            hintsUsed = max(Self.legacyV1FreeHintAllowance - legacyRemaining, 0)
            version = Self.legacyV1MigrationTargetVersion
        } else {
            // 관대하게 읽는다(누락 = 미사용). 합성 encode가 항상 이 키를 쓰므로 정상 경로에서는
            // 항상 존재한다.
            hintsUsed = try container.decodeIfPresent(Int.self, forKey: .hintsUsed) ?? 0
            version = storedVersion
        }

        // v2 → v3: `hintTargetIndices` 키 제거뿐이고 데이터 변환이 없다.
        if version == 2 { version = 3 }
        if version == 3 { version = 4 }

        puzzleID = try container.decode(String.self, forKey: .puzzleID)
        requestedDifficultyRaw = try container.decode(Int.self, forKey: .requestedDifficultyRaw)
        difficultyRaw = try container.decode(Int.self, forKey: .difficultyRaw)
        puzzleBoard = try container.decode([Int?].self, forKey: .puzzleBoard)
        solutionBoard = try container.decode([Int].self, forKey: .solutionBoard)
        values = try container.decode([Int?].self, forKey: .values)
        isGiven = try container.decode([Bool].self, forKey: .isGiven)
        pencilMarks = try container.decode([[Int]].self, forKey: .pencilMarks)
        selectedIndices = try container.decode([Int].self, forKey: .selectedIndices)
        highlightedNumber = try container.decodeIfPresent(Int.self, forKey: .highlightedNumber)
        fixedNumber = try container.decodeIfPresent(Int.self, forKey: .fixedNumber)
        inputModeRaw = try container.decode(String.self, forKey: .inputModeRaw)
        errorIndices = try container.decode([Int].self, forKey: .errorIndices)
        mistakeCount = try container.decode(Int.self, forKey: .mistakeCount)
        mistakeLimit = try container.decodeIfPresent(Int.self, forKey: .mistakeLimit)
        elapsedSeconds = try container.decode(Int.self, forKey: .elapsedSeconds)
        requiresGuessing = try container.decode(Bool.self, forKey: .requiresGuessing)
        isCompleted = try container.decode(Bool.self, forKey: .isCompleted)
        isFailed = try container.decode(Bool.self, forKey: .isFailed)
        completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
        hasRecordedCompletion = try container.decode(Bool.self, forKey: .hasRecordedCompletion)

        if version == 4 {
            // v4 → v5 한 홉: attemptID는 당시 puzzleID를 그대로 승계, skeletonID는 nil,
            // puzzleID는 저장된 실제 퍼즐 보드의 안정 해시로 재계산한다. errorModeRaw는 여기서
            // 주입할 수 없으므로 nil로 둔다(호출자 책임, 위 문서 참조).
            attemptID = puzzleID
            let board = Board(cells: puzzleBoard.map { Cell(value: $0, isGiven: $0 != nil) })
            puzzleID = BoardIdentity.sha256Hex(of: board)
            skeletonID = nil
            errorModeRaw = nil
            version = 5
        } else {
            attemptID = try container.decode(String.self, forKey: .attemptID)
            skeletonID = try container.decodeIfPresent(String.self, forKey: .skeletonID)
            errorModeRaw = try container.decodeIfPresent(String.self, forKey: .errorModeRaw)
        }
    }

    /// v5 저장 프로퍼티와 정확히 1:1로 대응하는 키.
    /// case를 추가·삭제할 때는 저장 프로퍼티도 함께 바꿔야 한다(그렇지 않으면 encode 합성이 깨진다).
    /// legacy 전용 키는 절대 여기에 넣지 않는다 — `LegacyCodingKeys`를 쓴다.
    private enum CodingKeys: String, CodingKey {
        case version, attemptID, puzzleID, skeletonID, requestedDifficultyRaw, difficultyRaw
        case puzzleBoard, solutionBoard, values, isGiven, pencilMarks
        case selectedIndices, highlightedNumber, fixedNumber, inputModeRaw
        case errorIndices, mistakeCount, mistakeLimit, errorModeRaw
        case elapsedSeconds, hintsUsed, requiresGuessing
        case isCompleted, isFailed, completedAt, hasRecordedCompletion
    }

    /// 과거 버전에만 존재했던 키. 읽기 전용이며 새로 기록되지 않는다.
    private enum LegacyCodingKeys: String, CodingKey {
        /// v1: 남은 무료 힌트 수.
        case hintCount
    }

    /// 저장된 원본 버전과 복원된 상태를 함께 반환한다.
    /// `GameProgressRepository.loadProgresses()`가 이 원본 버전으로 "legacy 행이라 v5
    /// rewrite가 필요한지"를 판정한다(6-3b) — `restoreState()`가 반환한 `GameState`만으로는
    /// 이미 v5로 정규화된 상태와 원래 v5였던 상태를 구분할 수 없다.
    ///
    /// - Parameter legacyErrorMode: v4 이하에서 승계된 행에 주입할 현재 오답 처리 정책.
    ///   정식 v5 데이터의 `errorModeRaw`는 이 값으로 덮지 않는다 — 이미 동결된 정책이다.
    static func decodeVersion(
        from data: Data,
        legacyUpdatedAt: Date,
        legacyErrorMode: GameErrorMode
    ) throws -> (originalVersion: Int, state: GameState?) {
        struct VersionEnvelope: Decodable { let version: Int? }
        let decoder = JSONDecoder()
        let originalVersion = try decoder.decode(VersionEnvelope.self, from: data).version ?? 1
        var snapshot = try decoder.decode(GameStateSnapshot.self, from: data)
        if originalVersion < Self.currentVersion, snapshot.errorModeRaw == nil {
            snapshot.errorModeRaw = legacyErrorMode.rawValue
        }
        let state = snapshot.restoreState(
            legacyCompletedAt: (1...3).contains(originalVersion) ? legacyUpdatedAt : nil
        )
        return (originalVersion, state)
    }

    static func restoreState(from data: Data, legacyUpdatedAt: Date, legacyErrorMode: GameErrorMode) throws -> GameState? {
        try decodeVersion(from: data, legacyUpdatedAt: legacyUpdatedAt, legacyErrorMode: legacyErrorMode).state
    }

    func restoreState(legacyCompletedAt: Date? = nil) -> GameState? {
        let restoredCompletedAt = completedAt ?? (isCompleted ? legacyCompletedAt : nil)
        guard
            Self.restorableVersions.contains(version),
            let requested = Difficulty(rawValue: requestedDifficultyRaw),
            let actual = Difficulty(rawValue: difficultyRaw),
            let errorModeRaw, let errorMode = GameErrorMode(rawValue: errorModeRaw),
            puzzleBoard.count == 81,
            solutionBoard.count == 81,
            values.count == 81,
            isGiven.count == 81,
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
            isCompleted ? restoredCompletedAt != nil : completedAt == nil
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
            // hintHighlight는 전달하지 않는다 — 저장 포맷에 없으므로 기본값(.empty)이다.
            errorIndices: Set(errorIndices),
            mistakeCount: mistakeCount,
            mistakeLimit: mistakeLimit,
            errorMode: errorMode,
            elapsedSeconds: elapsedSeconds,
            hintsUsed: hintsUsed,
            requiresGuessing: requiresGuessing,
            isCompleted: isCompleted,
            isFailed: isFailed,
            completedAt: restoredCompletedAt,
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
