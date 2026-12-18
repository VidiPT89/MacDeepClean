import CleanCore
import SwiftUI

// MARK: Surfaces

struct CardStyle: ViewModifier {
    var interactive = false
    var padding: CGFloat = Tokens.Spacing.l
    var tint: Color?
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let lifted = interactive && hovering
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: Tokens.Radius.large, style: .continuous)
                    .fill(Tokens.Palette.surface)
                    .overlay {
                        if let tint {
                            RoundedRectangle(cornerRadius: Tokens.Radius.large, style: .continuous)
                                .fill(tint.opacity(lifted ? Tokens.Opacity.tintStrong : Tokens.Opacity.tint))
                        }
                    }
                    .shadow(color: lifted ? (tint ?? Tokens.Shadow.cardColor).opacity(0.35) : Tokens.Shadow.cardColor,
                            radius: lifted ? Tokens.Shadow.hoverRadius : Tokens.Shadow.cardRadius,
                            y: lifted ? Tokens.Shadow.hoverY : Tokens.Shadow.cardY)
            }
            .overlay {
                RoundedRectangle(cornerRadius: Tokens.Radius.large, style: .continuous)
                    .strokeBorder(contrast == .increased ? Tokens.Palette.strokeStrong : Tokens.Palette.stroke,
                                  lineWidth: Tokens.Size.hairline)
            }
            .scaleEffect(lifted && !reduceMotion ? 1.015 : 1)
            .offset(y: lifted && !reduceMotion ? -Tokens.Spacing.xxs : 0)
            .animation(Tokens.Motion.adaptive(Tokens.Motion.snappy, reduceMotion: reduceMotion), value: hovering)
            .onHover { hovering = $0 }
    }
}

extension View {
    func card(interactive: Bool = false, padding: CGFloat = Tokens.Spacing.l, tint: Color? = nil) -> some View {
        modifier(CardStyle(interactive: interactive, padding: padding, tint: tint))
    }

    /// Items enter one after another, with a spring.
    func cascade(index: Int, visible: Bool) -> some View {
        modifier(CascadeModifier(index: index, visible: visible))
    }
}

struct CascadeModifier: ViewModifier {
    let index: Int
    let visible: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .offset(y: visible || reduceMotion ? 0 : Tokens.Spacing.xl)
            .scaleEffect(visible || reduceMotion ? 1 : 0.94)
            .animation(Tokens.Motion.adaptive(Tokens.Motion.bouncy, reduceMotion: reduceMotion)
                .delay(Double(index) * Tokens.Motion.stagger), value: visible)
    }
}

// MARK: Buttons

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = Tokens.Palette.cyan
    var isDestructive = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let color = isDestructive ? Tokens.Palette.danger : tint
        configuration.label
            .font(Tokens.Typography.bodyStrong)
            .foregroundStyle(Tokens.Palette.onAccent)
            .padding(.horizontal, Tokens.Spacing.xl)
            .padding(.vertical, Tokens.Spacing.s + Tokens.Spacing.xxs)
            .background {
                Capsule().fill(LinearGradient(colors: [color, color.mix(with: Tokens.Palette.blue, by: isDestructive ? 0 : 0.45)],
                                              startPoint: .top, endPoint: .bottom))
                    .shadow(color: color.opacity(isEnabled ? 0.45 : 0), radius: Tokens.Spacing.s, y: Tokens.Spacing.xs)
            }
            .overlay { Capsule().strokeBorder(.white.opacity(0.22), lineWidth: Tokens.Size.hairline) }
            .opacity(isEnabled ? 1 : Tokens.Opacity.disabled)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(Tokens.Motion.snappy, value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Tokens.Typography.bodyStrong)
            .foregroundStyle(Tokens.Palette.textPrimary)
            .padding(.horizontal, Tokens.Spacing.l)
            .padding(.vertical, Tokens.Spacing.s + Tokens.Spacing.xxs)
            .background { Capsule().fill(Tokens.Palette.surfaceRaised.opacity(configuration.isPressed ? 0.6 : 1)) }
            .overlay { Capsule().strokeBorder(Tokens.Palette.strokeStrong, lineWidth: Tokens.Size.hairline) }
            .opacity(isEnabled ? 1 : Tokens.Opacity.disabled)
            .contentShape(Capsule())
    }
}

