import SwiftUI

/// Compact animated Donate control (42pt). Continuous shimmer + particles when motion is allowed.
public struct DonateButton: View {
    public let action: () -> Void
    public var title: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState
    @State private var hovering = false
    @State private var pressed = false

    private let amber = Color(red: 0.90, green: 0.70, blue: 0.32)
    private let amberDeep = Color(red: 0.72, green: 0.48, blue: 0.14)
    private let corner: CGFloat = 12
    private let buttonHeight: CGFloat = 42

    public init(title: String = "Donate pls 🥺", action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            TimelineView(.animation(minimumInterval: animating ? 1.0 / 24.0 : 60.0, paused: !animating)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let glow = pulseOpacity(at: t)
                ZStack {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    amber.opacity(hovering ? 1.0 : 0.94),
                                    amberDeep.opacity(0.95)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .shadow(
                            color: amber.opacity(glow),
                            radius: hovering ? 9 : 6,
                            y: 1
                        )

                    if animating {
                        Canvas { context, size in
                            drawShimmer(context: context, size: size, t: t)
                            drawParticles(context: context, size: size, t: t)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                        .allowsHitTesting(false)
                    }

                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(red: 0.14, green: 0.10, blue: 0.06))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
                .frame(maxWidth: .infinity)
                .frame(height: buttonHeight)
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.6)
                )
                .scaleEffect(pressed ? 0.97 : (hovering && !reduceMotion ? 1.02 : 1.0))
            }
        }
        .buttonStyle(.plain)
        .frame(height: buttonHeight)
        .fixedSize(horizontal: false, vertical: true)
        .help("Support the project with an optional crypto donation")
        .accessibilityLabel("Donate please")
        .accessibilityHint("Opens the in-app donation window with crypto wallets")
        .onHover { hovering = $0 }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in pressed = true }
                .onEnded { _ in pressed = false }
        )
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovering)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: pressed)
    }

    private var animating: Bool {
        !reduceMotion && controlActiveState != .inactive
    }

    private func pulseOpacity(at t: TimeInterval) -> Double {
        if reduceMotion { return hovering ? 0.28 : 0.16 }
        // Soft ~2.4s pulse; hover lifts the floor slightly.
        let wave = (sin(t * (.pi * 2 / 2.4)) + 1) * 0.5
        let base = hovering ? 0.28 : 0.16
        let amp = hovering ? 0.22 : 0.14
        return base + amp * wave
    }

    private func drawShimmer(context: GraphicsContext, size: CGSize, t: TimeInterval) {
        // Full sweep every ~4 seconds (3–5s range).
        let cycle = 4.0
        let phase = (t.truncatingRemainder(dividingBy: cycle)) / cycle
        let boost = hovering ? 0.42 : 0.30
        let x = -size.width * 0.35 + CGFloat(phase) * size.width * 1.7
        var band = Path()
        band.move(to: CGPoint(x: x, y: -6))
        band.addLine(to: CGPoint(x: x + 34, y: -6))
        band.addLine(to: CGPoint(x: x + 10, y: size.height + 6))
        band.addLine(to: CGPoint(x: x - 24, y: size.height + 6))
        band.closeSubpath()
        context.fill(
            band,
            with: .linearGradient(
                Gradient(colors: [
                    .white.opacity(0),
                    .white.opacity(boost),
                    .white.opacity(0)
                ]),
                startPoint: CGPoint(x: x - 8, y: 0),
                endPoint: CGPoint(x: x + 36, y: size.height)
            )
        )
    }

    private func drawParticles(context: GraphicsContext, size: CGSize, t: TimeInterval) {
        let count = 5
        for i in 0..<count {
            let seed = Double(i) * 1.37 + 0.4
            // Staggered fade in/out
            let local = (t * 0.55 + seed).truncatingRemainder(dividingBy: 2.8)
            let fade: Double
            if local < 0.35 {
                fade = local / 0.35
            } else if local > 2.2 {
                fade = max(0, (2.8 - local) / 0.6)
            } else {
                fade = 1
            }
            let px = size.width * (0.14 + 0.16 * CGFloat(i))
            let py = size.height * (0.28 + 0.12 * CGFloat(sin(t * 1.4 + seed)))
            let radius = 1.0 + CGFloat((sin(t * 2.1 + seed) + 1) * 0.55)
            let opacity = (hovering ? 0.55 : 0.38) * fade
            let rect = CGRect(x: px, y: py, width: radius, height: radius)
            context.fill(Path(ellipseIn: rect), with: .color(amber.opacity(opacity)))
        }
    }
}
