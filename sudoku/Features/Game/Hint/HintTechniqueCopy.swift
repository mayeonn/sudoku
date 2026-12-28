// HintTechniqueCopy.swift
// sudoku
//
// 힌트 바텀 시트에 표시할 기법별 설명 문안.
//
// 다국어(10-4):
// - 모든 문안은 String Catalog(Localizable.xcstrings)의 의미 키로 둔다. 이 타입은 키와
//   인자만 조립하고, 번역·어순·복수형은 카탈로그가 처리한다.
// - 언어는 iOS가 소유한다(10-4 (C) 결정). 이 타입은 언어 인자를 받지 않고 `String(localized:)`가
//   앱별 언어 설정이 정한 번들 locale을 따른다. 그래서 View·GameViewModel·HintEngine 어디서도
//   언어를 알거나 주입할 필요가 없다(표시 책임과 결정 책임의 분리).
// - 좌표/house 이름은 그 자체가 번역 대상이라 키 + 1-based 정수 인자로 조립한다(cellName/houseName).
// - 가변 개수의 절(나열)이 들어가는 문장은 **개수별 종결 프레임**(frame.1/2/3 또는 ListFormatter
//   연결)으로 조립한다. 한국어 나열을 영어식 "A, B and C"로 억지로 맞추지 않고, 각 언어 카탈로그가
//   자연스러운 종결을 갖게 한다.

import Foundation

enum HintTechniqueCopy {

    // MARK: - 기법 이름

    static func title(for technique: SolveTechnique) -> String {
        String(localized: technique.titleKey)
    }

    // MARK: - 기법 원리 (1페이지)

    static func principle(for technique: SolveTechnique) -> String {
        String(localized: technique.principleKey)
    }

    // MARK: - 근거 (2페이지)

    /// **이 보드에서** 기법이 성립하는 근거. `principle`(일반론)과 달리 좌표·숫자·unit 이름을
    /// 끼워 조립한다.
    ///
    /// `.reveal`/`.unavailable`은 빈 문자열이다 — 근거가 없는 것이 사실이고, 없는 근거를
    /// 지어내면 "오답 위치를 지목하지 않는다"를 우회하는 통로가 된다.
    /// 그 경로는 `HintResolution.hasEvidence == false`이므로 근거 페이지 자체가 나타나지 않는다.
    static func evidence(for resolution: HintResolution) -> String {
        guard case .logical(let step) = resolution else { return "" }
        let current = techniqueEvidence(step)
        guard !step.prerequisites.isEmpty else { return current }
        let prerequisites = step.prerequisites.map { prerequisite in
            let title = title(for: prerequisite.technique)
            let conclusion = eliminationConclusion(
                prerequisite.eliminations,
                focusValues: prerequisite.focusValues
            )
            return String(localized: "hint.prerequisite.item \(title) \(conclusion)")
        }
        return String(
            localized:
                "hint.prerequisite.context \(localizedList(prerequisites)) \(current)"
        )
    }

    private static func techniqueEvidence(_ step: HintStep) -> String {
        switch step.technique {
        case .nakedSingle:
            return nakedSingleEvidence(step)
        case .hiddenSingle:
            return hiddenSingleEvidence(step)
        case .nakedPair:
            return nakedPairEvidence(step)
        case .hiddenPair:
            return hiddenPairEvidence(step)
        case .pointingPair, .boxLineReduction:
            return lineBoxEvidence(step)
        case .xWing, .swordfish:
            return fishEvidence(step)
        }
    }