extension Color {
    func mix(with other: Color, by amount: Double) -> Color {
        let a = NSColor(self).usingColorSpace(.sRGB) ?? .black
        let b = NSColor(other).usingColorSpace(.sRGB) ?? .black
        return Color(nsColor: NSColor(srgbRed: a.redComponent + (b.redComponent - a.redComponent) * amount,
                                      green: a.greenComponent + (b.greenComponent - a.greenComponent) * amount,
                                      blue: a.blueComponent + (b.blueComponent - a.blueComponent) * amount,
                                      alpha: a.alphaComponent))
    }
}

// MARK: Small pieces

struct IconBadge: View {
    let symbol: String
    let color: Color
    var size: CGFloat = Tokens.Size.sidebarIcon

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(LinearGradient(colors: [color.mix(with: .white, by: 0.18), color.mix(with: Tokens.Palette.abyss, by: 0.22)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
            .shadow(color: color.opacity(0.35), radius: size * 0.12, y: size * 0.06)
            .accessibilityHidden(true)
    }
}

struct Pill: View {
    let text: String
    var symbol: String?
    let color: Color

    var body: some View {
        HStack(spacing: Tokens.Spacing.xs) {
            if let symbol { Image(systemName: symbol).font(Tokens.Typography.badge) }
            Text(text).font(Tokens.Typography.badge)
        }
        .foregroundStyle(color)
        .padding(.horizontal, Tokens.Spacing.s)
        .frame(height: Tokens.Size.badgeHeight)
        .background { Capsule().fill(color.opacity(Tokens.Opacity.tint)) }
        .overlay { Capsule().strokeBorder(color.opacity(0.35), lineWidth: Tokens.Size.hairline) }
        .fixedSize()
    }
}

/// Safety is always shown with an icon and a word, never by colour alone.
struct SafetyBadge: View {
    let level: SafetyLevel

    var body: some View {
        Pill(text: level.title, symbol: level.symbol, color: level.color)
            .help(level.explanation)
            .accessibilityLabel(level.title)
    }
}

/// A size that rolls to its new value like an odometer.
struct ByteCounter: View {
    let value: Int64
    var font: Font = Tokens.Typography.bigNumber

    var body: some View {
        Text(Fmt.bytes(value))
            .font(font)
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(value)))
            .animation(Tokens.Motion.snappy, value: value)
    }
}

struct RingProgress: View {
    let fraction: Double
    var color: Color = Tokens.Palette.cyan
    var lineWidth: CGFloat = Tokens.Size.ringLine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(Tokens.Opacity.tint), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, fraction)))
                .stroke(AngularGradient(colors: [color.mix(with: .white, by: 0.35), color], center: .center),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(Tokens.Motion.adaptive(Tokens.Motion.spring, reduceMotion: reduceMotion), value: fraction)
        }
        .accessibilityElement()
        .accessibilityValue(Fmt.percent(fraction))
    }
}

struct SizeBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(Tokens.Opacity.tint))
                Capsule().fill(color).frame(width: max(Tokens.Spacing.xs, proxy.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: Tokens.Spacing.xs + Tokens.Spacing.xxs)
        .accessibilityHidden(true)
    }
}

enum CheckState { case off, mixed, on }

