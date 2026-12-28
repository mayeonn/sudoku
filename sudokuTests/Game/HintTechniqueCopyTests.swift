// HintTechniqueCopyTests.swift
// sudokuTests
//
// 힌트 문안의 **누락·조립 결함**을 막는 전수 테스트.
//
// 다국어(10-4) 이후 언어는 iOS가 소유하므로(approach C) 이 테스트는 번들이 해석한 단일 locale에서
// 돈다. 그래서 특정 언어의 리터럴("1행", "row 1")을 단정하지 않는다 — 대신:
// - 비어 있지 않음(키 누락·미해석 방지)
// - 조립 헬퍼(cellName/houseName) 결과가 실제로 문장에 들어감(locale 무관)
// - 남은 포맷 지정자(%)가 없음(인자 수 불일치·키 누락 방지)
// 를 단정한다. 번역 **내용**의 정확성은 사람이 읽어야 하므로 여기서 검증하지 않는다.

import Foundation
import Testing

@testable import sudoku

@MainActor
struct HintTechniqueCopyTests {

    /// 미해석 포맷 지정자가 남지 않았는지. 카탈로그 키 누락이나 인자 수 불일치면 "%@"/"%lld"가
    /// 문장에 그대로 남는데, 그걸 잡는다.
    private func expectNoResidualSpecifier(_ text: String, _ label: String) {
        #expect(!text.contains("%@"), "미해석 %@ 남음: \(label)")
        #expect(!text.contains("%lld"), "미해석 %lld 남음: \(label)")
        #expect(!text.contains("$@"), "미해석 위치 지정자 남음: \(label)")
    }
    // MARK: - 기법 이름 / 원리

