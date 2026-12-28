// HintPageTests.swift
// sudokuTests
//
// 힌트 시트 페이지 전이 규칙. 5-1단계에서 근거 페이지가 추가되어 3단계가 되었고,
// 전이 규칙의 소유가 `GameViewModel`의 두 콜백에서 `HintPage`로 옮겨졌다.
// 이 파일은 ViewModel 없이 규칙만 단독으로 고정한다.

import Testing

@testable import sudoku

struct HintPageTests {

    // MARK: - 근거가 있는 경우: 3페이지

    @Test func transitionsWalkAllThreePagesWhenEvidenceExists() {
        #expect(HintPage.principle.next(hasEvidence: true) == .evidence)
        #expect(HintPage.evidence.next(hasEvidence: true) == .conclusion)
        #expect(HintPage.conclusion.next(hasEvidence: true) == nil)

        #expect(HintPage.conclusion.previous(hasEvidence: true) == .evidence)
        #expect(HintPage.evidence.previous(hasEvidence: true) == .principle)
        #expect(HintPage.principle.previous(hasEvidence: true) == nil)
    }

    // MARK: - 근거가 없는 경우: 2페이지 (정답 공개 경로)

    /// 정답 공개에는 기법 근거가 없다. 근거 페이지를 건너뛰되 **양방향으로** 건너뛰어야 한다 —
    /// `previous`가 `.evidence`를 돌려주면 존재하지 않는 페이지로 되돌아간다.
    @Test func evidencePageIsSkippedInBothDirectionsWhenAbsent() {
        #expect(HintPage.principle.next(hasEvidence: false) == .conclusion)
        #expect(HintPage.conclusion.previous(hasEvidence: false) == .principle)
        #expect(HintPage.conclusion.next(hasEvidence: false) == nil)
        #expect(HintPage.principle.previous(hasEvidence: false) == nil)
    }

    // MARK: - 왕복 불변식

    /// 전이가 양 끝에서 고정점을 갖고, 왕복이 제자리로 돌아온다.
    /// 페이지가 더 늘어날 때 이 불변식이 먼저 깨진다.
    @Test func transitionsRoundTripForEveryReachablePage() {
        for hasEvidence in [true, false] {
            for page in HintPage.allCases {
                // 근거가 없으면 .evidence는 도달 불가능한 페이지다.
                if !hasEvidence, page == .evidence { continue }
                if let next = page.next(hasEvidence: hasEvidence) {
                    #expect(next.previous(hasEvidence: hasEvidence) == page)
                }
                if let previous = page.previous(hasEvidence: hasEvidence) {
                    #expect(previous.next(hasEvidence: hasEvidence) == page)
                }
            }
        }
    }

    /// 첫 페이지에서 next를 반복하면 반드시 결론에 도달하고 거기서 멈춘다(무한 전이 없음).
    @Test func repeatedNextTerminatesAtConclusion() {
        for hasEvidence in [true, false] {
            var page = HintPage.principle
            var steps = 0
            while let next = page.next(hasEvidence: hasEvidence) {
                page = next
                steps += 1
                #expect(steps <= HintPage.allCases.count)
            }
            #expect(page == .conclusion)
            #expect(steps == (hasEvidence ? 2 : 1))
        }
    }
}
