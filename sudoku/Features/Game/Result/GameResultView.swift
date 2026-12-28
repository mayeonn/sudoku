import SwiftUI

struct GameResultView: View {
    let result: GameResultPresentation
    let persistenceErrorMessage: String?
    let onExit: () -> Void
    let onStartNewGame: () -> Void

    /// 상위 성취 히어로의 등장 연출 상태. 화면에 결과가 나타난 뒤 한 번 재생한다.
    @State private var celebrationAppeared = false
    /// 상위 성취 컨페티 재생 트리거. 등장 시 한 번 켜진다.
    @State private var celebrate = false
    /// 부가 성취 pill의 등장 연출 상태. 완료 결과가 나타나면 한 번 재생한다.
    @State private var perksAppeared = false
    /// 컨페티가 터져 나갈 원점. 히어로 아이콘의 화면상 중심을 측정해 채운다(측정 전 nil).
    @State private var celebrationCenter: CGPoint?
    /// "동작 줄이기"가 켜져 있으면 큰 모션(컨페티)을 생략한다.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 큰 글자에서는 결과 지표를 한 열로 바꿔 값과 레이블이 잘리지 않게 한다.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// 히어로 중심 좌표를 공유하기 위한 좌표 공간 이름. 오버레이와 아이콘이 같은 기준을 쓴다.
    private static let celebrationSpace = "game_result_celebration"

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // 상단:하단 여백을 1:2로 둬 콘텐츠를 화면 중앙보다 살짝 위에 둔다(하단 Spacer 2개).
                Spacer(minLength: 20)

                outcomeHeader

                if case .completed(let finalScore) = result.outcome {
                    completedResultCard(finalScore: finalScore)
                } else {
                    failedResultCard
                }