    /// Naked Single: 지워진 값들을 **대상 칸과의 관계(행/열/박스)로 묶어** 적는다.
    /// 좌표 8개를 나열하는 것보다 "어느 줄을 보라"는 지시가 가려짐에 강하다.
    ///
    /// 절(행/열/박스)은 1~3개가 나오므로 **개수별 종결 프레임**으로 조립한다. 각 절은
    /// `hint.nakedSingle.clause`(house + 숫자 목록) 하나로 만들고, 1/2/3개 각각의 종결 문장을
    /// 카탈로그가 자연스럽게 쓰게 한다.
    private static func nakedSingleEvidence(_ step: HintStep) -> String {
        guard let placement = step.placements.first else { return "" }
        let target = placement.index
        let (row, column) = (target / 9, target % 9)
        var byRow: [Int] = []
        var byColumn: [Int] = []
        var byBox: [Int] = []
        for item in step.evidence {
            guard case .blocks(let value, _) = item.role else { continue }
            let (r, c) = (item.index / 9, item.index % 9)
            if r == row {
                byRow.append(value)
            } else if c == column {
                byColumn.append(value)
            } else {
                byBox.append(value)
            }
        }
        let removedCount = byRow.count + byColumn.count + byBox.count
        let cell = cellName(target)

        var clauses: [String] = []
        func addClause(_ values: [Int], _ house: SolveHouse) {
            guard !values.isEmpty else { return }
            let numbers = numberList(values.sorted())
            clauses.append(
                String(localized: "hint.nakedSingle.clause \(houseName(house)) \(numbers)"))
        }
        addClause(byRow, .row(row))
        addClause(byColumn, .column(column))
        addClause(byBox, .box((row / 3) * 3 + column / 3))

        guard !clauses.isEmpty else {
            // 근거를 하나도 못 찾는 경로는 힌트 흐름에서 도달하지 않는다
            // (HintEngine.hintStep 주석의 신선한 CandidateGrid 논증). 빈 문장은 만들지 않는다.
            return String(localized: "hint.nakedSingle.onlyFit \(cell) \(placement.value)")
        }

        let joined = clauseList(clauses, frame: .nakedSingle)
        return String(
            localized: "hint.nakedSingle.conclusion \(joined) \(cell) \(removedCount) \(placement.value)"
        )
    }

    /// Hidden Single: house의 다른 빈 칸이 왜 그 값을 받을 수 없는지를 **blocker 기준으로 묶어** 적는다.
    /// blocker 하나가 여러 칸을 막는 경우가 흔하므로(같은 열의 값 하나가 대상 행의 여러 칸을 막는다)
    /// blocker를 한 번만 부르고 막힌 칸들을 열거한다.
    private static func hiddenSingleEvidence(_ step: HintStep) -> String {
        guard let placement = step.placements.first,
            let house = step.constrainingHouses.first,
            let value = step.focusValues.first
        else { return "" }
        let houseText = houseName(house)
        let target = cellName(placement.index)
        let opening = String(localized: "hint.hiddenSingle.opening \(houseText) \(value)")

        let groups = groupedBlockers(step.evidence)
        guard !groups.isEmpty else {
            return String(localized: "hint.hiddenSingle.allBlocked \(opening) \(target)")
        }

        let clauses = groups.map { group -> String in
            let blocker = cellName(group.blockerIndex)
            let blocked = summarizedCellNames(group.blockedIndices)
            return String(localized: "hint.hiddenSingle.clause \(blocker) \(group.value) \(blocked)")
        }
        let joined = clauseList(clauses, frame: .hiddenSingle)
        return String(localized: "hint.hiddenSingle.conclusion \(opening) \(joined) \(target)")
    }

    private static func nakedPairEvidence(_ step: HintStep) -> String {
        let houseText = houseNames(step.constrainingHouses)
        let cells = summarizedCellNames(patternIndices(step))
        let numbers = numberList(step.focusValues)
        let eliminatingText = houseNames(step.eliminatingHouses)
        return String(
            localized: "hint.nakedPair.evidence \(houseText) \(cells) \(numbers) \(eliminatingText)")
    }

    private static func hiddenPairEvidence(_ step: HintStep) -> String {
        let houseText = houseNames(step.constrainingHouses)
        let cells = summarizedCellNames(patternIndices(step))
        let numbers = numberList(step.focusValues)
        return String(localized: "hint.hiddenPair.evidence \(houseText) \(numbers) \(cells)")
    }

    /// Pointing Pair와 Box-Line Reduction. 두 기법은 constraining/eliminating house가 서로
    /// 뒤바뀐 같은 논증이므로 문형 하나로 덮는다.
    private static func lineBoxEvidence(_ step: HintStep) -> String {
        let constraining = houseNames(step.constrainingHouses)
        let eliminating = houseNames(step.eliminatingHouses)
        let cells = summarizedCellNames(patternIndices(step))
        let value = step.focusValues.first ?? 0
        return String(
            localized: "hint.lineBox.evidence \(constraining) \(value) \(cells) \(eliminating)")
    }

    /// X-Wing과 Swordfish. base 줄 수만 다르고 논증이 같다.
    private static func fishEvidence(_ step: HintStep) -> String {
        let constraining = houseNames(step.constrainingHouses)
        let eliminating = houseNames(step.eliminatingHouses)
        let cells = summarizedCellNames(patternIndices(step))
        let value = step.focusValues.first ?? 0
        return String(
            localized: "hint.fish.evidence \(value) \(constraining) \(cells) \(eliminating)")
    }

