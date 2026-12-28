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
//
// 버전을 올리고 `restorableVersions = [4]`로 좁히는 것이 맞는 이유:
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
    static let currentVersion = 4

    /// `restoreState()`가 수용하는 버전 집합.
    ///
    /// `currentVersion`에 묶지 않는 이유: 상수를 올리는 것만으로 디스크에 남아 있는 정상
    /// 하위 버전 데이터가 조용히 거부되면, 그 거부가 `GameProgressRepository.latestProgress()`
    /// 경로에서 진행 중 퍼즐 행 삭제로 이어진다(알려진 이슈, 5단계 범위 밖).
    /// 그래서 버전을 올릴 때는 `init(from:)`에 환산 한 홉을 함께 넣고 **정규화 후 도달 가능한
    /// 버전만** 이 집합에 둔다. v2 payload는 아래 2 → 3 환산을 통과하므로 `3`으로 수용된다.
    /// 정규화를 거치지 않은 `version == 2` 인메모리 값은 의도적으로 거부한다.
    private static let restorableVersions: Set<Int> = [4]

    /// v1이 `hintCount`에 저장한 "남은 무료 힌트 수"의 당시 지급량.
    ///
    /// `GameState.freeHintAllowance`를 쓰지 않는 이유: 9단계에서 무료 지급량이 바뀌면
    /// 과거 v1 데이터의 의미가 소급 변경돼 이미 힌트를 쓴 판이 미사용으로 되살아난다.
    /// 마이그레이션 상수는 그 버전이 기록된 시점의 값으로 동결한다.
    private static let legacyV1FreeHintAllowance = 1

    /// v1 정규화가 **도달하는** 버전. 역시 동결한다.
    ///
    /// `currentVersion`을 쓰지 않는 이유: 상수를 3으로 올리는 순간 v1 payload가 v2 → v3
    /// 정규화를 건너뛴 채 version 3으로 스탬프되고, `restorableVersions`가 그것을 정상
    /// v3로 수용해 버린다(v3에서 추가된 필드는 기본값도 없이 통과한다).
    /// **마이그레이션은 버전당 한 홉씩 추가한다.** v3를 도입하면 v1 → 2 환산을 그대로 두고
    /// 그 뒤에 2 → 3 환산을 이어 적용한다.
    private static let legacyV1MigrationTargetVersion = 2

    var version: Int
    var puzzleID: String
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
    var elapsedSeconds: Int
    var hintsUsed: Int
    var requiresGuessing: Bool
    var isCompleted: Bool
    var isFailed: Bool
    var completedAt: Date?
    var hasRecordedCompletion: Bool

    init(state: GameState) {
        version = Self.currentVersion
        puzzleID = state.puzzleID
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
    /// 키가 없으므로 `decode`가 throw하고, `latestProgress()`가 그 실패를 진행 행 삭제로
    /// 처리해 플레이어의 진행 중 퍼즐이 사라진다. 그래서 디코딩 단계에서 정규화한다.
    ///
    /// 미래 버전(5 이상)은 정규화하지 않고 그대로 보존한다. 그래야
    /// restoreState()의 버전 검사가 알 수 없는 포맷을 거부할 수 있다.
    /// (버전 값을 무조건 현재 버전으로 덮으면 상위 버전 데이터를 잘못 수용하게 된다.)
    ///
    /// 환산은 **버전당 한 홉**이다. v1 payload는 1 → 2 → 3 → 4로 이어 적용된다.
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
            // 항상 존재한다. 잘리거나 손상된 payload를 `decode`로 **거부하면**
            // `latestProgress()`가 그 실패를 진행 중 퍼즐 행 삭제로 처리한다.
            // 필드 하나가 없어 "힌트 미사용"으로 복원되는 손해(무료 힌트 1개 환불)가
            // 판 전체를 잃는 손해보다 작다. 엄격 검증으로 "강화"하지 않는다.
            hintsUsed = try container.decodeIfPresent(Int.self, forKey: .hintsUsed) ?? 0
            version = storedVersion
        }

        // v2 → v3: `hintTargetIndices` 키 제거뿐이고 데이터 변환이 없다.
        // 그 키는 위에서 읽지 않으므로(대응 프로퍼티가 없다) 남아 있어도 무시된다.
        // v1은 위에서 2로 옮겨졌으므로 이 한 줄이 곧바로 이어 적용된다(버전당 한 홉).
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
    }

    /// v4 저장 프로퍼티와 정확히 1:1로 대응하는 키.
    /// case를 추가·삭제할 때는 저장 프로퍼티도 함께 바꿔야 한다(그렇지 않으면 encode 합성이 깨진다).
    /// legacy 전용 키는 절대 여기에 넣지 않는다 — `LegacyCodingKeys`를 쓴다.
    ///
    /// `hintTargetIndices`가 없다(v3에서 제거). v2 payload에 남아 있는 그 키는
    /// 대응 case가 없으므로 디코딩에서 조용히 무시된다.
    private enum CodingKeys: String, CodingKey {
        case version, puzzleID, requestedDifficultyRaw, difficultyRaw
        case puzzleBoard, solutionBoard, values, isGiven, pencilMarks
        case selectedIndices, highlightedNumber, fixedNumber, inputModeRaw
        case errorIndices, mistakeCount, mistakeLimit
        case elapsedSeconds, hintsUsed, requiresGuessing
        case isCompleted, isFailed, completedAt, hasRecordedCompletion
    }

    /// 과거 버전에만 존재했던 키. 읽기 전용이며 새로 기록되지 않는다.
    private enum LegacyCodingKeys: String, CodingKey {
        /// v1: 남은 무료 힌트 수.
        case hintCount
    }

    static func restoreState(from data: Data, legacyUpdatedAt: Date) throws -> GameState? {
        struct VersionEnvelope: Decodable { let version: Int? }
        let decoder = JSONDecoder()
        let originalVersion = try decoder.decode(VersionEnvelope.self, from: data).version ?? 1
        let snapshot = try decoder.decode(GameStateSnapshot.self, from: data)
        return snapshot.restoreState(
            legacyCompletedAt: (1...3).contains(originalVersion) ? legacyUpdatedAt : nil
        )
    }

    func restoreState(legacyCompletedAt: Date? = nil) -> GameState? {
        let restoredCompletedAt = completedAt ?? (isCompleted ? legacyCompletedAt : nil)
        guard
            Self.restorableVersions.contains(version),
            let requested = Difficulty(rawValue: requestedDifficultyRaw),
            let actual = Difficulty(rawValue: difficultyRaw),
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
            puzzleID: puzzleID,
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
            // v2까지 있던 `hintTargetIndices` sanitize(범위 밖 값 필터)도 함께 사라졌다.
            // 그 보정은 "복원 즉시 버려질 필드가 검증 guard에 걸려 진행 행이 삭제되는" 것을
            // 막기 위한 것이었고, 필드가 없으면 그 실패 경로 자체가 존재하지 않는다.
            errorIndices: Set(errorIndices),
            mistakeCount: mistakeCount,
            mistakeLimit: mistakeLimit,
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
