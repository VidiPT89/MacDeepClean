import SwiftUI

/// Repeatable pseudo-random numbers, so every particle keeps its own path from frame to frame.
struct Seeded {
    private var state: UInt64
    init(_ seed: Int) { state = UInt64(truncatingIfNeeded: seed) &* 0x9E37_79B9_7F4A_7C15 | 1 }

    mutating func next() -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Double(state % 100_000) / 100_000
    }
}

// MARK: Scan orb

/// The scan button: a living orb that breathes, ripples under the pointer, squeezes when pressed and
/// turns into a progress ring that pulls particles in while a scan runs.
struct ScanOrb: View {
    enum Mode: Equatable {
        case idle
        case scanning(Double)
        case done
    }

    let mode: Mode
    let accent: Color
    let title: String
    var subtitle: String?
    let action: () -> Void

    @State private var hovering = false
    @State private var pressed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isScanning: Bool { if case .scanning = mode { true } else { false } }
    private var fraction: Double { if case .scanning(let value) = mode { value } else { mode == .done ? 1 : 0 } }

    var body: some View {
        let size = Tokens.Size.orb
        ZStack {
            TimelineView(.animation(paused: reduceMotion)) { timeline in
                Canvas { context, canvas in
                    draw(&context, canvas, time: reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate)
                }
            }
            .frame(width: size * 1.7, height: size * 1.7)
            .allowsHitTesting(false)

            if isScanning {
                RingProgress(fraction: fraction, color: accent, lineWidth: Tokens.Size.ringLine)
                    .frame(width: size * 1.08, height: size * 1.08)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }

            VStack(spacing: Tokens.Spacing.xs) {
                Text(title)
                    .font(isScanning ? Tokens.Typography.bigNumber : Tokens.Typography.title)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                if let subtitle {
                    Text(subtitle).font(Tokens.Typography.caption).opacity(0.85)
                }
            }
            .foregroundStyle(.white)
            .shadow(color: Tokens.Palette.abyss.opacity(0.45), radius: Tokens.Spacing.xs, y: 1)
            .allowsHitTesting(false)
        }
        .frame(width: size * 1.7, height: size * 1.7)
        .contentShape(Circle().inset(by: size * 0.35))
        .scaleEffect(pressed && !reduceMotion ? 0.94 : (hovering && !reduceMotion && !isScanning ? 1.03 : 1))
        .animation(Tokens.Motion.adaptive(Tokens.Motion.bouncy, reduceMotion: reduceMotion), value: pressed)
        .animation(Tokens.Motion.adaptive(Tokens.Motion.spring, reduceMotion: reduceMotion), value: hovering)
        .animation(Tokens.Motion.adaptive(Tokens.Motion.spring, reduceMotion: reduceMotion), value: isScanning)
        .onHover { hovering = $0 }
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in pressed = true }
            .onEnded { value in
                pressed = false
                let radius = size / 2
                let centre = CGPoint(x: size * 0.85, y: size * 0.85)
                if hypot(value.location.x - centre.x, value.location.y - centre.y) <= radius * 1.1 {
                    Haptics.tap()
                    action()
                }
            })
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(subtitle ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
        .accessibilityIdentifier("scanOrb")
    }

    private func draw(_ context: inout GraphicsContext, _ canvas: CGSize, time: Double) {
        let centre = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
        let breath = 1 + 0.035 * sin(time * 2 * .pi / Tokens.Motion.breath)
        let radius = Tokens.Size.orb / 2 * (isScanning ? 0.86 : breath)

        // Soft halo.
        let halo = Path(ellipseIn: CGRect(x: centre.x - radius * 1.5, y: centre.y - radius * 1.5, width: radius * 3, height: radius * 3))
        context.fill(halo, with: .radialGradient(Gradient(colors: [accent.opacity(0.35), accent.opacity(0)]), center: centre,
                                                 startRadius: radius * 0.8, endRadius: radius * 1.5))

        // Ripples while the pointer is over the orb.
        if hovering, !isScanning {
            for index in 0..<3 {
                let phase = (time / 1.8 + Double(index) / 3).truncatingRemainder(dividingBy: 1)
                let ripple = radius * (1 + 0.42 * phase)
                let path = Path(ellipseIn: CGRect(x: centre.x - ripple, y: centre.y - ripple, width: ripple * 2, height: ripple * 2))
                context.stroke(path, with: .color(accent.opacity(0.55 * (1 - phase))), lineWidth: 2)
            }
        }

        // Particles drawn towards the centre during a scan.
        if isScanning {
            for index in 0..<90 {
                var random = Seeded(index + 1)
                let angle = random.next() * 2 * .pi
                let speed = 0.35 + random.next() * 0.5
                let phase = (time * speed + random.next()).truncatingRemainder(dividingBy: 1)
                let eased = phase * phase
                let distance = radius * (1.65 - 1.15 * eased)
                let swirl = angle + eased * 1.4
                let point = CGPoint(x: centre.x + cos(swirl) * distance, y: centre.y + sin(swirl) * distance)
                let dot = 1.2 + random.next() * 2.2
                let alpha = sin(.pi * phase) * 0.9
                context.fill(Path(ellipseIn: CGRect(x: point.x - dot / 2, y: point.y - dot / 2, width: dot, height: dot)),
                             with: .color((index % 3 == 0 ? Tokens.Palette.ice : accent).opacity(alpha)))
            }
        }

        // The orb itself.
        let orb = Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
        let light = CGPoint(x: centre.x - radius * 0.35 + cos(time * 0.6) * radius * 0.08,
                            y: centre.y - radius * 0.4 + sin(time * 0.5) * radius * 0.08)
        context.fill(orb, with: .radialGradient(
            Gradient(colors: [Tokens.Palette.ice, accent, Tokens.Palette.blue, Tokens.Palette.blue.mix(with: Tokens.Palette.abyss, by: 0.45)]),
            center: light, startRadius: 0, endRadius: radius * 1.55))
        context.stroke(orb, with: .color(.white.opacity(0.28)), lineWidth: 1.5)

        // Slow bands of light moving inside it.
        context.drawLayer { layer in
            layer.clip(to: orb)
            for index in 0..<3 {
                let offset = sin(time * (0.35 + Double(index) * 0.12) + Double(index) * 2.1) * radius * 0.5
                var band = Path()
                band.addEllipse(in: CGRect(x: centre.x - radius * 1.2, y: centre.y + offset - radius * 0.22,
                                           width: radius * 2.4, height: radius * 0.5))
                layer.fill(band, with: .color(.white.opacity(0.06)))
            }
        }
    }
}

