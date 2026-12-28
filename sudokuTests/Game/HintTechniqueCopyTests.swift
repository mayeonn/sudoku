// HintTechniqueCopyTests.swift
// sudokuTests
//
// 힌트 문안의 **누락**을 막는 전수 테스트.
//
// 이 테스트가 검증하지 않는 것: 문안의 내용 정확성(기법 설명이 스도쿠 이론에 맞는지).
// 그건 사람이 읽어야 하므로 사용자 검토 항목으로 남긴다.
// 여기서는 SolveTechnique 8종 × Language 전 언어에 대해 문안이 존재하고 비어 있지 않은지,
// 그리고 좌표·숫자 조립이 실제로 문장에 들어가는지만 단정한다.

import Foundation
import Testing

@testable import sudoku

@MainActor
struct HintTechniqueCopyTests {

    // MARK: - 기법 × 언어 전수

    @Test func everyTechniqueHasNonEmptyTitleAndPrincipleInEveryLanguage() {
        for language in AppSettings.Language.allCases {
            for technique in SolveTechnique.allCases {
                let title = HintTechniqueCopy.title(for: technique, language: language)
                let principle = HintTechniqueCopy.principle(for: technique, language: language)
                #expect(
                    !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "title 누락: \(technique) / \(language)")
                #expect(
                    !principle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "principle 누락: \(technique) / \(language)")
            }
        }
    }

    /// 기법 이름이 서로 구분되지 않으면 시트 제목이 잘못된 기법을 가리킬 수 있다.
    @Test func techniqueTitlesAreDistinctWithinEachLanguage() {
        for language in AppSettings.Language.allCases {
            let titles = SolveTechnique.allCases.map {
                HintTechniqueCopy.title(for: $0, language: language)
            }
            #expect(Set(titles).count == SolveTechnique.allCases.count, "중복 title: \(language)")
        }
    }

    // MARK: - fallback / 버튼 문안

    @Test func fallbackAndButtonCopyIsPresentInEveryLanguage() {
        for language in AppSettings.Language.allCases {
            let strings = [
                HintTechniqueCopy.revealTitle(language: language),
                HintTechniqueCopy.revealPrinciple(language: language),
                HintTechniqueCopy.applyUnavailableNote(language: language),
                HintTechniqueCopy.nextAction(language: language),
                HintTechniqueCopy.backAction(language: language),
                HintTechniqueCopy.applyAction(language: language),
                // closeAction은 삭제했다. 닫기 버튼은 xmark 아이콘이고 텍스트를 표시하지 않으며,
                // 유일한 소비자였던 accessibilityLabel이 범위 제외 결정에 따라 제거됐다.
            ]
            for string in strings {
                #expect(
                    !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "빈 문안: \(language)")
            }
        }
    }

    // 논리 단계를 제시할 수 없는 이유(오답 존재 / 추측 필요)를 구분해 말하면 즉시 오답 모드가
    // 꺼진 플레이어에게 오답 존재가 간접 노출된다. 이 불변식은 함수 시그니처가 보장한다 —
    // `revealPrinciple(language:)`는 언어만 받고 상황을 구분하는 입력을 아예 받지 않으므로
    // 두 상황에서 다른 문안이 나올 수 없다. 런타임 테스트를 추가하면 자기 자신을 비교하는
    // 항진 명제가 되므로 두지 않는다.

    // MARK: - 결론 조립

    @Test func placementConclusionMentionsCellAndValueInEveryLanguage() {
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
        for language in AppSettings.Language.allCases {
            let text = HintTechniqueCopy.conclusion(for: resolution, language: language)
            #expect(text.contains(HintTechniqueCopy.cellName(40, language: language)))
            #expect(text.contains("7"))
            #expect(
                HintTechniqueCopy.applyDescription(for: resolution, language: language)
                    .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
        }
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
                    HintElimination(index: 10, values: [4]),
                    HintElimination(index: 20, values: [4]),
                    HintElimination(index: 30, values: [4]),
                    HintElimination(index: 40, values: [4]),
                ]
            )
        )
        for language in AppSettings.Language.allCases {
            let text = HintTechniqueCopy.conclusion(for: resolution, language: language)
            #expect(text.contains("4"))
            // 앞 3칸만 이름으로 적고 나머지는 개수로 요약한다.
            #expect(text.contains(HintTechniqueCopy.cellName(10, language: language)))
            #expect(!text.contains(HintTechniqueCopy.cellName(40, language: language)))
            // 후보 제거 기법의 "적용" 안내는 값 채우기 안내와 달라야 한다.
            let elimination = HintTechniqueCopy.applyDescription(for: resolution, language: language)
            let placement = HintTechniqueCopy.applyDescription(
                for: .reveal(HintReveal(index: 1, value: 2)),
                language: language
            )
            #expect(elimination != placement)
        }
    }

    /// 칸마다 지워지는 값이 다른 기법(nakedPair/hiddenPair는 칸별로 다른 값 목록을 만든다)에서
    /// 제거값을 합집합으로 적으면 각 칸이 실제로 잃는 후보를 과대 표시한다.
    /// 위 동질 케이스(4칸 모두 `[4]`)는 그 결함을 잡지 못하므로 이질 케이스를 따로 고정한다.
    @Test func heterogeneousEliminationConclusionListsEachCellsOwnValues() {
        let resolution = HintResolution.logical(
            HintStep(
                technique: .nakedPair,
                evidence: [0, 4].map { HintEvidence(index: $0, role: .pattern) },
                constrainingHouses: [.row(0)],
                eliminatingHouses: [.row(0)],
                focusValues: [3, 5],
                placements: [],
                eliminations: [
                    HintElimination(index: 2, values: [3]),
                    HintElimination(index: 6, values: [5]),
                ]
            )
        )

        let korean = HintTechniqueCopy.conclusion(for: resolution, language: .korean)
        let koreanCellA = HintTechniqueCopy.cellName(2, language: .korean)
        let koreanCellB = HintTechniqueCopy.cellName(6, language: .korean)
        #expect(korean.contains("\(koreanCellA)에서 3"))
        #expect(korean.contains("\(koreanCellB)에서 5"))
        // 합집합 표기라면 두 절 모두 "3, 5"가 된다.
        #expect(!korean.contains("\(koreanCellA)에서 3, 5"))
        #expect(!korean.contains("\(koreanCellB)에서 3, 5"))

        let english = HintTechniqueCopy.conclusion(for: resolution, language: .english)
        let englishCellA = HintTechniqueCopy.cellName(2, language: .english)
        let englishCellB = HintTechniqueCopy.cellName(6, language: .english)
        #expect(english.contains("3 from \(englishCellA)"))
        #expect(english.contains("5 from \(englishCellB)"))
        #expect(!english.contains("3, 5 from"))
    }

    @Test func revealConclusionMentionsCellAndValue() {
        let resolution = HintResolution.reveal(HintReveal(index: 20, value: 4))
        for language in AppSettings.Language.allCases {
            let text = HintTechniqueCopy.conclusion(for: resolution, language: language)
            #expect(text.contains(HintTechniqueCopy.cellName(20, language: language)))
            #expect(text.contains("4"))
        }
    }

    /// unavailable은 시트를 열지 않으므로 표시할 결론이 없다.
    @Test func unavailableHasEmptyConclusion() {
        for language in AppSettings.Language.allCases {
            #expect(HintTechniqueCopy.conclusion(for: .unavailable, language: language).isEmpty)
        }
    }

    // MARK: - 근거 문안 (5-1단계)

    /// 8기법 × 2언어 모두 근거 문안이 비어 있지 않다.
    /// `SolveTechnique.allCases` 기반이므로 기법이 추가되면 이 테스트가 문안 누락을 잡는다.
    @Test func everyTechniqueHasNonEmptyEvidenceCopyInEveryLanguage() {
        for technique in SolveTechnique.allCases {
            let resolution = HintResolution.logical(Self.evidenceFixture(for: technique))
            for language in AppSettings.Language.allCases {
                let text = HintTechniqueCopy.evidence(for: resolution, language: language)
                #expect(
                    !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "\(technique) / \(language) 근거 문안이 비어 있다"
                )
            }
        }
    }

    /// Naked Single 근거는 지운 값들을 대상 칸과의 관계(행/열/박스)로 묶어 부른다.
    /// 브리프 관측 사례 1(R1C1 = 6, 1열이 8·4·2·1·3·9·5, 1행이 7)을 그대로 쓴다.
    @Test func nakedSingleEvidenceNamesHousesAndErasedValues() {
        // 값 7은 같은 행(R1C7 = index 6), 나머지는 같은 열.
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

        let korean = HintTechniqueCopy.evidence(for: resolution, language: .korean)
        // 두 unit을 이름으로 부르고, 각 unit이 지운 값만 그 절에 적는다.
        #expect(korean.contains("1행에 이미 7"))
        #expect(korean.contains("1열에 이미 1, 2, 3, 4, 5, 8, 9"))
        // 대상 칸과 남은 후보, 지운 개수를 함께 말한다.
        #expect(korean.contains("1행 1열"))
        #expect(korean.contains("8개"))
        #expect(korean.contains("6"))

        let english = HintTechniqueCopy.evidence(for: resolution, language: .english)
        #expect(english.contains("row 1 already has 7"))
        #expect(english.contains("column 1 already has 1, 2, 3, 4, 5, 8, 9"))
        #expect(english.contains("R1C1"))
    }

    /// Hidden Single 근거는 blocker를 **한 번만** 부르고 막힌 칸들을 열거한다.
    /// blocker 하나가 여러 칸을 막는 경우가 흔해서(같은 열의 값 하나가 대상 행의 여러 칸을 막는다)
    /// 그룹핑 없이는 같은 문구가 반복된다.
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

        let korean = HintTechniqueCopy.evidence(for: resolution, language: .korean)
        let blocker = HintTechniqueCopy.cellName(36, language: .korean)
        // blocker 문구가 한 번만 등장한다.
        #expect(korean.components(separatedBy: "\(blocker)의 7").count - 1 == 1)
        // 막힌 두 칸이 모두 열거된다.
        #expect(korean.contains(HintTechniqueCopy.cellName(1, language: .korean)))
        #expect(korean.contains(HintTechniqueCopy.cellName(2, language: .korean)))
        // 성립 house와 결론 칸을 이름으로 부른다.
        #expect(korean.contains("1행"))
        #expect(korean.contains(HintTechniqueCopy.cellName(5, language: .korean)))
    }

    /// Pointing Pair는 제약 house(박스)와 제거 house(줄)를 **둘 다** 이름으로 부른다.
    /// 한 배열만 싣고 나머지를 기하로 유도하는 설계를 배제한 근거를 문안 쪽에서 고정한다.
    @Test func pointingPairEvidenceNamesBothHouses() {
        let resolution = HintResolution.logical(
            HintStep(
                technique: .pointingPair,
                evidence: [0, 2].map { HintEvidence(index: $0, role: .pattern) },
                constrainingHouses: [.box(0)],
                eliminatingHouses: [.row(0)],
                focusValues: [3],
                placements: [],
                eliminations: [HintElimination(index: 4, values: [3])]
            )
        )
        for language in AppSettings.Language.allCases {
            let text = HintTechniqueCopy.evidence(for: resolution, language: language)
            #expect(text.contains(HintTechniqueCopy.houseName(.box(0), language: language)))
            #expect(text.contains(HintTechniqueCopy.houseName(.row(0), language: language)))
        }
    }

    /// 정답 공개·불가 경로는 근거가 없다. 없는 근거를 지어내지 않는다.
    @Test func revealAndUnavailableHaveEmptyEvidenceCopy() {
        for language in AppSettings.Language.allCases {
            #expect(
                HintTechniqueCopy.evidence(
                    for: .reveal(HintReveal(index: 20, value: 4)), language: language
                ).isEmpty)
            #expect(HintTechniqueCopy.evidence(for: .unavailable, language: language).isEmpty)
        }
    }

    // MARK: - House 표기

    @Test func houseNameIsOneBased() {
        #expect(HintTechniqueCopy.houseName(.row(0), language: .korean) == "1행")
        #expect(HintTechniqueCopy.houseName(.row(8), language: .english) == "row 9")
        #expect(HintTechniqueCopy.houseName(.column(4), language: .korean) == "5열")
        #expect(HintTechniqueCopy.houseName(.column(4), language: .english) == "column 5")
        #expect(HintTechniqueCopy.houseName(.box(0), language: .korean) == "1~3행 × 1~3열 박스")
        #expect(HintTechniqueCopy.houseName(.box(4), language: .korean) == "4~6행 × 4~6열 박스")
        #expect(
            HintTechniqueCopy.houseName(.box(8), language: .english)
                == "the box at rows 7-9, columns 7-9")
    }

    // MARK: - 좌표 표기

    @Test func cellNameIsOneBased() {
        #expect(HintTechniqueCopy.cellName(0, language: .korean) == "1행 1열")
        #expect(HintTechniqueCopy.cellName(0, language: .english) == "R1C1")
        #expect(HintTechniqueCopy.cellName(80, language: .korean) == "9행 9열")
        #expect(HintTechniqueCopy.cellName(80, language: .english) == "R9C9")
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
                eliminations: [HintElimination(index: 2, values: [3])]
            )
        case .pointingPair:
            return HintStep(
                technique: technique,
                evidence: [0, 2].map { HintEvidence(index: $0, role: .pattern) },
                constrainingHouses: [.box(0)],
                eliminatingHouses: [.row(0)],
                focusValues: [3],
                placements: [],
                eliminations: [HintElimination(index: 4, values: [3])]
            )
        case .boxLineReduction:
            return HintStep(
                technique: technique,
                evidence: [0, 1].map { HintEvidence(index: $0, role: .pattern) },
                constrainingHouses: [.row(0)],
                eliminatingHouses: [.box(0)],
                focusValues: [3],
                placements: [],
                eliminations: [HintElimination(index: 10, values: [3])]
            )
        case .xWing:
            return HintStep(
                technique: technique,
                evidence: [0, 2, 18, 20].map { HintEvidence(index: $0, role: .pattern) },
                constrainingHouses: [.row(0), .row(2)],
                eliminatingHouses: [.column(0), .column(2)],
                focusValues: [4],
                placements: [],
                eliminations: [HintElimination(index: 36, values: [4])]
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
                eliminations: [HintElimination(index: 54, values: [7])]
            )
        }
    }
}