                if let persistenceErrorMessage {
                    Text(persistenceErrorMessage)
                        .font(.footnote)
                        .foregroundStyle(AppPalette.errorText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("game_result_save_error")
                }

                // 버튼을 하단 고정 바로 떼어 두면 세로 여백이 큰 화면에서 콘텐츠와 뚝 떨어져
                // 분리돼 보인다. 콘텐츠 흐름 안에 두어 결과 묶음과 함께 중앙에 모이게 한다.
                resultActions
                    .padding(.top, 8)

                Spacer(minLength: 20)
                Spacer(minLength: 20)
            }
            .padding(.horizontal, 24)
            .readableContentWidth()
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical, alignment: .center)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(AppPalette.background.ignoresSafeArea())
        // 신기록 축하 오버레이. 보드 상호작용을 막지 않도록 표현 전용으로 얹는다.
        // 컨페티는 큰 모션이라 "동작 줄이기"에서 생략하고, 이모지는 컴포넌트가 스스로 펄스를
        // 끄고 정적으로 표시하므로 가드 밖에 둔다.
        .overlay {
            if result.celebration != nil {
                ZStack {
                    if !reduceMotion {
                        ConfettiView(trigger: celebrate, origin: celebrationCenter)
                    }
                    CelebrationEmojisView(trigger: celebrate)
                }
            }
        }
        .coordinateSpace(name: Self.celebrationSpace)
        .toolbar(.hidden, for: .navigationBar)
        .accessibilityIdentifier("game_result")
        .onAppear {
            // 결과 화면이 뜬 뒤 한 프레임에서 상태를 바꿔 등장 연출이 애니메이션으로 재생되게 한다.
            if result.celebration != nil {
                celebrationAppeared = true
                celebrate = true
            }
            if case .completed = result.outcome {
                perksAppeared = true
            }
        }
    }

    private var outcomeHeader: some View {
        VStack(spacing: 12) {
            heroIcon
                .frame(width: 72, height: 72)
                .background(iconBackground, in: Circle())
                .scaleEffect(result.celebration == nil || celebrationAppeared ? 1 : 0.84)
                .animation(
                    .spring(response: 0.42, dampingFraction: 0.68),
                    value: celebrationAppeared
                )
                .onGeometryChange(for: CGPoint.self) { geometry in
                    let frame = geometry.frame(in: .named(Self.celebrationSpace))
                    return CGPoint(x: frame.midX, y: frame.midY)
                } action: { center in
                    celebrationCenter = center
                }
                .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text(heroTitle)
                    .font(.title2.bold())
                    .foregroundStyle(heroTitleColor)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier(outcomeIdentifier)

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(headerIdentifier)
    }

    /// 완료 결과의 핵심 정보를 한 표면에 묶는다. 점수에서 성취, 플레이 지표 순으로 읽히며
    /// 각 기능을 별도 카드로 쪼개 시선을 끊지 않는다.
    private func completedResultCard(finalScore: Int) -> some View {
        VStack(spacing: 0) {
            Text(String(localized: "score.value \(finalScore)"))
                .font(.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit())
                .foregroundStyle(.accent)
                .contentTransition(.numericText())
                .accessibilityIdentifier("game_result_score")

            if hasPerks {
                perkBadges
                    .padding(.top, 18)
            }

            Divider()
                .padding(.top, 26)
                .padding(.bottom, 20)

            resultMetrics(includeHints: true)
        }
        .frame(maxWidth: .infinity)
        .appCard(padding: 20)
    }

    /// 실패는 점수나 재도전과 섞지 않고 요구되는 종료 지표만 같은 정보 구조로 보여 준다.
    private var failedResultCard: some View {
        resultMetrics(includeHints: false)
            .appCard(padding: 20)
    }

    private var hasPerks: Bool {
        result.mistakeCount == 0 || result.hintCount == 0
    }

    private var metricColumns: [GridItem] {
        if dynamicTypeSize.isAccessibilitySize {
            return [GridItem(.flexible())]
        }
        return [
            GridItem(.flexible(), spacing: 24, alignment: .leading),
            GridItem(.flexible(), alignment: .leading),
        ]
    }

    private func resultMetrics(includeHints: Bool) -> some View {
        LazyVGrid(columns: metricColumns, alignment: .leading, spacing: 18) {
            resultMetric(
                title: "result.difficulty",
                value: result.difficulty.presentation.title,
                identifier: "game_result_difficulty"
            )
            resultMetric(
                title: "result.time",
                value: result.elapsedTimeText,
                identifier: "game_result_time"
            )
            resultMetric(
                title: "result.mistakes",
                value: result.mistakeText,
                identifier: "game_result_mistakes"
            )
            if includeHints {
                resultMetric(
                    title: "result.hints",
                    value: "\(result.hintCount)",
                    identifier: "game_result_hints"
                )
            }
        }
    }

    private func resultMetric(title: LocalizedStringKey, value: String, identifier: String)
        -> some View
    {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(identifier)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var resultActions: some View {
        if case .completed = result.outcome {
            let layout =
                dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 12))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Button(action: onStartNewGame) {
                    Text("result.newGame")
                        .font(AppTypography.primaryAction)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: AppStyle.controlCornerRadius))
                .accessibilityIdentifier("game_result_new_game")

                Button(action: onExit) {
                    Text("result.goHome")
                        .font(AppTypography.primaryAction)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle(radius: AppStyle.controlCornerRadius))
                .accessibilityIdentifier("game_result_close")
            }
        } else {
            Button(action: onExit) {
                Text("result.goHome")
                    .font(AppTypography.primaryAction)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: AppStyle.controlCornerRadius))
            .accessibilityIdentifier("game_result_close")
        }
    }

    /// 노 미스·노 힌트 같은 작은 칭찬. 상위 성취의 teal 히어로와 의도적으로 분리해
    /// 컬러 이모지와 기본 텍스트만 사용한다. 하나도 없으면 줄 자체가 사라진다.
    @ViewBuilder
    private var perkBadges: some View {
        let noMistakes = result.mistakeCount == 0
        let noHints = result.hintCount == 0
        if noMistakes || noHints {
            let layout =
                dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                if noMistakes {
                    perkBadge(
                        emoji: "💎",
                        title: "result.noMistakes",
                        accessibilityKey: "result.noMistakes.a11y",
                        identifier: "game_result_no_mistakes"
                    )
                }
                if noHints {
                    perkBadge(
                        emoji: "🤓",
                        title: "result.noHints",
                        accessibilityKey: "result.noHints.a11y",
                        identifier: "game_result_no_hints"
                    )
                }
            }
            .scaleEffect(perksAppeared ? 1 : 0.94)
            .opacity(perksAppeared ? 1 : 0)
            .animation(.easeOut(duration: 0.25), value: perksAppeared)
        }
    }

    private func perkBadge(
        emoji: String,
        title: LocalizedStringKey,
        accessibilityKey: LocalizedStringResource,
        identifier: String
    ) -> some View {
        HStack(spacing: 3) {
            Text(emoji)
                .font(.system(size: 24))
                .frame(width: 26, height: 30)
                .accessibilityHidden(true)

            Text(title)
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(.primary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityKey))
        .accessibilityIdentifier(identifier)
    }

    /// 신기록은 카드 안에 장식을 하나 더 쌓지 않고, 화면의 최상위 완료 히어로 자체를 바꾼다.
    /// 일반 완료와 동일한 형태·색 체계를 유지하면서 아이콘과 제목만 성취 의미로 승격한다.
    private var heroTitle: LocalizedStringKey {
        if let celebration = result.celebration {
            return celebration.titleKey
        }
        switch result.outcome {
        case .completed:
            return "result.title.completed"
        case .failed:
            return "result.title.failed"
        }
    }

    private var heroTitleColor: Color {
        result.celebration == nil ? .primary : AppPalette.celebrationText
    }

    private var headerIdentifier: String {
        result.celebration == nil ? "game_result_outcome" : "game_result_celebration"
    }

    // 참고: 축하 히어로의 심볼·문구 매핑은 파일 하단 Celebration 확장에 둔다.

    private var message: LocalizedStringResource {
        switch result.outcome {
        case .completed:
            return "result.message.completed"
        case .failed:
            if let mistakeLimit = result.mistakeLimit {
                return "result.message.failed.limit \(mistakeLimit)"
            }
            return "result.message.failed.generic"
        }
    }

    @ViewBuilder
    private var heroIcon: some View {
        switch result.celebration {
        case .some(.bestScore):
            Image(systemName: "trophy.fill")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(AppPalette.celebrationText)
        case .some(.bestTime):
            Image(systemName: "bolt.fill")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(AppPalette.celebrationText)
        case .none:
            Image(systemName: outcomeIconName)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(accentColor)
        }
    }

    private var outcomeIconName: String {
        switch result.outcome {
        case .completed: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        }
    }

    private var accentColor: Color {
        switch result.outcome {
        case .completed:
            return result.celebration == nil ? AppPalette.accent : AppPalette.celebrationText
        case .failed: return AppPalette.errorText
        }
    }

    private var iconBackground: Color {
        switch result.outcome {
        case .completed:
            return result.celebration == nil ? AppPalette.relatedFill : AppPalette.celebrationFill
        case .failed: return AppPalette.errorFill
        }
    }

    private var outcomeIdentifier: String {
        switch result.outcome {
        case .completed: return "game_result_completed"
        case .failed: return "game_result_failed"
        }
    }

}