    @Test func everyTechniqueHasNonEmptyTitleAndPrinciple() {
        for technique in SolveTechnique.allCases {
            let title = HintTechniqueCopy.title(for: technique)
            let principle = HintTechniqueCopy.principle(for: technique)
            #expect(
                !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "title 누락: \(technique)")
            #expect(
                !principle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "principle 누락: \(technique)")
            expectNoResidualSpecifier(title, "title \(technique)")
            expectNoResidualSpecifier(principle, "principle \(technique)")
        }
    }

    /// 기법 이름이 서로 구분되지 않으면 시트 제목이 잘못된 기법을 가리킬 수 있다.
    @Test func techniqueTitlesAreDistinct() {
        let titles = SolveTechnique.allCases.map { HintTechniqueCopy.title(for: $0) }
        #expect(Set(titles).count == SolveTechnique.allCases.count, "중복 title")
    }

    // MARK: - fallback / 버튼 문안

    @Test func fallbackAndButtonCopyIsPresent() {
        let strings = [
            HintTechniqueCopy.revealTitle(),
            HintTechniqueCopy.revealPrinciple(),
            HintTechniqueCopy.applyUnavailableNote(),
            HintTechniqueCopy.nextAction(),
            HintTechniqueCopy.backAction(),
            HintTechniqueCopy.applyAction(),
        ]
        for string in strings {
            #expect(
                !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "빈 문안")
            expectNoResidualSpecifier(string, "fallback/button")
        }
    }

    // MARK: - 결론 조립

    @Test func placementConclusionMentionsCellAndValue() {
        let resolution = HintResolution.logical(
            HintStep(
                technique: .nakedSingle,
                evidence: [HintEvidence(index: 39, role: .blocks(value: 3, blockedIndex: 40))],
                constrainingHouses: [],
                eliminatingHouses: [],
                focusValues: [7],
                placements: [HintPlacement(index: 40, value: 7)],
                eliminations: []
            )
        )
        let text = HintTechniqueCopy.conclusion(for: resolution)
        #expect(text.contains(HintTechniqueCopy.cellName(40)))
        #expect(text.contains("7"))
        expectNoResidualSpecifier(text, "placement conclusion")
        #expect(
            HintTechniqueCopy.applyDescription(for: resolution)
                .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
    }

    @Test func eliminationConclusionMentionsRemovedValuesAndSummarizesExtraCells() {
        let resolution = HintResolution.logical(
            HintStep(
                technique: .xWing,
                evidence: [0, 1, 2, 3].map { HintEvidence(index: $0, role: .pattern) },
                constrainingHouses: [.row(0), .row(1)],
                eliminatingHouses: [.column(1), .column(3)],
                focusValues: [4],
                placements: [],
                eliminations: [
                    HintElimination(index: 10, values: [4], cellCandidates: [4, 6]),
                    HintElimination(index: 20, values: [4], cellCandidates: [4, 7]),
                    HintElimination(index: 30, values: [4], cellCandidates: [4, 8]),
                    HintElimination(index: 40, values: [4], cellCandidates: [4, 9]),
                ]
            )
        )
        let text = HintTechniqueCopy.conclusion(for: resolution)
        #expect(text.contains("4"))
        // 앞 3칸만 이름으로 적고 나머지는 개수로 요약한다.
        #expect(text.contains(HintTechniqueCopy.cellName(10)))
        #expect(!text.contains(HintTechniqueCopy.cellName(40)))
        expectNoResidualSpecifier(text, "elimination conclusion")
        // 후보 제거 기법의 "적용" 안내는 값 채우기 안내와 달라야 한다.
        let elimination = HintTechniqueCopy.applyDescription(for: resolution)
        let placement = HintTechniqueCopy.applyDescription(
            for: .reveal(HintReveal(index: 1, value: 2)))
        #expect(elimination != placement)
    }

    /// 칸마다 지워지는 값이 다른 기법에서 제거값을 합집합으로 적으면 각 칸이 실제로 잃는 후보를
    /// 과대 표시한다. 두 칸이 각각 한 값만 잃는 케이스를 고정한다. locale 무관하게:
    /// - 두 칸 이름과 각 값("3","5")이 모두 등장하고
    /// - 숫자 목록 합집합("3, 5")은 등장하지 않는다(합집합이면 clause가 "3, 5"를 만든다).
    @Test func heterogeneousEliminationConclusionDoesNotOverReportValues() {
        let resolution = HintResolution.logical(
            HintStep(
                technique: .nakedPair,
                evidence: [0, 4].map { HintEvidence(index: $0, role: .pattern) },
                constrainingHouses: [.row(0)],
                eliminatingHouses: [.row(0)],
                focusValues: [3, 5],
                placements: [],
                eliminations: [
                    HintElimination(index: 2, values: [3], cellCandidates: [3, 7]),
                    HintElimination(index: 6, values: [5], cellCandidates: [5, 8]),
                ]
            )
        )
        let text = HintTechniqueCopy.conclusion(for: resolution)
        #expect(text.contains(HintTechniqueCopy.cellName(2)))
        #expect(text.contains(HintTechniqueCopy.cellName(6)))
        #expect(text.contains("3"))
        #expect(text.contains("5"))
        // 합집합 표기라면 한 절에 "3, 5"가 들어간다. 칸별 표기면 이 묶음은 나오지 않는다.
        #expect(!text.contains("3, 5"))
        expectNoResidualSpecifier(text, "heterogeneous elimination")
    }

    @Test func revealConclusionMentionsCellAndValue() {
        let resolution = HintResolution.reveal(HintReveal(index: 20, value: 4))
        let text = HintTechniqueCopy.conclusion(for: resolution)
        #expect(text.contains(HintTechniqueCopy.cellName(20)))
        #expect(text.contains("4"))
        expectNoResidualSpecifier(text, "reveal conclusion")
    }

    /// unavailable은 시트를 열지 않으므로 표시할 결론이 없다.
    @Test func unavailableHasEmptyConclusion() {
        #expect(HintTechniqueCopy.conclusion(for: .unavailable).isEmpty)
    }

    // MARK: - 근거 문안

    /// 8기법 모두 근거 문안이 비어 있지 않고 미해석 지정자가 남지 않는다.
    /// `SolveTechnique.allCases` 기반이므로 기법이 추가되면 이 테스트가 문안 누락을 잡는다.
    @Test func everyTechniqueHasNonEmptyEvidenceCopy() {
        for technique in SolveTechnique.allCases {
            let resolution = HintResolution.logical(Self.evidenceFixture(for: technique))
            let text = HintTechniqueCopy.evidence(for: resolution)
            #expect(
                !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "\(technique) 근거 문안이 비어 있다")
            expectNoResidualSpecifier(text, "evidence \(technique)")
        }
    }

    /// Naked Single 근거는 대상 칸과 지운 값, 지운 개수를 말한다.
    /// 브리프 관측 사례 1(R1C1 = 6, 1열이 8·4·2·1·3·9·5, 1행이 7)을 그대로 쓴다.
    @Test func nakedSingleEvidenceNamesTargetAndErasedValues() {
        let evidence = HintEngine.canonicalEvidence([
            HintEvidence(index: 45, role: .blocks(value: 1, blockedIndex: 0)),
            HintEvidence(index: 27, role: .blocks(value: 2, blockedIndex: 0)),
            HintEvidence(index: 54, role: .blocks(value: 3, blockedIndex: 0)),
            HintEvidence(index: 18, role: .blocks(value: 4, blockedIndex: 0)),
            HintEvidence(index: 72, role: .blocks(value: 5, blockedIndex: 0)),
            HintEvidence(index: 6, role: .blocks(value: 7, blockedIndex: 0)),
            HintEvidence(index: 9, role: .blocks(value: 8, blockedIndex: 0)),
            HintEvidence(index: 63, role: .blocks(value: 9, blockedIndex: 0)),
        ])
        let resolution = HintResolution.logical(
            HintStep(
                technique: .nakedSingle,
                evidence: evidence,
                constrainingHouses: [],
                eliminatingHouses: [],
                focusValues: [6],
                placements: [HintPlacement(index: 0, value: 6)],
                eliminations: []
            )
        )
        let text = HintTechniqueCopy.evidence(for: resolution)
        // 대상 칸(1-based 1행1열)과 성립 house(1행/1열) 이름이 들어간다.
        #expect(text.contains(HintTechniqueCopy.cellName(0)))
        #expect(text.contains(HintTechniqueCopy.houseName(.row(0))))
        #expect(text.contains(HintTechniqueCopy.houseName(.column(0))))
        // 지운 값(7, 그리고 열이 지운 1·2·…·9)과 남은 값 6, 지운 개수 8을 말한다.
        #expect(text.contains("7"))
        #expect(text.contains("6"))
        #expect(text.contains("8"))
        expectNoResidualSpecifier(text, "nakedSingle evidence")
    }

    /// Hidden Single 근거는 blocker를 **한 번만** 부르고 막힌 칸들을 열거한다.
    @Test func hiddenSingleEvidenceGroupsRepeatedBlockerOnce() {
        // R5C1(index 36)의 7이 1행의 두 칸(index 1, 2)을 동시에 막는 상황.
        let resolution = HintResolution.logical(
            HintStep(
                technique: .hiddenSingle,
                evidence: HintEngine.canonicalEvidence([
                    HintEvidence(index: 1, role: .pattern),
                    HintEvidence(index: 2, role: .pattern),
                    HintEvidence(index: 36, role: .blocks(value: 7, blockedIndex: 1)),
                    HintEvidence(index: 36, role: .blocks(value: 7, blockedIndex: 2)),
                ]),
                constrainingHouses: [.row(0)],
                eliminatingHouses: [],
                focusValues: [7],
                placements: [HintPlacement(index: 5, value: 7)],
                eliminations: []
            )
        )
        let text = HintTechniqueCopy.evidence(for: resolution)
        let blocker = HintTechniqueCopy.cellName(36)
        // blocker 칸 이름이 한 번만 등장한다(그룹핑 없으면 두 번 나온다).
        #expect(text.components(separatedBy: blocker).count - 1 == 1)
        // 막힌 두 칸, 성립 house, 결론 칸 이름이 모두 등장한다.
        #expect(text.contains(HintTechniqueCopy.cellName(1)))
        #expect(text.contains(HintTechniqueCopy.cellName(2)))
        #expect(text.contains(HintTechniqueCopy.houseName(.row(0))))
        #expect(text.contains(HintTechniqueCopy.cellName(5)))
        expectNoResidualSpecifier(text, "hiddenSingle evidence")
    }

    /// Pointing Pair는 제약 house(박스)와 제거 house(줄)를 **둘 다** 이름으로 부른다.
    @Test func pointingPairEvidenceNamesBothHouses() {
        let resolution = HintResolution.logical(
            HintStep(
                technique: .pointingPair,
                evidence: [0, 2].map { HintEvidence(index: $0, role: .pattern) },
                constrainingHouses: [.box(0)],
                eliminatingHouses: [.row(0)],
                focusValues: [3],
                placements: [],
                eliminations: [HintElimination(index: 4, values: [3], cellCandidates: [3, 6])]
            )
        )
        let text = HintTechniqueCopy.evidence(for: resolution)
        #expect(text.contains(HintTechniqueCopy.houseName(.box(0))))
        #expect(text.contains(HintTechniqueCopy.houseName(.row(0))))
        expectNoResidualSpecifier(text, "pointingPair evidence")
    }

    /// 정답 공개·불가 경로는 근거가 없다. 없는 근거를 지어내지 않는다.
    @Test func revealAndUnavailableHaveEmptyEvidenceCopy() {
        #expect(
            HintTechniqueCopy.evidence(for: .reveal(HintReveal(index: 20, value: 4))).isEmpty)
        #expect(HintTechniqueCopy.evidence(for: .unavailable).isEmpty)
    }

    // MARK: - House / 좌표 표기 (1-based, locale 무관 구조)

    /// house 이름은 번역마다 글자가 다르지만, 1-based 인덱스가 문자열에 들어가고 서로 구분되는
    /// 불변식은 locale과 무관하다. 리터럴 대신 그 구조를 단정한다.
    @Test func houseNameIsOneBasedAndDistinct() {
        #expect(HintTechniqueCopy.houseName(.row(0)).contains("1"))
        #expect(HintTechniqueCopy.houseName(.row(8)).contains("9"))
        #expect(HintTechniqueCopy.houseName(.column(4)).contains("5"))
        #expect(HintTechniqueCopy.houseName(.row(0)) != HintTechniqueCopy.houseName(.column(0)))
        let box = HintTechniqueCopy.houseName(.box(8))
        #expect(box.contains("7"))
        #expect(box.contains("9"))
        expectNoResidualSpecifier(box, "box houseName")
    }

    @Test func cellNameIsOneBased() {
        let topLeft = HintTechniqueCopy.cellName(0)
        #expect(topLeft.contains("1"))
        let bottomRight = HintTechniqueCopy.cellName(80)
        #expect(bottomRight.contains("9"))
        #expect(topLeft != bottomRight)
        expectNoResidualSpecifier(topLeft, "cellName")
    }

    // MARK: - 픽스처

    /// 기법별 최소 근거 픽스처. 문안 조립에 필요한 필드만 채운다.
    private static func evidenceFixture(for technique: SolveTechnique) -> HintStep {
        switch technique {
        case .nakedSingle:
            return HintStep(
                technique: technique,
                evidence: [HintEvidence(index: 9, role: .blocks(value: 8, blockedIndex: 0))],
                constrainingHouses: [],
                eliminatingHouses: [],
                focusValues: [6],
                placements: [HintPlacement(index: 0, value: 6)],
                eliminations: []
            )
        case .hiddenSingle:
            return HintStep(
                technique: technique,
                evidence: [
                    HintEvidence(index: 1, role: .pattern),
                    HintEvidence(index: 36, role: .blocks(value: 7, blockedIndex: 1)),
                ],
                constrainingHouses: [.row(0)],
                eliminatingHouses: [],
                focusValues: [7],
                placements: [HintPlacement(index: 5, value: 7)],
                eliminations: []
            )
        case .nakedPair, .hiddenPair:
            return HintStep(
                technique: technique,
                evidence: [0, 1].map { HintEvidence(index: $0, role: .pattern) },
                constrainingHouses: [.row(0)],
                eliminatingHouses: [.row(0)],
                focusValues: [3, 5],
                placements: [],
                eliminations: [HintElimination(index: 2, values: [3], cellCandidates: [3, 5])]
            )
        case .pointingPair:
            return HintStep(
                technique: technique,
                evidence: [0, 2].map { HintEvidence(index: $0, role: .pattern) },
                constrainingHouses: [.box(0)],
                eliminatingHouses: [.row(0)],
                focusValues: [3],
                placements: [],
                eliminations: [HintElimination(index: 4, values: [3], cellCandidates: [3, 6])]
            )
        case .boxLineReduction:
            return HintStep(
                technique: technique,
                evidence: [0, 1].map { HintEvidence(index: $0, role: .pattern) },
                constrainingHouses: [.row(0)],
                eliminatingHouses: [.box(0)],
                focusValues: [3],
                placements: [],
                eliminations: [HintElimination(index: 10, values: [3], cellCandidates: [3, 6])]
            )
        case .xWing:
            return HintStep(
                technique: technique,
                evidence: [0, 2, 18, 20].map { HintEvidence(index: $0, role: .pattern) },
                constrainingHouses: [.row(0), .row(2)],
                eliminatingHouses: [.column(0), .column(2)],
                focusValues: [4],
                placements: [],
                eliminations: [HintElimination(index: 36, values: [4], cellCandidates: [4, 9])]
            )
        case .swordfish:
            return HintStep(
                technique: technique,
                evidence: [0, 2, 4, 18, 20, 22, 36, 38, 40]
                    .map { HintEvidence(index: $0, role: .pattern) },
                constrainingHouses: [.row(0), .row(2), .row(4)],
                eliminatingHouses: [.column(0), .column(2), .column(4)],
                focusValues: [7],
                placements: [],
                eliminations: [HintElimination(index: 54, values: [7], cellCandidates: [7, 2])]
            )
        }
    }
}