    // MARK: - 근거 조립 헬퍼

    private static func patternIndices(_ step: HintStep) -> [Int] {
        step.evidence.filter { $0.role == .pattern }.map(\.index)
    }

    /// 숫자 목록을 앱의 현재 번들 언어가 정한 목록 문법으로 잇는다.
    private static func numberList(_ values: [Int]) -> String {
        localizedList(values.map(String.init))
    }

    /// blocker 기준 그룹핑. `(blocker 칸, 값)` → 그 blocker가 막은 칸들.
    ///
    /// 절 순서는 값 오름차순 → blocker index 오름차순으로 고정해 재호출마다 같은 문장이 나온다.
    static func groupedBlockers(
        _ evidence: [HintEvidence]
    ) -> [(blockerIndex: Int, value: Int, blockedIndices: [Int])] {
        struct Key: Hashable {
            let blocker: Int
            let value: Int
        }
        var grouped: [Key: [Int]] = [:]
        for item in evidence {
            guard case .blocks(let value, let blockedIndex) = item.role else { continue }
            grouped[Key(blocker: item.index, value: value), default: []].append(blockedIndex)
        }
        return
            grouped
            .sorted {
                if $0.key.value != $1.key.value { return $0.key.value < $1.key.value }
                return $0.key.blocker < $1.key.blocker
            }
            .map {
                (blockerIndex: $0.key.blocker, value: $0.key.value, blockedIndices: $0.value.sorted())
            }
    }

    /// 칸 이름을 나열한다. 개수가 많으면 앞 4칸만 적고 나머지는 개수로 요약한다
    /// (Swordfish는 패턴 칸이 최대 9개다).
    private static func summarizedCellNames(_ indices: [Int]) -> String {
        let names = indices.map { cellName($0) }
        let shown = names.prefix(4)
        let extra = names.count - shown.count
        let text = localizedList(Array(shown))
        guard extra > 0 else { return text }
        return String(localized: "hint.cells.more \(text) \(extra)")
    }

    /// 개수별 종결 프레임을 가진 절 나열의 종류. 각 family는 1·2·3개 전용 프레임과 4개 이상용
    /// `many` 프레임을 카탈로그에 갖는다. `String.LocalizationValue`는 런타임 문자열을 **인자**로만
    /// 받고 키 자체를 런타임에 합성할 수 없으므로, 키 리터럴을 family별로 고정해 둔다.
    private enum ClauseFrame {
        case nakedSingle
        case hiddenSingle
        case elimination
    }

    /// 가변 개수 절을 하나의 문장으로 잇는다.
    /// 1·2·3개는 각 언어가 자연스러운 종결(한국어 "…있고 …있습니다", 영어 "A, B and C")을 갖도록
    /// 전용 프레임을 쓰고, 4개 이상은 `many` 프레임이 번들 언어의 목록 문법으로 잇는다.
    private static func clauseList(_ clauses: [String], frame: ClauseFrame) -> String {
        let joinedMany = localizedList(clauses)
        switch frame {
        case .nakedSingle:
            switch clauses.count {
            case 0: return ""
            case 1: return String(localized: "hint.nakedSingle.frame.1 \(clauses[0])")
            case 2: return String(localized: "hint.nakedSingle.frame.2 \(clauses[0]) \(clauses[1])")
            case 3:
                return String(
                    localized: "hint.nakedSingle.frame.3 \(clauses[0]) \(clauses[1]) \(clauses[2])")
            default: return String(localized: "hint.nakedSingle.frame.many \(joinedMany)")
            }
        case .hiddenSingle:
            switch clauses.count {
            case 0: return ""
            case 1: return String(localized: "hint.hiddenSingle.frame.1 \(clauses[0])")
            case 2:
                return String(localized: "hint.hiddenSingle.frame.2 \(clauses[0]) \(clauses[1])")
            case 3:
                return String(
                    localized: "hint.hiddenSingle.frame.3 \(clauses[0]) \(clauses[1]) \(clauses[2])")
            default: return String(localized: "hint.hiddenSingle.frame.many \(joinedMany)")
            }
        case .elimination:
            switch clauses.count {
            case 0: return ""
            case 1: return String(localized: "hint.elimination.frame.1 \(clauses[0])")
            case 2:
                return String(localized: "hint.elimination.frame.2 \(clauses[0]) \(clauses[1])")
            case 3:
                return String(
                    localized: "hint.elimination.frame.3 \(clauses[0]) \(clauses[1]) \(clauses[2])")
            default: return String(localized: "hint.elimination.frame.many \(joinedMany)")
            }
        }
    }

