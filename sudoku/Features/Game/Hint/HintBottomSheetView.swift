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
// - 문안 조립은 HintTechniqueCopy 순수 함수에 위임한다. 언어는 상위(GameView)가
//   AppSettings.language에서 주입한다.

import SwiftUI

// MARK: - HintBottomSheetView

struct HintBottomSheetView: View {

    /// 이번 힌트의 결정 결과(표시용). 논리 기법인지 정답 공개인지에 따라 문안이 갈린다.
    let resolution: HintResolution

    /// 현재 페이지(표시용). 전이는 onNext/onBack 콜백으로 상위가 결정한다.
    let page: HintPage

    /// 표시 언어. 10단계에서 리소스 체계로 바뀌어도 이 주입 경계는 유지된다.
    let language: AppSettings.Language

    /// 적용 가능 여부(표시용). false면 "적용" 버튼을 비활성화하고 안내를 띄운다.
    /// 후보 제거 기법인데 플레이어가 지울 메모를 적어두지 않은 경우가 여기 해당한다.
    var canApply: Bool = true

    var onNext: () -> Void = {}
    var onBack: () -> Void = {}
    var onApply: () -> Void = {}
    var onDismiss: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header

            switch page {
            case .principle:
                Text(principle)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("hint_principle")
                Spacer(minLength: 0)
                principleActions
            case .conclusion:
                VStack(alignment: .leading, spacing: 8) {
                    Text(HintTechniqueCopy.conclusion(for: resolution, language: language))
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("hint_conclusion")
                    Text(canApply
                         ? HintTechniqueCopy.applyDescription(for: resolution, language: language)
                         : HintTechniqueCopy.applyUnavailableNote(language: language))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                conclusionActions
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("hint_sheet")
    }

    // MARK: - 구성 요소

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.headline)
                .accessibilityIdentifier("hint_title")
            Spacer(minLength: 8)
            Button(action: onDismiss) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(HintTechniqueCopy.closeAction(language: language))
            .accessibilityIdentifier("hint_dismiss")
        }
    }

    private var principleActions: some View {
        Button(action: onNext) {
            Text(HintTechniqueCopy.nextAction(language: language))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("hint_next")
    }

    private var conclusionActions: some View {
        HStack(spacing: 12) {
            Button(action: onBack) {
                Text(HintTechniqueCopy.backAction(language: language))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("hint_back")

            Button(action: onApply) {
                Text(HintTechniqueCopy.applyAction(language: language))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canApply)
            .accessibilityIdentifier("hint_apply")
        }
    }

    // MARK: - 문안

    private var title: String {
        switch resolution {
        case .logical(let step):
            return HintTechniqueCopy.title(for: step.technique, language: language)
        case .reveal, .unavailable:
            return HintTechniqueCopy.revealTitle(language: language)
        }
    }

    private var principle: String {
        switch resolution {
        case .logical(let step):
            return HintTechniqueCopy.principle(for: step.technique, language: language)
        case .reveal, .unavailable:
            return HintTechniqueCopy.revealPrinciple(language: language)
        }
    }
}

// MARK: - Preview

#Preview("1페이지 / 논리 기법") {
    HintBottomSheetView(
        resolution: .logical(
            HintStep(
                technique: .hiddenSingle,
                evidenceIndices: [40],
                focusValues: [7],
                placements: [HintPlacement(index: 40, value: 7)],
                eliminations: []
            )
        ),
        page: .principle,
        language: .korean
    )
}

#Preview("2페이지 / 후보 제거 + 적용 불가") {
    HintBottomSheetView(
        resolution: .logical(
            HintStep(
                technique: .nakedPair,
                evidenceIndices: [0, 1],
                focusValues: [3, 5],
                placements: [],
                eliminations: [
                    HintElimination(index: 2, values: [3]),
                    HintElimination(index: 4, values: [3, 5])
                ]
            )
        ),
        page: .conclusion,
        language: .korean,
        canApply: false
    )
}

#Preview("2페이지 / 정답 공개") {
    HintBottomSheetView(
        resolution: .reveal(HintReveal(index: 20, value: 4)),
        page: .conclusion,
        language: .english
    )
}
