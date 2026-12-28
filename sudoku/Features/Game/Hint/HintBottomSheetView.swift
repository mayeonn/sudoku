// HintBottomSheetView.swift
// sudoku
//
// 힌트 바텀 시트. REQUIREMENTS 05절의 2단계 페이지 구성을 그대로 따른다.
// - 1페이지: 기법 이름 + 원리 설명 + "다음"
// - 2페이지: 정답 설명 + "적용"(자동 입력) / "이전"
//
// 설계 경계(3단계 UI 컴포넌트 관례와 동일):
// - 표시에 필요한 값만 주입받고 동작은 콜백으로 상위에 올린다.
// - 힌트 소모/적용/페이지 전이 규칙은 GameViewModel이 소유한다.
//   이 뷰는 page를 값으로 받아 그리기만 하며 스스로 페이지 상태를 갖지 않는다.
// - 문안 조립은 HintTechniqueCopy 순수 함수에 위임한다. 언어는 iOS가 소유하므로(10-4 (C))
//   주입하지 않는다 — HintTechniqueCopy의 String(localized:)가 번들 locale을 따른다.

import SwiftUI

// MARK: - HintBottomSheetView

struct HintBottomSheetView: View {

    /// 이번 힌트의 결정 결과(표시용). 논리 기법인지 정답 공개인지에 따라 문안이 갈린다.
    let resolution: HintResolution

    /// 현재 페이지(표시용). 전이는 onNext/onBack 콜백으로 상위가 결정한다.
    let page: HintPage

    /// 적용 가능 여부(표시용). false면 "적용" 버튼을 비활성화하고 안내를 띄운다.
    /// 현재는 공개하거나 적용할 논리 단계가 없는 unavailable 결과가 여기 해당한다.
    var canApply: Bool = true

    /// "이전"을 그릴지(표시용). 전이 규칙은 `HintPage`가 소유하고 상위가 값으로 넘긴다.
    var canGoBack: Bool = false

    var onNext: () -> Void = {}
    var onBack: () -> Void = {}
    var onApply: () -> Void = {}
    var onDismiss: () -> Void = {}

