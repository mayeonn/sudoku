// ConfettiView.swift
// sudoku

import SwiftUI

/// 한 지점에서 색종이가 사방으로 터지는 축하 오버레이.
///
/// 조각 위치는 경과 시간에서 파생할 뿐 매 프레임 변이시키지 않으므로, 개별 뷰 대신 `Canvas`로
/// 그린다(조각 수가 늘어도 뷰 트리가 커지지 않는다).
struct ConfettiView: View {
    /// 바뀌면 재생을 한 번 시작한다.
    var trigger: Bool
    /// 터져 나갈 원점(로컬 좌표). nil이면 상단 중앙.
    var origin: CGPoint?
    var count: Int = 80

    private enum Timing {
        static let duration: TimeInterval = 3.4
        /// 이 비율 이후 구간에서 전체 페이드아웃.
        static let fadeStartRatio: Double = 0.7
    }

    @State private var startDate: Date?
    @State private var pieces: [ConfettiPiece] = []

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation(paused: startDate == nil)) { timeline in
                Canvas { context, size in
                    guard let startDate else { return }
                    let elapsed = timeline.date.timeIntervalSince(startDate)
                    guard elapsed <= Timing.duration else { return }
                    let burst = origin ?? CGPoint(x: size.width / 2, y: size.height * 0.3)
                    draw(in: &context, size: size, origin: burst, elapsed: elapsed)
                }
            }
            .ignoresSafeArea()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // 재생 수명은 trigger 전환마다 새로 시작하는 취소 가능한 task가 소유한다. 뷰가 사라지면
        // task가 취소되어 뒤늦은 정리가 살아 있는 다음 재생을 건드리지 않는다.
        .task(id: trigger) {
            guard trigger else { return }
            pieces = ConfettiPiece.makeBurst(count: count)
            startDate = .now
            try? await Task.sleep(for: .seconds(Timing.duration + 0.1))
            guard !Task.isCancelled else { return }
            startDate = nil
            pieces = []
        }
    }

    private func draw(
        in context: inout GraphicsContext,
        size: CGSize,
        origin: CGPoint,
        elapsed: TimeInterval
    ) {
        let fadeStart = Timing.duration * Timing.fadeStartRatio
        let globalOpacity: Double =
            elapsed <= fadeStart
            ? 1
            : max(0, 1 - (elapsed - fadeStart) / (Timing.duration - fadeStart))

        for piece in pieces {
            let point = piece.position(from: origin, at: elapsed)
            guard point.y < size.height + 40 else { continue }
            let opacity = globalOpacity * piece.opacity
            let rect = CGRect(
                x: point.x - piece.size.width / 2,
                y: point.y - piece.size.height / 2,
                width: piece.size.width,
                height: piece.size.height
            )

            // 회전이 있는 조각만 레이어로 좌표계를 돌린다. 나머지는 직접 fill해 레이어 비용을 피한다.
            if piece.angularVelocity == 0 {
                var shaded = context
                shaded.opacity = opacity
                shaded.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(piece.color))
            } else {
                context.drawLayer { layer in
                    layer.translateBy(x: point.x, y: point.y)
                    layer.rotate(by: piece.rotation(at: elapsed))
                    layer.opacity = opacity
                    let centered = CGRect(
                        x: -piece.size.width / 2,
                        y: -piece.size.height / 2,
                        width: piece.size.width,
                        height: piece.size.height
                    )
                    layer.fill(
                        Path(roundedRect: centered, cornerRadius: 1.5), with: .color(piece.color))
                }
            }
        }
    }
}

/// 색종이 조각 하나. 운동 파라미터는 생성 시 고정하고 위치는 시간에서 파생한다.
private struct ConfettiPiece {
    let velocityX: Double
    let velocityY: Double
    let gravity: Double
    /// 수평 속도 감쇠 계수(1/s). 초기에 퍼진 뒤 수평 이동이 잦아든다.
    let dampX: Double
    let initialAngle: Double
    /// 0이면 회전하지 않아 렌더가 레이어 없이 직접 그린다.
    let angularVelocity: Double
    let size: CGSize
    let opacity: Double
    let color: Color

    func position(from origin: CGPoint, at t: TimeInterval) -> CGPoint {
        // 수평: x0 + vx·(1 - e^(-k·t))/k (감쇠). 수직: 발사 속도 + 중력 포물선.
        let horizontalTravel = dampX > 0 ? velocityX * (1 - exp(-dampX * t)) / dampX : velocityX * t
        let x = origin.x + horizontalTravel
        let y = origin.y + velocityY * t + 0.5 * gravity * t * t
        return CGPoint(x: x, y: y)
    }