/// A checkbox with three states, for groups whose items are only partly ticked.
struct TriStateCheckbox: View {
    let state: CheckState
    var color: Color = Tokens.Palette.cyan
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: Tokens.Radius.small - 2, style: .continuous)
                .fill(state == .off ? Tokens.Palette.surfaceSunken : color)
                .overlay {
                    RoundedRectangle(cornerRadius: Tokens.Radius.small - 2, style: .continuous)
                        .strokeBorder(state == .off ? Tokens.Palette.strokeStrong : color, lineWidth: Tokens.Size.hairline)
                }
                .overlay {
                    if state != .off {
                        Image(systemName: state == .on ? "checkmark" : "minus")
                            .font(.system(size: Tokens.Size.checkbox * 0.62, weight: .bold))
                            .foregroundStyle(.white)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(width: Tokens.Size.checkbox, height: Tokens.Size.checkbox)
                .animation(Tokens.Motion.snappy, value: state)
                .contentShape(Rectangle().inset(by: -Tokens.Spacing.xs))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(state == .on ? L("Selected") : (state == .mixed ? L("Partly selected") : L("Not selected")))
        .accessibilityAddTraits(.isToggle)
    }
}

struct InfoBanner: View {
    let symbol: String
    let text: String
    var color: Color = Tokens.Palette.review

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Spacing.s) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(Tokens.Spacing.m)
        .background { RoundedRectangle(cornerRadius: Tokens.Radius.medium, style: .continuous).fill(color.opacity(Tokens.Opacity.tint)) }
        .accessibilityElement(children: .combine)
    }
}

struct SearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: Tokens.Spacing.xs) {
            Image(systemName: "magnifyingglass").foregroundStyle(Tokens.Palette.textTertiary)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(Tokens.Typography.body)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(Tokens.Palette.textTertiary)
                    .accessibilityLabel(L("Clear search"))
            }
        }
        .padding(.horizontal, Tokens.Spacing.s)
        .padding(.vertical, Tokens.Spacing.xs + Tokens.Spacing.xxs)
        .background { Capsule().fill(Tokens.Palette.surfaceSunken) }
        .overlay { Capsule().strokeBorder(Tokens.Palette.stroke, lineWidth: Tokens.Size.hairline) }
        .frame(maxWidth: Tokens.Size.searchField)
    }
}

// MARK: Module chrome

/// A slow, very subtle wash of the module's colour behind its content.
struct ModuleBackground: View {
    let accent: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            Tokens.Palette.windowBackground
            if !reduceTransparency {
                if #available(macOS 15.0, *) {
                    TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion)) { timeline in
                        mesh(time: reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate)
                    }
                } else {
                    LinearGradient(colors: [accent.opacity(Tokens.Opacity.backgroundWash), .clear], startPoint: .topLeading,
                                   endPoint: .bottomTrailing)
                }
            }
        }
        .ignoresSafeArea()
        .animation(Tokens.Motion.ease, value: accent)
    }

    @available(macOS 15.0, *)
    private func mesh(time: Double) -> some View {
        let drift = Float(sin(time * 0.25) * 0.12)
        let sway = Float(cos(time * 0.19) * 0.10)
        let clear = Tokens.Palette.windowBackground
        return MeshGradient(
            width: 3, height: 3,
            points: [[0, 0], [0.5, 0], [1, 0],
                     [0, 0.5], [0.5 + drift, 0.45 + sway], [1, 0.5],
                     [0, 1], [0.5, 1], [1, 1]],
            colors: [accent.opacity(Tokens.Opacity.backgroundWash), clear.opacity(0), Tokens.Palette.blue.opacity(0.10),
                     clear.opacity(0), accent.opacity(0.10), clear.opacity(0),
                     Tokens.Palette.violet.opacity(0.07), clear.opacity(0), accent.opacity(0.13)]
        )
    }
}

