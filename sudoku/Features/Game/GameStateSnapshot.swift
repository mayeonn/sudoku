// GameStateSnapshot.swift
// sudoku
//
// Codable storage format for in-progress games.
//
// 버전 이력:
// - 1: `hintCount`가 "남은 무료 힌트 수"(기본 1)였다.
// - 2: `hintsUsed`("이 판에서 소모한 힌트 수", 0에서 시작)로 대체했다.
//   디코딩 시 v1 데이터를 v2로 정규화하므로(아래 init(from:)) 검증 경로에는 버전 분기가 없다.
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
    static let currentVersion = 2

    /// `restoreState()`가 수용하는 버전 집합.
    ///
    /// `currentVersion`에 묶지 않는 이유: 상수를 3으로 올리는 순간 디스크에 남아 있는
    /// 정상 v2 데이터가 조용히 거부되고, 그 거부는 `GameProgressRepository.latestProgress()`
    /// 경로에서 진행 중 퍼즐 행 삭제로 이어진다(알려진 이슈, 5단계 범위 밖).
    /// v3를 도입하면 v2 → v3 정규화를 `init(from:)`에 추가하고 이 집합에 명시적으로 넣는다.
    private static let restorableVersions: Set<Int> = [2]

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
    var hintTargetIndices: [Int]
    var errorIndices: [Int]
    var mistakeCount: Int
    var mistakeLimit: Int?
    var elapsedSeconds: Int
    var hintsUsed: Int
    var requiresGuessing: Bool
    var isCompleted: Bool
    var isFailed: Bool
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
        hintTargetIndices = state.hintTargetIndices.sorted()
        errorIndices = state.errorIndices.sorted()
        mistakeCount = state.mistakeCount
        mistakeLimit = state.mistakeLimit
        elapsedSeconds = state.elapsedSeconds
        hintsUsed = state.hintsUsed
        requiresGuessing = state.requiresGuessing
        isCompleted = state.isCompleted
        isFailed = state.isFailed
        hasRecordedCompletion = state.hasRecordedCompletion
    }

    /// 저장된 데이터를 디코딩한다. v1은 이 지점에서 v2로 정규화한다.
    ///
    /// 단순 키 rename(hintCount → hintsUsed)을 하지 않는 이유: v1 payload에는 `hintsUsed`
    /// 키가 없으므로 `decode`가 throw하고, `latestProgress()`가 그 실패를 진행 행 삭제로
    /// 처리해 플레이어의 진행 중 퍼즐이 사라진다. 그래서 디코딩 단계에서 정규화한다.
    ///
    /// 미래 버전(3 이상)은 정규화하지 않고 그대로 보존한다. 그래야
    /// restoreState()의 버전 검사가 알 수 없는 포맷을 거부할 수 있다.
    /// (버전 값을 무조건 2로 덮으면 상위 버전 데이터를 잘못 수용하게 된다.)
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let storedVersion = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        if storedVersion <= 1 {
            // v1의 hintCount는 "남은 무료 힌트 수"였다. 소모량으로 환산한다.
            // legacy 키는 CodingKeys와 분리된 두 번째 keyed container로만 읽는다(위 주석 참조).
            // 필드가 없던 더 오래된 데이터는 미사용(전량 잔여)으로 간주한다.
            let legacyContainer = try decoder.container(keyedBy: LegacyCodingKeys.self)
            let legacyRemaining = try legacyContainer.decodeIfPresent(Int.self, forKey: .hintCount)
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
        hintTargetIndices = try container.decode([Int].self, forKey: .hintTargetIndices)
        errorIndices = try container.decode([Int].self, forKey: .errorIndices)
        mistakeCount = try container.decode(Int.self, forKey: .mistakeCount)
        mistakeLimit = try container.decodeIfPresent(Int.self, forKey: .mistakeLimit)
        elapsedSeconds = try container.decode(Int.self, forKey: .elapsedSeconds)
        requiresGuessing = try container.decode(Bool.self, forKey: .requiresGuessing)
        isCompleted = try container.decode(Bool.self, forKey: .isCompleted)
        isFailed = try container.decode(Bool.self, forKey: .isFailed)
        hasRecordedCompletion = try container.decode(Bool.self, forKey: .hasRecordedCompletion)
    }

    /// v2 저장 프로퍼티와 정확히 1:1로 대응하는 키.
    /// case를 추가·삭제할 때는 저장 프로퍼티도 함께 바꿔야 한다(그렇지 않으면 encode 합성이 깨진다).
    /// legacy 전용 키는 절대 여기에 넣지 않는다 — `LegacyCodingKeys`를 쓴다.
    private enum CodingKeys: String, CodingKey {
        case version, puzzleID, requestedDifficultyRaw, difficultyRaw
        case puzzleBoard, solutionBoard, values, isGiven, pencilMarks
        case selectedIndices, highlightedNumber, fixedNumber, inputModeRaw
        case hintTargetIndices, errorIndices, mistakeCount, mistakeLimit
        case elapsedSeconds, hintsUsed, requiresGuessing
        case isCompleted, isFailed, hasRecordedCompletion
    }

    /// 과거 버전에만 존재했던 키. 읽기 전용이며 새로 기록되지 않는다.
    private enum LegacyCodingKeys: String, CodingKey {
        /// v1: 남은 무료 힌트 수.
        case hintCount
    }

    func restoreState() -> GameState? {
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
            hintsUsed >= 0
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
            // 범위를 벗어난 값은 거부하지 않고 걸러낸다(라운드 3 리뷰 반영).
            // 이 필드는 복원 직후 GameViewModel.normalizedRestoredState가 무조건 비우므로
            // 값 자체가 버려진다. 그런 필드를 검증 guard에 두면 "버려질 값 하나가 어긋났다"가
            // restoreState() == nil로, 그 nil이 GameProgressRepository.latestProgress()에서
            // 진행 중 퍼즐 행 삭제로 이어진다(알려진 이슈, 5단계 범위 밖).
            // 파괴적 실패를 무의미한 검증에 매달아 두지 않는다.
            hintTargetIndices: Set(hintTargetIndices.filter(Self.isValidIndex)),
            errorIndices: Set(errorIndices),
            mistakeCount: mistakeCount,
            mistakeLimit: mistakeLimit,
            elapsedSeconds: elapsedSeconds,
            hintsUsed: hintsUsed,
            requiresGuessing: requiresGuessing,
            isCompleted: isCompleted,
            isFailed: isFailed,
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