    func rotation(at t: TimeInterval) -> Angle {
        .radians(initialAngle + angularVelocity * t)
    }

    private static let palette: [Color] = [
        AppPalette.accent, .yellow, .orange, .pink, .green, .cyan,
    ]

    static func makeBurst(count: Int) -> [ConfettiPiece] {
        (0..<count).map { _ in
            let angle = Double.random(in: 0...(2 * .pi))
            let speed = Double.random(in: 90...230)
            let vx = cos(angle) * speed
            // 수직 성분에 위쪽 바이어스를 둬 살짝 치솟았다 내려오게 한다.
            let vy = sin(angle) * speed - Double.random(in: 20...70)
            let side = Double.random(in: 7...12)
            // 일부 조각은 회전을 생략해(angularVelocity 0) 레이어 없이 그린다.
            let angularVelocity = Bool.random() ? Double.random(in: -4...4) : 0

            return ConfettiPiece(
                velocityX: vx,
                velocityY: vy,
                gravity: Double.random(in: 90...150),
                dampX: Double.random(in: 0.9...1.6),
                initialAngle: Double.random(in: 0...(2 * .pi)),
                angularVelocity: angularVelocity,
                size: CGSize(width: side, height: side * Double.random(in: 0.5...0.8)),
                opacity: Double.random(in: 0.9...1),
                color: palette.randomElement() ?? AppPalette.accent
            )
        }
    }
}

/// 화면 양쪽 상단에 고정으로 떠서 두 번 커졌다 작아지는 축하 이모지(🥳 👏).
/// 낙하하지 않으며 컨페티와 분리된 표현 요소다.
struct CelebrationEmojisView: View {
    /// 바뀌면 펄스를 한 번 재생한다.
    var trigger: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Layout {
        /// 가로 위치 비율(좌/우). 가장자리에 붙지 않게 안쪽으로 둔다.
        static let horizontalRatio: CGFloat = 0.16
        /// 세로 위치 비율(화면 위쪽 공중).
        static let verticalRatio: CGFloat = 0.22
        /// 세로 위치가 지나치게 위로 붙지 않도록 두는 상단 하한.
        static let minTop: CGFloat = 48
        /// 폰트 크기 = 화면 폭 × 이 비율. 극단을 막기 위해 아래 범위로 묶는다.
        static let fontWidthRatio: CGFloat = 0.11
        static let minFontSize: CGFloat = 30
        static let maxFontSize: CGFloat = 52
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let x = size.width * Layout.horizontalRatio
            let y = max(size.height * Layout.verticalRatio, Layout.minTop)
            let fontSize = min(
                max(size.width * Layout.fontWidthRatio, Layout.minFontSize), Layout.maxFontSize)
            emoji("🥳", at: CGPoint(x: x, y: y), fontSize: fontSize)
            emoji("👏", at: CGPoint(x: size.width - x, y: y), fontSize: fontSize)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func emoji(_ character: String, at point: CGPoint, fontSize: CGFloat) -> some View {
        let base = Text(verbatim: character).font(.system(size: fontSize))
        // 동작 줄이기에서는 펄스 없이 정적으로 표시한다.
        if reduceMotion {
            base.position(point)
        } else {
            base
                .keyframeAnimator(initialValue: PulseValues(), trigger: trigger) { content, value in
                    content
                        .scaleEffect(value.scale)
                        .opacity(value.opacity)
                } keyframes: { _ in
                    // Cubic은 인접 키프레임과 속도를 이어 왕복이 매끄럽다. 스프링을 연달면 구간
                    // 경계마다 속도가 0으로 떨어져 끊긴다.
                    KeyframeTrack(\.scale) {
                        CubicKeyframe(1.25, duration: 0.6)
                        CubicKeyframe(0.9, duration: 0.6)
                        CubicKeyframe(1.25, duration: 0.6)
                        CubicKeyframe(0.95, duration: 0.6)
                        CubicKeyframe(0.6, duration: 0.4)
                    }
                    KeyframeTrack(\.opacity) {
                        LinearKeyframe(1, duration: 0.15)
                        LinearKeyframe(1, duration: 1.95)
                        LinearKeyframe(0, duration: 0.7)
                    }
                }
                .position(point)
        }
    }

    private struct PulseValues {
        var scale: Double = 0
        var opacity: Double = 0
    }
}

#if DEBUG
    #Preview("컨페티 - 반복") {
        struct Harness: View {
            @State private var fire = false
            var body: some View {
                ZStack {
                    AppPalette.background.ignoresSafeArea()
                    ConfettiView(trigger: fire)
                    CelebrationEmojisView(trigger: fire)
                    Button("다시 재생") { fire.toggle() }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        return Harness()
    }
#endif
