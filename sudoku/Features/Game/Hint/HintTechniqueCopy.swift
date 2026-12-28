// HintTechniqueCopy.swift
// sudoku
//
// 힌트 바텀 시트에 표시할 기법별 설명 문안(한국어/영어).
//
// 저장 위치 결정(REQUIREMENTS 05절 미결 항목 결론):
// 이 문안은 String Catalog / Localizable.strings가 아니라 **순수 Swift 파일 한 곳**에 둔다.
// 근거:
// - 다국어 리소스 체계 도입은 10단계 범위다. 5단계에서 리소스 파일을 만들면
//   10단계가 옮겨야 할 대상이 늘고 Xcode 프로젝트 설정 작업도 함께 생긴다.
// - 결론 문장은 좌표·숫자를 끼워 넣어 조립해야 하므로 어차피 순수 함수가 필요하다.
// - 10단계에서는 이 파일의 상수만 리소스 키로 치환하면 되고 호출부는 바뀌지 않는다.
//
// 언어는 View가 AppSettings.language에서 주입한다. GameViewModel과 HintEngine은
// 언어를 알지 않는다(표시 책임과 결정 책임의 분리).

import Foundation

enum HintTechniqueCopy {

    // MARK: - 기법 이름

    static func title(for technique: SolveTechnique, language: AppSettings.Language) -> String {
        switch language {
        case .korean:
            switch technique {
            case .nakedSingle: return "단일 후보 (Naked Single)"
            case .hiddenSingle: return "숨은 단일 후보 (Hidden Single)"
            case .nakedPair: return "단일 후보 쌍 (Naked Pair)"
            case .hiddenPair: return "숨은 후보 쌍 (Hidden Pair)"
            case .pointingPair: return "가리키는 쌍 (Pointing Pair)"
            case .boxLineReduction: return "박스-라인 축소 (Box-Line Reduction)"
            case .xWing: return "X-Wing"
            case .swordfish: return "Swordfish"
            }
        case .english:
            switch technique {
            case .nakedSingle: return "Naked Single"
            case .hiddenSingle: return "Hidden Single"
            case .nakedPair: return "Naked Pair"
            case .hiddenPair: return "Hidden Pair"
            case .pointingPair: return "Pointing Pair"
            case .boxLineReduction: return "Box-Line Reduction"
            case .xWing: return "X-Wing"
            case .swordfish: return "Swordfish"
            }
        }
    }

    // MARK: - 기법 원리 (1페이지)

    static func principle(for technique: SolveTechnique, language: AppSettings.Language) -> String {
        switch language {
        case .korean:
            switch technique {
            case .nakedSingle:
                return "한 칸에 들어갈 수 있는 숫자가 하나뿐일 때입니다. 같은 줄과 박스에 이미 놓인 숫자를 모두 지우면 후보가 하나만 남습니다."
            case .hiddenSingle:
                return "한 줄이나 박스 안에서 어떤 숫자가 들어갈 수 있는 칸이 하나뿐일 때입니다. 그 칸에 다른 후보가 남아 있어도 그 숫자는 거기밖에 갈 곳이 없습니다."
            case .nakedPair:
                return "같은 줄이나 박스의 두 칸이 똑같은 두 후보만 가질 때입니다. 두 숫자는 그 두 칸을 나눠 차지하므로, 같은 줄의 다른 칸에서는 두 숫자를 지울 수 있습니다."
            case .hiddenPair:
                return "한 줄이나 박스에서 두 숫자가 같은 두 칸에만 들어갈 수 있을 때입니다. 그 두 칸은 두 숫자가 차지하므로, 두 칸에 남은 다른 후보를 지울 수 있습니다."
            case .pointingPair:
                return "한 박스 안에서 어떤 숫자의 후보가 같은 행(또는 열)에만 모여 있을 때입니다. 그 숫자는 박스 안 그 줄에 들어가므로, 같은 줄의 박스 밖 칸에서는 지울 수 있습니다."
            case .boxLineReduction:
                return "한 행(또는 열)에서 어떤 숫자의 후보가 한 박스 안에만 모여 있을 때입니다. 그 숫자는 그 줄에 들어가야 하므로, 같은 박스의 다른 줄 칸에서는 지울 수 있습니다."
            case .xWing:
                return "어떤 숫자가 두 행에서 각각 같은 두 열에만 후보로 남을 때입니다. 두 행은 그 두 열을 엇갈려 나눠 쓰므로, 두 열의 다른 행 칸에서는 그 숫자를 지울 수 있습니다."
            case .swordfish:
                return "X-Wing을 세 줄로 확장한 기법입니다. 어떤 숫자의 후보가 세 행에서 같은 세 열 안에만 남으면, 그 세 열의 다른 행 칸에서는 그 숫자를 지울 수 있습니다."
            }
        case .english:
            switch technique {
            case .nakedSingle:
                return
                    "A cell has only one possible number left. Once every value already placed in its row, column, and box is ruled out, a single candidate remains."
            case .hiddenSingle:
                return
                    "Within one row, column, or box, a number fits in only one cell. Even if that cell still has other candidates, this number has nowhere else to go."
            case .nakedPair:
                return
                    "Two cells in the same unit hold exactly the same two candidates. Those two numbers must occupy those two cells, so they can be removed from every other cell in that unit."
            case .hiddenPair:
                return
                    "Two numbers can only go into the same two cells of a unit. Those cells are reserved for the pair, so their remaining candidates can be removed."
            case .pointingPair:
                return
                    "Inside a box, a number's candidates all sit in one row (or column). The number must land on that line inside the box, so it can be removed from the rest of that line outside the box."
            case .boxLineReduction:
                return
                    "In one row (or column), a number's candidates all sit inside a single box. The number must land on that line, so it can be removed from the box's other cells."
            case .xWing:
                return
                    "A number is left as a candidate in exactly the same two columns of two different rows. The two rows must split those columns, so the number can be removed from those columns in every other row."
            case .swordfish:
                return
                    "Swordfish extends X-Wing to three lines. If a number's candidates in three rows fit inside the same three columns, the number can be removed from those columns in every other row."
            }
        }
    }

