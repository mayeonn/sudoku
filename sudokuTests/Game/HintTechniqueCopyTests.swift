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
                #expect(!title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        "title 누락: \(technique) / \(language)")
                #expect(!principle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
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
                HintTechniqueCopy.closeAction(language: language)
            ]
            for string in strings {
                #expect(!string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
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
                evidenceIndices: [40],
                focusValues: [7],
                placements: [HintPlacement(index: 40, value: 7)],
                eliminations: []
            )
        )
        for language in AppSettings.Language.allCases {
            let text = HintTechniqueCopy.conclusion(for: resolution, language: language)
            #expect(text.contains(HintTechniqueCopy.cellName(40, language: language)))
            #expect(text.contains("7"))
            #expect(HintTechniqueCopy.applyDescription(for: resolution, language: language)
                .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
        }
    }

    @Test func eliminationConclusionMentionsRemovedValuesAndSummarizesExtraCells() {
        let resolution = HintResolution.logical(
            HintStep(
                technique: .xWing,
                evidenceIndices: [0, 1, 2, 3],
                focusValues: [4],
                placements: [],
                eliminations: [
                    HintElimination(index: 10, values: [4]),
                    HintElimination(index: 20, values: [4]),
                    HintElimination(index: 30, values: [4]),
                    HintElimination(index: 40, values: [4])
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
                evidenceIndices: [0, 4],
                focusValues: [3, 5],
                placements: [],
                eliminations: [
                    HintElimination(index: 2, values: [3]),
                    HintElimination(index: 6, values: [5])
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

    // MARK: - 좌표 표기

    @Test func cellNameIsOneBased() {
        #expect(HintTechniqueCopy.cellName(0, language: .korean) == "1행 1열")
        #expect(HintTechniqueCopy.cellName(0, language: .english) == "R1C1")
        #expect(HintTechniqueCopy.cellName(80, language: .korean) == "9행 9열")
        #expect(HintTechniqueCopy.cellName(80, language: .english) == "R9C9")
    }
}
