import SwiftUI

/// The short opening presentation. It leaves by itself; a click or any key skips it.
struct SplashView: View {
    let onFinish: () -> Void

    static let author = "Developed by David Arsénio Martins"
    static let website = "https://ividi.dev/"
    static let github = "https://github.com/VidiPT89/"
    private static let nameHead = Array("Mac")
    private static let nameTail = Array("DeepClean")

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var logoVisible = false
    @State private var shine = -1.0
    @State private var lettersShown = 0
    @State private var creditsShown = 0
    @State private var finished = false
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            background
            if !reduceMotion { particles }

            VStack(spacing: Tokens.Spacing.xl) {
                Spacer()
                logo
                name
                Spacer()
                credits
                    .padding(.bottom, Tokens.Spacing.xxl)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress { _ in
            finish()
            return .handled
        }
        .task { await run() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("splash")
        .accessibilityLabel("MacDeepClean")
    }

    private var background: some View {
        ZStack {
            Tokens.Palette.abyss
            RadialGradient(colors: [Tokens.Palette.navy, Tokens.Palette.abyss], center: .center, startRadius: 0, endRadius: 620)
            RadialGradient(colors: [Tokens.Palette.cyan.opacity(0.16), .clear], center: .center, startRadius: 0, endRadius: 320)
                .opacity(logoVisible ? 1 : 0)
        }
        .ignoresSafeArea()
    }

    /// Specks scattered over the window are swept into the centre, where the symbol forms.
    private var particles: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let elapsed = timeline.date.timeIntervalSince(start)
                let centre = CGPoint(x: size.width / 2, y: size.height / 2 - 70)
                for index in 0..<170 {
                    var random = Seeded(index + 101)
                    let delay = random.next() * 0.45
                    let duration = 0.55 + random.next() * 0.45
                    let progress = min(1, max(0, (elapsed - delay) / duration))
                    guard progress < 1 else { continue }
                    let origin = CGPoint(x: size.width * random.next(), y: size.height * random.next())
                    let eased = progress * progress * (3 - 2 * progress)
                    // Each speck follows an arc, like dust in front of a brush.
                    let dx = centre.x - origin.x, dy = centre.y - origin.y
                    let length = max(1, hypot(dx, dy))
                    let bend = sin(.pi * eased) * length * 0.28
                    let x = origin.x + dx * eased + (-dy / length) * bend
                    let y = origin.y + dy * eased + (dx / length) * bend
                    let side = (1.5 + random.next() * 3.5) * (1 - eased * 0.5)
                    let colour = index % 5 == 0 ? Tokens.Palette.silver : (index % 2 == 0 ? Tokens.Palette.cyan : Tokens.Palette.ice)
                    context.fill(Path(ellipseIn: CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side)),
                                 with: .color(colour.opacity(0.25 + 0.75 * eased)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var logo: some View {
        Image("Logo")
            .resizable()
            .interpolation(.high)
            .frame(width: Tokens.Size.splashLogo, height: Tokens.Size.splashLogo)
            .overlay {
                // A glint that crosses the logo once.
                LinearGradient(colors: [.clear, .white.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: Tokens.Size.splashLogo * 0.45)
                    .rotationEffect(.degrees(22))
                    .offset(x: shine * Tokens.Size.splashLogo)
                    .blendMode(.plusLighter)
                    .mask { Image("Logo").resizable().frame(width: Tokens.Size.splashLogo, height: Tokens.Size.splashLogo) }
                    .allowsHitTesting(false)
            }
            .shadow(color: Tokens.Palette.cyan.opacity(0.45), radius: Tokens.Shadow.glowRadius)
            .scaleEffect(logoVisible ? 1 : 0.55)
            .opacity(logoVisible ? 1 : 0)
            .accessibilityHidden(true)
    }

    private var name: some View {
        HStack(spacing: 0) {
            ForEach(Array(Self.nameHead.enumerated()), id: \.offset) { index, letter in
                letterView(letter, index: index).foregroundStyle(Tokens.Palette.silverGradient)
            }
            ForEach(Array(Self.nameTail.enumerated()), id: \.offset) { index, letter in
                letterView(letter, index: index + Self.nameHead.count)
                    .foregroundStyle(LinearGradient(colors: [Tokens.Palette.cyan, Tokens.Palette.blue], startPoint: .top, endPoint: .bottom))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("MacDeepClean")
        .accessibilityIdentifier("splashName")
    }

    private func letterView(_ letter: Character, index: Int) -> some View {
        let shown = index < lettersShown
        return Text(String(letter))
            .font(Tokens.Typography.splashName)
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : Tokens.Spacing.m)
            .blur(radius: shown || reduceMotion ? 0 : 4)
    }

    /// The same in both languages: it is never translated.
    private var credits: some View {
        VStack(spacing: Tokens.Spacing.s) {
            Text(Self.author)
                .font(Tokens.Typography.splashCredit)
                .foregroundStyle(Tokens.Palette.silver)
                .modifier(CreditEntrance(visible: creditsShown >= 1))
                .accessibilityIdentifier("splashAuthor")
            Text(Self.website)
                .font(Tokens.Typography.splashLink)
                .foregroundStyle(Tokens.Palette.ice)
                .modifier(CreditEntrance(visible: creditsShown >= 2))
                .accessibilityIdentifier("splashWebsite")
            Text(Self.github)
                .font(Tokens.Typography.splashLink)
                .foregroundStyle(Tokens.Palette.ice)
                .modifier(CreditEntrance(visible: creditsShown >= 3))
                .accessibilityIdentifier("splashGitHub")
        }
    }

    private func run() async {
        focused = true
        start = Date()
        if reduceMotion {
            // No particles and no movement: everything fades in together.
            withAnimation(.easeInOut(duration: Tokens.Motion.reducedSplash * 0.5)) {
                logoVisible = true
                lettersShown = Self.nameHead.count + Self.nameTail.count
                creditsShown = 3
            }
            try? await Task.sleep(for: .seconds(Tokens.Motion.reducedSplash))
            if !AppEnvironment.holdsSplash { finish() }
            return
        }
        try? await Task.sleep(for: .milliseconds(520))
        withAnimation(Tokens.Motion.bouncy) { logoVisible = true }
        try? await Task.sleep(for: .milliseconds(330))
        withAnimation(.easeInOut(duration: 0.75)) { shine = 1 }
        for index in 1...(Self.nameHead.count + Self.nameTail.count) {
            withAnimation(Tokens.Motion.spring) { lettersShown = index }
            try? await Task.sleep(for: .milliseconds(45))
        }
        for index in 1...3 {
            withAnimation(Tokens.Motion.spring) { creditsShown = index }
            try? await Task.sleep(for: .milliseconds(170))
        }
        let elapsed = Date().timeIntervalSince(start)
        try? await Task.sleep(for: .seconds(max(0.2, Tokens.Motion.splash - elapsed)))
        if !AppEnvironment.holdsSplash { finish() }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        onFinish()
    }
}

private struct CreditEntrance: ViewModifier {
    let visible: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .offset(y: visible || reduceMotion ? 0 : Tokens.Spacing.s)
    }
}