    // MARK: - 근거 (2페이지, 5-1단계)

    /// **이 보드에서** 기법이 성립하는 근거. `principle`(일반론)과 달리 좌표·숫자·unit 이름을
    /// 끼워 조립한다.
    ///
    /// 문장이 자립하게 쓰는 이유: 시트가 보드 하단을 덮을 수 있으므로 좌표와 unit 이름이
    /// 문장 안에 있어야 가려짐이 이해를 막지 않는다.
    ///
    /// `.reveal`/`.unavailable`은 빈 문자열이다 — 근거가 없는 것이 사실이고, 없는 근거를
    /// 지어내면 "오답 위치를 지목하지 않는다"(5단계 결론)를 우회하는 통로가 된다.
    /// 그 경로는 `HintResolution.hasEvidence == false`이므로 근거 페이지 자체가 나타나지 않는다.
    static func evidence(for resolution: HintResolution, language: AppSettings.Language) -> String {
        guard case .logical(let step) = resolution else { return "" }
        switch step.technique {
        case .nakedSingle:
            return nakedSingleEvidence(step, language: language)
        case .hiddenSingle:
            return hiddenSingleEvidence(step, language: language)
        case .nakedPair:
            return nakedPairEvidence(step, language: language)
        case .hiddenPair:
            return hiddenPairEvidence(step, language: language)
        case .pointingPair, .boxLineReduction:
            return lineBoxEvidence(step, language: language)
        case .xWing, .swordfish:
            return fishEvidence(step, language: language)
        }
    }

    /// Naked Single: 지워진 값들을 **대상 칸과의 관계(행/열/박스)로 묶어** 적는다.
    /// 좌표 8개를 나열하는 것보다 "어느 줄을 보라"는 지시가 가려짐에 강하다.
    private static func nakedSingleEvidence(
        _ step: HintStep,
        language: AppSettings.Language
    ) -> String {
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
        let cell = cellName(target, language: language)

        var clauses: [String] = []
        func addClause(_ values: [Int], _ house: SolveHouse) {
            guard !values.isEmpty else { return }
            let numbers = values.sorted().map(String.init).joined(separator: ", ")
            let name = houseName(house, language: language)
            switch language {
            case .korean: clauses.append("\(name)에 이미 \(numbers)이(가) 있고")
            case .english: clauses.append("\(name) already has \(numbers)")
            }
        }
        addClause(byRow, .row(row))
        addClause(byColumn, .column(column))
        addClause(byBox, .box((row / 3) * 3 + column / 3))

        guard !clauses.isEmpty else {
            // 근거를 하나도 못 찾는 경로는 힌트 흐름에서 도달하지 않는다
            // (HintEngine.hintStep 주석의 신선한 CandidateGrid 논증). 빈 문장은 만들지 않는다.
            switch language {
            case .korean: return "\(cell)에 들어갈 수 있는 숫자는 \(placement.value)뿐입니다."
            case .english: return "\(placement.value) is the only number that fits \(cell)."
            }
        }

        switch language {
        case .korean:
            // 마지막 절의 "…있고"를 "…있습니다"로 닫는다.
            var joined = clauses.joined(separator: ", ")
            if joined.hasSuffix("있고") {
                joined.removeLast(2)
                joined += "있습니다"
            }
            return "\(joined). \(cell)에서 이 \(removedCount)개를 지우면 후보는 \(placement.value) 하나만 남습니다."
        case .english:
            let joined = listSentence(clauses, language: language)
            return "\(joined). Removing those \(removedCount) from \(cell) leaves only \(placement.value)."
        }
    }