    /// 문안 크기(표시용). 시트 내부는 iPad에서도 compact 폭으로 보고되므로, 화면 폭 등급은
    /// 시트를 띄우는 상위가 판단해 넘긴다.
    var typography: HintTypography = .compact

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            // 가변 길이 문안만 스크롤한다. 버튼 행은 고정 — 스크롤 안에 넣으면 근거 페이지의
            // 긴 문장에서 "적용"이 화면 밖으로 밀린다. 기존 `Spacer(minLength: 0)`는
            // ScrollView가 그 역할을 대신하므로 삭제했다(둘을 함께 두면 남은 여백을 다툰다).
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    bodyText
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            actions
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("hint_sheet")
    }

    // MARK: - 페이지 본문

    @ViewBuilder
    private var bodyText: some View {
        switch page {
        case .principle:
            Text(principle)
                .font(typography.body)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("hint_principle")
        case .evidence:
            Text(HintTechniqueCopy.evidence(for: resolution))
                .font(typography.body)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("hint_evidence")
        case .conclusion:
            Text(HintTechniqueCopy.conclusion(for: resolution))
                .font(typography.body)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("hint_conclusion")
            Text(
                canApply
                    ? HintTechniqueCopy.applyDescription(for: resolution)
                    : HintTechniqueCopy.applyUnavailableNote()
            )
            .font(typography.note)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 버튼 집합은 `page`만의 함수다. 마지막 페이지에서만 "적용"이 나오고,
    /// 첫 페이지가 아니면 "이전"이 붙는다. `hasEvidence`를 이 뷰가 알 필요가 없다.
    @ViewBuilder
    private var actions: some View {
        HStack(spacing: 12) {
            if canGoBack {
                Button(action: onBack) {
                    Text(HintTechniqueCopy.backAction())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("hint_back")
            }
            if page == .conclusion {
                Button(action: onApply) {
                    Text(HintTechniqueCopy.applyAction())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canApply)
                .accessibilityIdentifier("hint_apply")
            } else {
                Button(action: onNext) {
                    Text(HintTechniqueCopy.nextAction())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("hint_next")
            }
        }
        .controlSize(typography.controlSize)
    }

    // MARK: - 구성 요소

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(typography.title)
                .accessibilityIdentifier("hint_title")
            Spacer(minLength: 8)
            Button(action: onDismiss) {
                Image(systemName: "xmark.circle.fill")
                    .font(typography.dismissIcon)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            // accessibilityLabel을 붙이지 않는다. 접근성/VoiceOver는 3단계에서 "범위에서 제외"로
            // 확정된 항목이다(`IMPLEMENTATION_PLAN.md` 3단계). 5단계에서 이 한 줄이 그 결정과
            // 어긋난 채 들어와 있었다. 아래 식별자는 UI 테스트용이며 접근성 기능이 아니다.
            .accessibilityIdentifier("hint_dismiss")
        }
    }

    // MARK: - 문안

    private var title: String {
        switch resolution {
        case .logical(let step):
            return HintTechniqueCopy.title(for: step.technique)
        case .reveal, .unavailable:
            return HintTechniqueCopy.revealTitle()
        }
    }

    private var principle: String {
        switch resolution {
        case .logical(let step):
            return HintTechniqueCopy.principle(for: step.technique)
        case .reveal, .unavailable:
            return HintTechniqueCopy.revealPrinciple()
        }
    }
}

// MARK: - Typography

/// 폭 등급별 힌트 문안 크기. compact는 기존 iPhone 시트 크기 그대로이고, regular(iPad)는 큰 화면에서
/// 작아 보이지 않도록 제목·보조 문구·버튼을 키운다. 시스템 텍스트 스타일이라 Dynamic Type 비율은 유지된다.
struct HintTypography {
    let title: Font
    let body: Font
    let note: Font
    let dismissIcon: Font
    let controlSize: ControlSize

    static let compact = HintTypography(
        title: .headline, body: .body, note: .footnote, dismissIcon: .title3, controlSize: .regular
    )
    static let regular = HintTypography(
        title: .title3.weight(.semibold), body: .body, note: .callout, dismissIcon: .title2, controlSize: .large
    )
}

// MARK: - Preview

#Preview("1페이지 / 원리") {
    HintBottomSheetView(
        resolution: .logical(
            HintStep(
                technique: .hiddenSingle,
                evidence: [HintEvidence(index: 40, role: .pattern)],
                constrainingHouses: [.row(4)],
                eliminatingHouses: [],
                focusValues: [7],
                placements: [HintPlacement(index: 40, value: 7)],
                eliminations: []
            )
        ),
        page: .principle
    )
}

#Preview("2페이지 / 근거 (Naked Single)") {
    // 브리프 관측 사례 1: R1C1 = 6. 1열이 8·4·2·1·3·9·5를, 1행이 7을 지운다.
    HintBottomSheetView(
        resolution: .logical(
            HintStep(
                technique: .nakedSingle,
                evidence: HintEngine.canonicalEvidence([
                    HintEvidence(index: 45, role: .blocks(value: 1, blockedIndex: 0)),
                    HintEvidence(index: 27, role: .blocks(value: 2, blockedIndex: 0)),
                    HintEvidence(index: 54, role: .blocks(value: 3, blockedIndex: 0)),
                    HintEvidence(index: 18, role: .blocks(value: 4, blockedIndex: 0)),
                    HintEvidence(index: 72, role: .blocks(value: 5, blockedIndex: 0)),
                    HintEvidence(index: 6, role: .blocks(value: 7, blockedIndex: 0)),
                    HintEvidence(index: 9, role: .blocks(value: 8, blockedIndex: 0)),
                    HintEvidence(index: 63, role: .blocks(value: 9, blockedIndex: 0)),
                ]),
                constrainingHouses: [],
                eliminatingHouses: [],
                focusValues: [6],
                placements: [HintPlacement(index: 0, value: 6)],
                eliminations: []
            )
        ),
        page: .evidence,
        canGoBack: true
    )
}

#Preview("3페이지 / 후보 제거 + 적용 불가") {
    HintBottomSheetView(
        resolution: .logical(
            HintStep(
                technique: .nakedPair,
                evidence: [
                    HintEvidence(index: 0, role: .pattern),
                    HintEvidence(index: 1, role: .pattern),
                ],
                constrainingHouses: [.row(0)],
                eliminatingHouses: [.row(0)],
                focusValues: [3, 5],
                placements: [],
                eliminations: [
                    HintElimination(index: 2, values: [3], cellCandidates: [3, 7]),
                    HintElimination(index: 4, values: [3, 5], cellCandidates: [3, 5, 8]),
                ]
            )
        ),
        page: .conclusion,
        canApply: false,
        canGoBack: true
    )
}

#Preview("2페이지 / 정답 공개 (근거 없음)") {
    HintBottomSheetView(
        resolution: .reveal(HintReveal(index: 20, value: 4)),
        page: .conclusion,
        canGoBack: true
    )
}