/// 축하 종류의 결과 화면 문구. 판정은 도메인이, 표현은 뷰가 소유한다.
private extension Celebration {
    var titleKey: LocalizedStringKey {
        switch self {
        case .bestScore: return "result.newBest"
        case .bestTime: return "result.bestTime"
        }
    }

}

#if DEBUG
    /// 실제 게임 화면과 같은 NavigationStack 안에서 결과 화면 전체를 렌더링한다.
    /// Preview locale은 개발 Mac의 언어와 무관하게 한국어로 고정한다.
    private struct GameResultPreviewScene: View {
        let result: GameResultPresentation

        var body: some View {
            NavigationStack {
                GameResultView(
                    result: result,
                    persistenceErrorMessage: nil,
                    onExit: {},
                    onStartNewGame: {}
                )
            }
            .environment(\.locale, Locale(identifier: "ko"))
        }
    }

    private extension GameResultPresentation {
        static let previewBestScore = GameResultPresentation(
            id: "preview-best-score",
            outcome: .completed(finalScore: 30_792),
            difficulty: .easy,
            elapsedTimeText: "00:51",
            mistakeCount: 0,
            mistakeLimit: 3,
            hintCount: 0,
            celebration: .bestScore
        )

        static let previewCompleted = GameResultPresentation(
            id: "preview-completed",
            outcome: .completed(finalScore: 1_234),
            difficulty: .normal,
            elapsedTimeText: "08:42",
            mistakeCount: 1,
            mistakeLimit: 3,
            hintCount: 1
        )

        static let previewFailed = GameResultPresentation(
            id: "preview-failed",
            outcome: .failed,
            difficulty: .hard,
            elapsedTimeText: "12:18",
            mistakeCount: 3,
            mistakeLimit: 3,
            hintCount: 0
        )
    }

    #Preview("1. 신기록 · 전체 화면") {
        GameResultPreviewScene(result: .previewBestScore)
    }

    #Preview("2. 일반 완료 · 전체 화면") {
        GameResultPreviewScene(result: .previewCompleted)
    }

    #Preview("3. 신기록 · 작은 화면", traits: .fixedLayout(width: 375, height: 667)) {
        GameResultPreviewScene(result: .previewBestScore)
    }

    #Preview("4. 신기록 · 큰 글자", traits: .fixedLayout(width: 393, height: 852)) {
        GameResultPreviewScene(result: .previewBestScore)
            .environment(\.dynamicTypeSize, .accessibility1)
    }

    #Preview("5. 실패 · 전체 화면") {
        GameResultPreviewScene(result: .previewFailed)
    }

    #Preview("6. 최단 시간 · 전체 화면") {
        GameResultPreviewScene(
            result: GameResultPresentation(
                id: "preview-best-time",
                outcome: .completed(finalScore: 1_980),
                difficulty: .hard,
                elapsedTimeText: "06:12",
                mistakeCount: 0,
                mistakeLimit: 3,
                hintCount: 0,
                celebration: .bestTime
            )
        )
    }
#endif