    /// Hidden Single: house의 다른 빈 칸이 왜 그 값을 받을 수 없는지를 **blocker 기준으로 묶어** 적는다.
    /// blocker 하나가 여러 칸을 막는 경우가 흔하므로(같은 열의 값 하나가 대상 행의 여러 칸을 막는다)
    /// blocker를 한 번만 부르고 막힌 칸들을 열거한다. `groupedEliminations`와 같은 모양이다.
    private static func hiddenSingleEvidence(
        _ step: HintStep,
        language: AppSettings.Language
    ) -> String {
        guard let placement = step.placements.first,
            let house = step.constrainingHouses.first,
            let value = step.focusValues.first
        else { return "" }
        let houseText = houseName(house, language: language)
        let target = cellName(placement.index, language: language)

        let opening: String
        switch language {
        case .korean: opening = "\(houseText)에서 \(value)이(가) 들어갈 수 있는 칸을 봅니다."
        case .english: opening = "Look at where \(value) can go in \(houseText)."
        }

        let groups = groupedBlockers(step.evidence)
        guard !groups.isEmpty else {
            switch language {
            case .korean: return "\(opening) 다른 칸은 모두 막혀 있어 \(target)만 남습니다."
            case .english: return "\(opening) Every other cell is blocked, so only \(target) is left."
            }
        }

        let clauses = groups.map { group -> String in
            let blocker = cellName(group.blockerIndex, language: language)
            let blocked = summarizedCellNames(group.blockedIndices, language: language)
            switch language {
            case .korean: return "\(blocker)의 \(group.value)이(가) \(blocked)을(를) 막습니다"
            case .english: return "the \(group.value) at \(blocker) blocks \(blocked)"
            }
        }

        switch language {
        case .korean:
            return "\(opening) \(clauses.joined(separator: ", ")). 그래서 \(target)만 남습니다."
        case .english:
            return "\(opening) \(listSentence(clauses, language: language)). Only \(target) is left."
        }
    }

    private static func nakedPairEvidence(
        _ step: HintStep,
        language: AppSettings.Language
    ) -> String {
        let houseText = houseNames(step.constrainingHouses, language: language)
        let cells = summarizedCellNames(patternIndices(step), language: language)
        let numbers = step.focusValues.map(String.init).joined(separator: ", ")
        let eliminatingText = houseNames(step.eliminatingHouses, language: language)
        switch language {
        case .korean:
            return
                "\(houseText)의 \(cells)은(는) 후보가 \(numbers)뿐입니다. 두 숫자가 이 두 칸을 나눠 차지하므로 \(eliminatingText)의 다른 칸에서는 \(numbers)을(를) 지울 수 있습니다."
        case .english:
            return
                "In \(houseText), \(cells) hold only \(numbers) as candidates. Those two numbers must split those two cells, so \(numbers) can be removed from the other cells of \(eliminatingText)."
        }
    }

    private static func hiddenPairEvidence(
        _ step: HintStep,
        language: AppSettings.Language
    ) -> String {
        let houseText = houseNames(step.constrainingHouses, language: language)
        let cells = summarizedCellNames(patternIndices(step), language: language)
        let numbers = step.focusValues.map(String.init).joined(separator: ", ")
        switch language {
        case .korean:
            return
                "\(houseText)에서 \(numbers)이(가) 들어갈 수 있는 칸은 \(cells)뿐입니다. 이 두 칸은 두 숫자가 차지하므로 두 칸에 남은 다른 후보를 지울 수 있습니다."
        case .english:
            return
                "In \(houseText), \(numbers) can only go into \(cells). Those cells are reserved for the pair, so their remaining candidates can be removed."
        }
    }