    // MARK: - House 표기

    /// house 목록을 사람이 읽는 이름으로 잇는다.
    static func houseNames(_ houses: [SolveHouse]) -> String {
        localizedList(houses.map { houseName($0) })
    }

    /// house 하나를 사람이 읽는 이름으로 바꾼다(1-based). house 이름 자체가 번역 대상이라
    /// 키 + 1-based 인덱스 인자로 조립한다. 박스는 시작 행/열(1-based)을 넘긴다.
    static func houseName(_ house: SolveHouse) -> String {
        switch house {
        case .row(let r):
            return String(localized: "hint.house.row \(r + 1)")
        case .column(let c):
            return String(localized: "hint.house.column \(c + 1)")
        case .box(let b):
            let rowStart = (b / 3) * 3 + 1
            let columnStart = (b % 3) * 3 + 1
            // 번역이 산술을 못 하므로 끝 행/열까지 네 값을 모두 넘긴다.
            return String(
                localized:
                    "hint.house.box \(rowStart) \(rowStart + 2) \(columnStart) \(columnStart + 2)")
        }
    }

    // MARK: - Fallback(정답 공개) 문안

    static func revealTitle() -> String {
        String(localized: "hint.reveal.title")
    }

    /// 논리 단계를 제시할 수 없는 상황을 설명한다.
    /// 오답 때문인지 추측이 필요한 퍼즐 때문인지는 구분해서 말하지 않는다 —
    /// 원인 진단은 힌트 문안의 책임이 아니며, 같은 reveal 결과는 같은 설명을 가져야 한다.
    static func revealPrinciple() -> String {
        String(localized: "hint.reveal.principle")
    }

    // MARK: - 결론 (2페이지)

    /// 2페이지에 표시할 결론 문장. 좌표와 숫자를 끼워 조립한다.
    static func conclusion(for resolution: HintResolution) -> String {
        switch resolution {
        case .logical(let step):
            if let placement = step.placements.first {
                return placementConclusion(placement)
            }
            return eliminationConclusion(step.eliminations, focusValues: step.focusValues)
        case .reveal(let reveal):
            return String(localized: "hint.reveal.conclusion \(cellName(reveal.index)) \(reveal.value)")
        case .unavailable:
            return ""
        }
    }

    private static func placementConclusion(_ placement: HintPlacement) -> String {
        String(localized: "hint.placement.conclusion \(cellName(placement.index)) \(placement.value)")
    }

    /// 후보 제거 결론. **칸마다 실제로 지워지는 값만** 적는다.
    ///
    /// 제거값을 합집합으로 한 번에 적지 않는 이유: Solver의 nakedPair/hiddenPair는 칸별로 서로
    /// 다른 값 목록을 만든다(예: 페어 {3,5}에서 `[R:[3], S:[5]]`). 합집합으로 적으면 각 칸이
    /// 실제로 잃는 후보를 과대 표시한다. 그래서 **같은 값 목록을 갖는 칸끼리 묶어** 그룹마다
    /// 한 절을 만든다. 대상 칸이 많을 수 있으므로 그룹 안에서는 앞 3칸만 적고 나머지는 개수로 요약한다.
    private static func eliminationConclusion(
        _ eliminations: [HintElimination],
        focusValues: [Int]
    ) -> String {
        let groups = groupedEliminations(eliminations)

        // 제거 대상이 하나도 없는 결론은 현재 솔버에서 나오지 않지만, 빈 문장을 만들지 않도록
        // focusValues로 대체한다.
        guard !groups.isEmpty else {
            return String(localized: "hint.elimination.focusOnly \(numberList(focusValues))")
        }

        let clauses = groups.map { group -> String in
            let names = group.indices.map { cellName($0) }
            let shown = names.prefix(3)
            let extra = names.count - shown.count
            let numbers = numberList(group.values)
            let cellText: String
            if extra > 0 {
                cellText = String(localized: "hint.cells.more \(localizedList(Array(shown))) \(extra)")
            } else {
                cellText = localizedList(Array(shown))
            }
            return String(localized: "hint.elimination.clause \(cellText) \(numbers)")
        }
        let joined = clauseList(clauses, frame: .elimination)
        return String(localized: "hint.elimination.conclusion \(joined)")
    }