// MARK: Cleaning

/// Shown while items are removed: specks of what was selected fly into the Trash, and a ring closes around it.
struct SweepAnimation: View {
    let fraction: Double
    let finished: Bool
    let accent: Color
    var isPermanent = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var checkProgress = 0.0

    var body: some View {
        ZStack {
            if !reduceMotion, !finished {
                TimelineView(.animation) { timeline in
                    Canvas { context, size in
                        let time = timeline.date.timeIntervalSinceReferenceDate
                        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
                        for index in 0..<70 {
                            var random = Seeded(index + 7)
                            let phase = (time * (0.5 + random.next() * 0.5) + random.next()).truncatingRemainder(dividingBy: 1)
                            let angle = random.next() * 2 * .pi
                            let start = CGPoint(x: centre.x + cos(angle) * size.width * 0.48, y: centre.y + sin(angle) * size.height * 0.46)
                            // A curved path, as if swept by a brush.
                            let eased = phase * phase * (3 - 2 * phase)
                            let bend = sin(.pi * eased) * 34 * (index.isMultiple(of: 2) ? 1 : -1)
                            let x = start.x + (centre.x - start.x) * eased + cos(angle + .pi / 2) * bend
                            let y = start.y + (centre.y - start.y) * eased + sin(angle + .pi / 2) * bend
                            let side = (2 + random.next() * 5) * (1 - eased * 0.7)
                            let rect = CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side)
                            context.fill(Path(roundedRect: rect, cornerRadius: side * 0.3),
                                         with: .color((index % 4 == 0 ? Tokens.Palette.ice : accent).opacity(0.85 * (1 - eased * 0.6))))
                        }
                    }
                }
                .transition(.opacity)
            }

            RingProgress(fraction: finished ? 1 : fraction, color: finished ? Tokens.Palette.safe : accent)
                .frame(width: Tokens.Size.resultRing, height: Tokens.Size.resultRing)

            if finished {
                HandDrawnCheck()
                    .trim(from: 0, to: checkProgress)
                    .stroke(Tokens.Palette.safe, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                    .frame(width: Tokens.Size.illustrationIcon, height: Tokens.Size.illustrationIcon - Tokens.Spacing.s)
                    .onAppear {
                        withAnimation(reduceMotion ? Tokens.Motion.fade : .easeOut(duration: Tokens.Motion.slow)) { checkProgress = 1 }
                    }
                if !reduceMotion { ConfettiBurst(accent: accent) }
            } else {
                Image(systemName: isPermanent ? "trash.slash.fill" : "trash.fill")
                    .font(Tokens.Typography.symbolLarge)
                    .foregroundStyle(accent)
                    .symbolEffect(.pulse, isActive: !reduceMotion)
            }
        }
        .frame(width: Tokens.Size.panel, height: Tokens.Size.panel * 0.75)
        .animation(Tokens.Motion.adaptive(Tokens.Motion.spring, reduceMotion: reduceMotion), value: finished)
        .accessibilityHidden(true)
    }
}