    /// Pointing Pair와 Box-Line Reduction. 두 기법은 constraining/eliminating house가 서로
    /// 뒤바뀐 같은 논증이므로 문형 하나로 덮는다.
    private static func lineBoxEvidence(
        _ step: HintStep,
        language: AppSettings.Language
    ) -> String {
        let constraining = houseNames(step.constrainingHouses, language: language)
        let eliminating = houseNames(step.eliminatingHouses, language: language)
        let cells = summarizedCellNames(patternIndices(step), language: language)
        let value = step.focusValues.first.map(String.init) ?? ""
        switch language {
        case .korean:
            return
                "\(constraining)에서 \(value)이(가) 들어갈 수 있는 칸은 \(cells)뿐이고, 모두 \(eliminating)에 걸쳐 있습니다. 그래서 \(value)은(는) 그 겹치는 줄에 들어가고, \(eliminating)의 나머지 칸에서는 \(value)을(를) 지울 수 있습니다."
        case .english:
            return
                "In \(constraining), \(value) can only go into \(cells), and all of them lie in \(eliminating). So \(value) must land on the shared line, and it can be removed from the rest of \(eliminating)."
        }
    }

    /// X-Wing과 Swordfish. base 줄 수만 다르고 논증이 같다.
    private static func fishEvidence(
        _ step: HintStep,
        language: AppSettings.Language
    ) -> String {
        let constraining = houseNames(step.constrainingHouses, language: language)
        let eliminating = houseNames(step.eliminatingHouses, language: language)
        let cells = summarizedCellNames(patternIndices(step), language: language)
        let value = step.focusValues.first.map(String.init) ?? ""
        switch language {
        case .korean:
            return
                "\(value)이(가) 후보로 남은 칸은 \(constraining)에서 \(cells)뿐이고, 모두 \(eliminating) 안에 있습니다. 각 줄이 그 열들을 엇갈려 나눠 쓰므로 \(eliminating)의 다른 칸에서는 \(value)을(를) 지울 수 있습니다."
        case .english:
            return
                "Candidates for \(value) in \(constraining) sit only at \(cells), all inside \(eliminating). Those lines must split them, so \(value) can be removed from the other cells of \(eliminating)."
        }
    }

    // MARK: - 근거 조립 헬퍼

    private static func patternIndices(_ step: HintStep) -> [Int] {
        step.evidence.filter { $0.role == .pattern }.map(\.index)
    }