    /// 같은 값 목록을 갖는 제거 대상 칸끼리 묶는다.
    /// 그룹 순서는 eliminations의 등장 순서(솔버가 결정적으로 만든 순서)를 따르고,
    /// 그룹 안의 칸은 flat index 오름차순으로 정렬해 문장이 재호출마다 동일하게 나오게 한다.
    private static func groupedEliminations(
        _ eliminations: [HintElimination]
    ) -> [(values: [Int], indices: [Int])] {
        var order: [[Int]] = []
        var indicesByValues: [[Int]: [Int]] = [:]
        for elimination in eliminations {
            let key = elimination.values.sorted()
            guard !key.isEmpty else { continue }
            if indicesByValues[key] == nil { order.append(key) }
            indicesByValues[key, default: []].append(elimination.index)
        }
        return order.map { (values: $0, indices: (indicesByValues[$0] ?? []).sorted()) }
    }

    // MARK: - 적용 버튼 안내

    /// "적용"이 실제로 무슨 일을 하는지 알려주는 한 줄.
    /// 후보 제거 기법에서는 값을 채우지 않고 후보 메모와 엔진의 논리 상태를 갱신하므로
    /// 버튼 의미가 기법에 따라 달라진다는 점을 명시한다.
    static func applyDescription(for resolution: HintResolution) -> String {
        switch resolution {
        case .logical(let step) where !step.isPlacement:
            return String(localized: "hint.apply.eliminate")
        default:
            return String(localized: "hint.apply.place")
        }
    }

    /// 적용할 수 없는 결과에 표시하는 안내. 현재는 unavailable 경로만 해당한다.
    static func applyUnavailableNote() -> String {
        String(localized: "hint.apply.unavailable")
    }

    // MARK: - 버튼 라벨

    static func nextAction() -> String {
        String(localized: "hint.action.next")
    }

    static func backAction() -> String {
        String(localized: "hint.action.back")
    }

    static func applyAction() -> String {
        String(localized: "hint.action.apply")
    }

    // MARK: - 좌표 표기

    /// flat index를 사람이 읽는 좌표로 바꾼다(1-based). 좌표 표기(한국어 "N행 M열", 영어 "RnCm")가
    /// 번역 대상이라 키 + 1-based 행/열 인자로 조립한다.
    static func cellName(_ index: Int) -> String {
        let row = index / 9 + 1
        let column = index % 9 + 1
        return String(localized: "hint.cell.name \(row) \(column)")
    }

    /// 목록 문법은 표시 언어의 일부다. `Locale.current`는 사용자의 지역 형식을 가리켜 앱별 언어와
    /// 다를 수 있으므로, 문자열을 해석하는 `Bundle.main`의 preferred localization을 그대로 쓴다.
    private static func localizedList(_ values: [String]) -> String {
        guard values.count > 1 else { return values.first ?? "" }
        let formatter = ListFormatter()
        let identifier =
            Bundle.main.preferredLocalizations.first
            ?? Bundle.main.developmentLocalization
            ?? "en"
        formatter.locale = Locale(identifier: identifier)
        return formatter.string(from: values) ?? values.joined(separator: ", ")
    }
}

// MARK: - SolveTechnique 현지화 키

extension SolveTechnique {
    fileprivate var titleKey: String.LocalizationValue {
        switch self {
        case .nakedSingle: return "hint.technique.nakedSingle.title"
        case .hiddenSingle: return "hint.technique.hiddenSingle.title"
        case .nakedPair: return "hint.technique.nakedPair.title"
        case .hiddenPair: return "hint.technique.hiddenPair.title"
        case .pointingPair: return "hint.technique.pointingPair.title"
        case .boxLineReduction: return "hint.technique.boxLineReduction.title"
        case .xWing: return "hint.technique.xWing.title"
        case .swordfish: return "hint.technique.swordfish.title"
        }
    }

    fileprivate var principleKey: String.LocalizationValue {
        switch self {
        case .nakedSingle: return "hint.technique.nakedSingle.principle"
        case .hiddenSingle: return "hint.technique.hiddenSingle.principle"
        case .nakedPair: return "hint.technique.nakedPair.principle"
        case .hiddenPair: return "hint.technique.hiddenPair.principle"
        case .pointingPair: return "hint.technique.pointingPair.principle"
        case .boxLineReduction: return "hint.technique.boxLineReduction.principle"
        case .xWing: return "hint.technique.xWing.principle"
        case .swordfish: return "hint.technique.swordfish.principle"
        }
    }
}