/// A tick with the slight wobble of one drawn by hand.
struct HandDrawnCheck: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.04, y: rect.minY + rect.height * 0.56))
        path.addCurve(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.minY + rect.height * 0.92),
                      control1: CGPoint(x: rect.minX + rect.width * 0.16, y: rect.minY + rect.height * 0.60),
                      control2: CGPoint(x: rect.minX + rect.width * 0.27, y: rect.minY + rect.height * 0.78))
        path.addCurve(to: CGPoint(x: rect.minX + rect.width * 0.97, y: rect.minY + rect.height * 0.06),
                      control1: CGPoint(x: rect.minX + rect.width * 0.50, y: rect.minY + rect.height * 0.55),
                      control2: CGPoint(x: rect.minX + rect.width * 0.72, y: rect.minY + rect.height * 0.22))
        return path
    }
}

/// A light shower of confetti in the module's colour, once.
struct ConfettiBurst: View {
    let accent: Color
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let elapsed = timeline.date.timeIntervalSince(start)
                guard elapsed < 2.6 else { return }
                let colours = [accent, Tokens.Palette.ice, Tokens.Palette.violet, Tokens.Palette.silver, Tokens.Palette.blue]
                for index in 0..<54 {
                    var random = Seeded(index + 31)
                    let angle = -.pi / 2 + (random.next() - 0.5) * 2.4
                    let speed = 150 + random.next() * 230
                    let x = size.width / 2 + cos(angle) * speed * elapsed
                    let y = size.height / 2 + sin(angle) * speed * elapsed + 210 * elapsed * elapsed
                    let spin = elapsed * (3 + random.next() * 6)
                    let width = 5 + random.next() * 5
                    var piece = context
                    piece.translateBy(x: x, y: y)
                    piece.rotate(by: .radians(spin))
                    piece.opacity = max(0, 1 - elapsed / 2.4)
                    piece.fill(Path(roundedRect: CGRect(x: -width / 2, y: -1.5, width: width, height: 3 + abs(sin(spin)) * 3),
                                    cornerRadius: 1), with: .color(colours[index % colours.count]))
                }
            }
        }
        .allowsHitTesting(false)
        .onAppear { start = Date() }
    }
}