    /// blocker 기준 그룹핑. `(blocker 칸, 값)` → 그 blocker가 막은 칸들.
    ///
    /// 막힌 칸 기준으로 묶지 않는 이유: 관측되는 반복이 blocker 문구 반복이고,
    /// 막힌 칸 기준은 Naked Single을 blocker 8개가 든 한 그룹으로 뭉쳐 열거 형태를 잃는다.
    /// 절 순서는 값 오름차순 → blocker index 오름차순으로 고정해 재호출마다 같은 문장이 나온다.
    static func groupedBlockers(
        _ evidence: [HintEvidence]
    ) -> [(blockerIndex: Int, value: Int, blockedIndices: [Int])] {
        // 튜플은 Hashable이 아니라 Dictionary 키로 쓸 수 없다. 최소 struct를 둔다.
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
    /// (Swordfish는 패턴 칸이 최대 9개다). `eliminationConclusion`의 요약 관례와 같다.
    private static func summarizedCellNames(_ indices: [Int], language: AppSettings.Language) -> String {
        let names = indices.map { cellName($0, language: language) }
        let shown = names.prefix(4)
        let extra = names.count - shown.count
        var text = shown.joined(separator: ", ")
        guard extra > 0 else { return text }
        switch language {
        case .korean: text += " 외 \(extra)칸"
        case .english: text += " and \(extra) more cell(s)"
        }
        return text
    }

    /// 영어 문장에서 절을 자연스럽게 잇는다("A, B and C"). 한국어는 쉼표만 쓴다.
    private static func listSentence(_ clauses: [String], language: AppSettings.Language) -> String {
        guard language == .english, clauses.count > 1 else {
            return clauses.joined(separator: ", ")
        }
        let head = clauses.dropLast().joined(separator: ", ")
        return "\(head) and \(clauses[clauses.count - 1])"
    }

    // MARK: - House 표기

    /// house 목록을 사람이 읽는 이름으로 잇는다.
    static func houseNames(_ houses: [SolveHouse], language: AppSettings.Language) -> String {
        houses.map { houseName($0, language: language) }.joined(separator: ", ")
    }

    /// house 하나를 사람이 읽는 이름으로 바꾼다(1-based).
    static func houseName(_ house: SolveHouse, language: AppSettings.Language) -> String {
        switch house {
        case .row(let r):
            switch language {
            case .korean: return "\(r + 1)행"
            case .english: return "row \(r + 1)"
            }
        case .column(let c):
            switch language {
            case .korean: return "\(c + 1)열"
            case .english: return "column \(c + 1)"
            }
        case .box(let b):
            let rowStart = (b / 3) * 3 + 1
            let columnStart = (b % 3) * 3 + 1
            switch language {
            case .korean:
                return "\(rowStart)~\(rowStart + 2)행 × \(columnStart)~\(columnStart + 2)열 박스"
            case .english:
                return "the box at rows \(rowStart)-\(rowStart + 2), columns \(columnStart)-\(columnStart + 2)"
            }
        }
    }

    // MARK: - Fallback(정답 공개) 문안

    static func revealTitle(language: AppSettings.Language) -> String {
        switch language {
        case .korean: return "정답 한 칸 공개"
        case .english: return "Reveal One Cell"
        }
    }

    /// 논리 단계를 제시할 수 없는 상황을 설명한다.
    /// 오답 때문인지 추측이 필요한 퍼즐 때문인지는 구분해서 말하지 않는다 —
    /// 구분하면 즉시 오답 모드가 꺼진 플레이어에게 오답 존재를 간접 노출한다.
    static func revealPrinciple(language: AppSettings.Language) -> String {
        switch language {
        case .korean:
            return "지금 보드에서는 이 앱이 다루는 논리 기법으로 다음 칸을 확정할 수 없습니다. 대신 정답에서 한 칸을 공개합니다. 이미 채운 숫자 중 틀린 것이 있는지도 함께 확인해 보세요."
        case .english:
            return
                "No logical technique in this app can determine the next cell from the current board. One cell is revealed from the solution instead. It is also worth checking whether any number you already placed is wrong."
        }
    }

    // MARK: - 결론 (2페이지)

    /// 2페이지에 표시할 결론 문장. 좌표와 숫자를 끼워 조립한다.
    static func conclusion(for resolution: HintResolution, language: AppSettings.Language) -> String {
        switch resolution {
        case .logical(let step):
            if let placement = step.placements.first {
                return placementConclusion(placement, language: language)
            }
            return eliminationConclusion(step.eliminations, focusValues: step.focusValues, language: language)
        case .reveal(let reveal):
            switch language {
            case .korean:
                return "\(cellName(reveal.index, language: language))의 정답은 \(reveal.value)입니다."
            case .english:
                return "The answer at \(cellName(reveal.index, language: language)) is \(reveal.value)."
            }
        case .unavailable:
            return ""
        }
    }

    private static func placementConclusion(
        _ placement: HintPlacement,
        language: AppSettings.Language
    ) -> String {
        let cell = cellName(placement.index, language: language)
        switch language {
        case .korean: return "\(cell)에 \(placement.value)를 넣을 수 있습니다."
        case .english: return "You can place \(placement.value) at \(cell)."
        }
    }

    /// 후보 제거 결론. **칸마다 실제로 지워지는 값만** 적는다.
    ///
    /// 제거값을 합집합으로 한 번에 적지 않는 이유(라운드 3 리뷰 반영):
    /// Solver의 nakedPair/hiddenPair는 칸별로 서로 다른 값 목록을 만든다
    /// (예: 페어 {3,5}에서 `[R:[3], S:[5]]`). 합집합으로 적으면 "R, S의 후보에서 3, 5를
    /// 지울 수 있습니다"가 되어 각 칸이 실제로 잃는 후보를 과대 표시한다.
    /// `handleHintApply`는 칸별로 정확히 지우므로 보드가 망가지지는 않지만, 힌트 시트의
    /// 존재 이유가 설명 정확성이므로 문장도 적용 동작과 같은 말을 해야 한다.
    ///
    /// 그래서 **같은 값 목록을 갖는 칸끼리 묶어** 그룹마다 한 절을 만든다.
    /// 대상 칸이 많을 수 있으므로 그룹 안에서는 앞 3칸만 적고 나머지는 개수로 요약한다.
    private static func eliminationConclusion(
        _ eliminations: [HintElimination],
        focusValues: [Int],
        language: AppSettings.Language
    ) -> String {
        let groups = groupedEliminations(eliminations)

        // 제거 대상이 하나도 없는 결론은 현재 솔버에서 나오지 않는다(후보 제거 기법은 항상
        // eliminations를 채운다). 그래도 빈 문장을 만들지 않도록 focusValues로 대체한다.
        guard !groups.isEmpty else {
            let numbers = focusValues.map(String.init).joined(separator: ", ")
            switch language {
            case .korean:
                return "강조된 칸의 후보에서 \(numbers)을(를) 지울 수 있습니다. 값이 바로 확정되는 것은 아니고 후보만 줄어듭니다."
            case .english:
                return
                    "You can remove \(numbers) from the candidates of the highlighted cells. This does not place a value; it only narrows the candidates."
            }
        }

        let clauses = groups.map { group in
            let names = group.indices.map { cellName($0, language: language) }
            let shown = names.prefix(3)
            let extra = names.count - shown.count
            let numbers = group.values.map(String.init).joined(separator: ", ")
            switch language {
            case .korean:
                var cellText = shown.joined(separator: ", ")
                if extra > 0 { cellText += " 외 \(extra)칸" }
                return "\(cellText)에서 \(numbers)"
            case .english:
                var cellText = shown.joined(separator: ", ")
                if extra > 0 { cellText += " and \(extra) more cell(s)" }
                return "\(numbers) from \(cellText)"
            }
        }

        switch language {
        case .korean:
            return "\(clauses.joined(separator: ", "))을(를) 후보에서 지울 수 있습니다. 값이 바로 확정되는 것은 아니고 후보만 줄어듭니다."
        case .english:
            return
                "You can remove \(clauses.joined(separator: "; ")). This does not place a value; it only narrows the candidates."
        }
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
    /// 후보 제거 기법에서는 값을 채우지 않고 **플레이어가 적어둔 메모만** 지우기 때문에
    /// 버튼 의미가 기법에 따라 달라진다는 점을 명시한다.
    static func applyDescription(for resolution: HintResolution, language: AppSettings.Language) -> String {
        switch resolution {
        case .logical(let step) where !step.isPlacement:
            switch language {
            case .korean: return "적용하면 해당 칸의 메모에서 그 숫자만 지웁니다."
            case .english: return "Apply removes those numbers from the pencil marks of those cells."
            }
        default:
            switch language {
            case .korean: return "적용하면 해당 칸에 숫자를 채웁니다."
            case .english: return "Apply fills the number into that cell."
            }
        }
    }

    /// 적용할 것이 없을 때(지울 메모가 없는 후보 제거 기법) 표시하는 안내.
    static func applyUnavailableNote(language: AppSettings.Language) -> String {
        switch language {
        case .korean: return "지울 메모가 없어 적용할 것이 없습니다. 강조된 칸을 직접 확인해 보세요."
        case .english: return "There are no pencil marks to remove, so there is nothing to apply."
        }
    }

    // MARK: - 버튼 라벨

    static func nextAction(language: AppSettings.Language) -> String {
        switch language {
        case .korean: return "다음"
        case .english: return "Next"
        }
    }

    static func backAction(language: AppSettings.Language) -> String {
        switch language {
        case .korean: return "이전"
        case .english: return "Back"
        }
    }

    static func applyAction(language: AppSettings.Language) -> String {
        switch language {
        case .korean: return "적용"
        case .english: return "Apply"
        }
    }

    static func closeAction(language: AppSettings.Language) -> String {
        switch language {
        case .korean: return "닫기"
        case .english: return "Close"
        }
    }

    // MARK: - 좌표 표기

    /// flat index를 사람이 읽는 좌표로 바꾼다(1-based).
    static func cellName(_ index: Int, language: AppSettings.Language) -> String {
        let row = index / 9 + 1
        let column = index % 9 + 1
        switch language {
        case .korean: return "\(row)행 \(column)열"
        case .english: return "R\(row)C\(column)"
        }
    }
}