struct ModuleHeader<Trailing: View>: View {
    let module: AppModule
    var subtitle: String
    var namespace: Namespace.ID
    @ViewBuilder var trailing: Trailing
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .center, spacing: Tokens.Spacing.m) {
            IconBadge(symbol: module.symbol, color: module.accent, size: Tokens.Size.headerIcon)
                .matchedGeometryEffect(id: "moduleIcon", in: namespace)
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                HStack(spacing: Tokens.Spacing.s) {
                    Text(module.title)
                        .font(Tokens.Typography.title)
                        .foregroundStyle(Tokens.Palette.textPrimary)
                        .matchedGeometryEffect(id: "moduleTitle", in: namespace, anchor: .leading)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("moduleTitle")
                    if model.isLimited(module) {
                        Pill(text: L("Limited"), symbol: "lock.fill", color: Tokens.Palette.review)
                            .help(L("Without Full Disk Access some locations cannot be read. Grant it in Settings › Privacy."))
                    }
                }
                Text(subtitle)
                    .font(Tokens.Typography.body)
                    .foregroundStyle(Tokens.Palette.textSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: Tokens.Spacing.l)
            trailing
        }
    }
}

/// Shown by every tool while it is analysing.
struct ScanningPanel: View {
    let progress: ScanProgress
    let accent: Color
    let onStop: () -> Void

    var body: some View {
        VStack(spacing: Tokens.Spacing.l) {
            ZStack {
                RingProgress(fraction: progress.fraction ?? 0.04, color: accent)
                    .frame(width: Tokens.Size.scanRing, height: Tokens.Size.scanRing)
                if progress.fraction == nil { SpinnerArc(color: accent).frame(width: Tokens.Size.scanRing, height: Tokens.Size.scanRing) }
                VStack(spacing: Tokens.Spacing.xxs) {
                    ByteCounter(value: progress.bytesFound, font: Tokens.Typography.number)
                    Text(Fmt.items(progress.itemsFound)).font(Tokens.Typography.caption)
                        .foregroundStyle(Tokens.Palette.textSecondary).monospacedDigit()
                }
            }
            Text(L("Analysing…")).font(Tokens.Typography.heading)
            Text(progress.currentPath.isEmpty ? " " : progress.currentPath)
                .font(Tokens.Typography.mono)
                .foregroundStyle(Tokens.Palette.textTertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: Tokens.Size.wideText)
            Button(L("Stop"), action: onStop)
                .buttonStyle(SecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("stopButton")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }
}

struct SpinnerArc: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            Circle()
                .trim(from: 0, to: 0.22)
                .stroke(color, style: StrokeStyle(lineWidth: Tokens.Size.ringLine, lineCap: .round))
                .rotationEffect(.degrees(timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4 * 360))
        }
        .accessibilityHidden(true)
    }
}

struct DemoBadge: View {
    var body: some View {
        Text(L("DEMO"))
            .font(Tokens.Typography.badge)
            .tracking(1.5)
            .foregroundStyle(.white)
            .padding(.horizontal, Tokens.Spacing.s)
            .frame(height: Tokens.Size.badgeHeight)
            .background { Capsule().fill(Tokens.Palette.violet) }
            .help(L("You are looking at sample files. Nothing on your Mac is touched."))
            .accessibilityIdentifier("demoBadge")
            .accessibilityLabel(L("Demo mode"))
    }
}

/// Bottom bar of the list tools: what is ticked and the button that removes it.
struct SelectionBar: View {
    let count: Int
    let bytes: Int64
    let accent: Color
    let actionTitle: String
    var isDestructive = false
    let action: () -> Void

    var body: some View {
        HStack(spacing: Tokens.Spacing.l) {
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                Text(L("Selected")).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: Tokens.Spacing.s) {
                    ByteCounter(value: bytes, font: Tokens.Typography.number)
                        .accessibilityIdentifier("selectedBytes")
                    Text(Fmt.items(count)).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                        .monospacedDigit()
                        .accessibilityIdentifier("selectedCount")
                }
            }
            Spacer()
            Button(actionTitle, action: action)
                .buttonStyle(PrimaryButtonStyle(tint: accent, isDestructive: isDestructive))
                .disabled(count == 0)
                .accessibilityIdentifier("cleanButton")
        }
        .padding(.horizontal, Tokens.Spacing.xl)
        .padding(.vertical, Tokens.Spacing.m)
        .background(.bar)
        .overlay(alignment: .top) { Rectangle().fill(Tokens.Palette.stroke).frame(height: Tokens.Size.hairline) }
    }
}