// MARK: Empty states

/// An illustration drawn in code: a symbol floating among bubbles and sparkles, like the ones in the icon.
struct FloatingIllustration: View {
    let symbol: String
    let accent: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                Canvas { context, size in
                    let centre = CGPoint(x: size.width / 2, y: size.height / 2)
                    // Swirl arcs.
                    for index in 0..<3 {
                        let radius = 44.0 + Double(index) * 13
                        var arc = Path()
                        let begin = time * (0.5 - Double(index) * 0.1) + Double(index) * 2
                        arc.addArc(center: centre, radius: radius, startAngle: .radians(begin), endAngle: .radians(begin + 1.9),
                                   clockwise: false)
                        context.stroke(arc, with: .color(accent.opacity(0.42 - Double(index) * 0.1)),
                                       style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    }
                    // Bubbles drifting up.
                    for index in 0..<7 {
                        var random = Seeded(index + 3)
                        let phase = (time * (0.07 + random.next() * 0.08) + random.next()).truncatingRemainder(dividingBy: 1)
                        let x = size.width * (0.12 + random.next() * 0.76) + sin(time + Double(index)) * 5
                        let y = size.height * (1 - phase)
                        let diameter = 6 + random.next() * 11
                        let rect = CGRect(x: x - diameter / 2, y: y - diameter / 2, width: diameter, height: diameter)
                        let alpha = sin(.pi * phase)
                        context.stroke(Path(ellipseIn: rect), with: .color(Tokens.Palette.ice.opacity(0.7 * alpha)), lineWidth: 1.2)
                        context.fill(Path(ellipseIn: rect), with: .color(accent.opacity(0.10 * alpha)))
                    }
                    // Sparkles.
                    for index in 0..<6 {
                        var random = Seeded(index + 19)
                        let point = CGPoint(x: size.width * (0.1 + random.next() * 0.8), y: size.height * (0.1 + random.next() * 0.8))
                        let twinkle = 0.5 + 0.5 * sin(time * (1.4 + random.next()) + random.next() * 6)
                        let arm = (3 + random.next() * 4) * twinkle
                        var star = Path()
                        star.move(to: CGPoint(x: point.x - arm, y: point.y)); star.addLine(to: CGPoint(x: point.x + arm, y: point.y))
                        star.move(to: CGPoint(x: point.x, y: point.y - arm)); star.addLine(to: CGPoint(x: point.x, y: point.y + arm))
                        context.stroke(star, with: .color(Tokens.Palette.ice.opacity(0.9 * twinkle)),
                                       style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                    }
                }
                IconBadge(symbol: symbol, color: accent, size: Tokens.Size.illustrationIcon)
                    .offset(y: sin(time * 1.3) * 4)
            }
        }
        .frame(width: Tokens.Size.illustration.width, height: Tokens.Size.illustration.height)
        .accessibilityHidden(true)
    }
}

struct EmptyState: View {
    let symbol: String
    let accent: Color
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?
    var secondaryTitle: String?
    var secondaryAction: (() -> Void)?

    var body: some View {
        VStack(spacing: Tokens.Spacing.m) {
            FloatingIllustration(symbol: symbol, accent: accent)
            Text(title).font(Tokens.Typography.heading).foregroundStyle(Tokens.Palette.textPrimary)
            Text(message)
                .font(Tokens.Typography.body)
                .foregroundStyle(Tokens.Palette.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: Tokens.Size.text)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PrimaryButtonStyle(tint: accent))
                    .padding(.top, Tokens.Spacing.s)
                    .accessibilityIdentifier("emptyStateAction")
            }
            if let secondaryTitle, let secondaryAction {
                Button(secondaryTitle, action: secondaryAction).buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(Tokens.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
