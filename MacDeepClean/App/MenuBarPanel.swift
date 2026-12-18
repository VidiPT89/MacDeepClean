import AppKit
import SwiftUI

/// The menu bar icon: a small ring that fills as the disk does.
struct MenuBarLabel: View {
    let usedFraction: Double

    var body: some View {
        Image(nsImage: Self.icon(fraction: usedFraction))
            .accessibilityLabel(L("MacDeepClean, disk %@ full", Fmt.percent(usedFraction)))
    }

    static func icon(fraction: Double) -> NSImage {
        let side: CGFloat = 18
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let centre = NSPoint(x: rect.midX, y: rect.midY)
            let radius = side / 2 - 2.5
            let track = NSBezierPath()
            track.appendArc(withCenter: centre, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = 2.5
            NSColor.black.withAlphaComponent(0.3).setStroke()
            track.stroke()

            let used = NSBezierPath()
            used.appendArc(withCenter: centre, radius: radius, startAngle: 90,
                           endAngle: 90 - 360 * max(0.02, min(1, fraction)), clockwise: true)
            used.lineWidth = 2.5
            used.lineCapStyle = .round
            NSColor.black.setStroke()
            used.stroke()

            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: centre.x - 2, y: centre.y - 2, width: 4, height: 4)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// The companion in the menu bar: the Mac at a glance and a quick scan without opening the window.
struct MenuBarPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let monitor = model.monitor
        VStack(alignment: .leading, spacing: Tokens.Spacing.m) {
            HStack(spacing: Tokens.Spacing.s) {
                Image("Logo").resizable().frame(width: Tokens.Size.rowIcon + Tokens.Spacing.xs, height: Tokens.Size.rowIcon + Tokens.Spacing.xs)
                    .accessibilityHidden(true)
                Text("MacDeepClean").font(Tokens.Typography.heading)
                Spacer()
                if model.isDemo { DemoBadge() }
            }

            VStack(spacing: Tokens.Spacing.s) {
                reading("internaldrive.fill", L("Free space"), Fmt.bytes(monitor.diskFree), monitor.diskUsedFraction, Tokens.Palette.cyan)
                reading("memorychip.fill", L("Memory"), Fmt.percent(monitor.memoryUsedFraction), monitor.memoryUsedFraction,
                        monitor.memoryPressure == .normal ? Tokens.Palette.safe : Tokens.Palette.review)
                reading("cpu.fill", L("Processor"), monitor.cpuLoad.map(Fmt.percent) ?? "—", monitor.cpuLoad ?? 0, Tokens.Palette.violet)
            }

            HStack {
                Label(L("Last cleanup"), systemImage: "clock.arrow.circlepath").font(Tokens.Typography.caption)
                    .foregroundStyle(Tokens.Palette.textSecondary)
                Spacer()
                Text(Fmt.relative(model.history.first?.date)).font(Tokens.Typography.captionStrong)
            }

            Divider()
            quickScan

            HStack {
                Button(L("Open MacDeepClean")) { openMain() }
                    .buttonStyle(SecondaryButtonStyle())
                Spacer()
                Button { openSettings(); NSApp.activate(ignoringOtherApps: true) } label: { Image(systemName: "gearshape.fill") }
                    .buttonStyle(.plain).foregroundStyle(Tokens.Palette.textSecondary)
                    .accessibilityLabel(L("Settings"))
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                    .buttonStyle(.plain).foregroundStyle(Tokens.Palette.textSecondary)
                    .accessibilityLabel(L("Quit MacDeepClean"))
                    .help(L("Quit MacDeepClean"))
            }
        }
        .padding(Tokens.Spacing.l)
        .frame(width: Tokens.Size.menuPanel)
        .onAppear { model.settings.applyAppearance() }
    }

    @ViewBuilder private var quickScan: some View {
        switch model.smartPhase {
        case .idle:
            Button { model.runSmartScan() } label: {
                Label(L("Quick Scan"), systemImage: "sparkles").frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
        case .scanning:
            HStack(spacing: Tokens.Spacing.m) {
                RingProgress(fraction: model.smartFraction, lineWidth: Tokens.Spacing.xs)
                    .frame(width: Tokens.Size.rowIcon, height: Tokens.Size.rowIcon)
                VStack(alignment: .leading, spacing: 0) {
                    Text(L("Analysing…")).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                    ByteCounter(value: model.smartBytesFound, font: Tokens.Typography.number)
                }
                Spacer()
                Button(L("Stop")) { model.stopSmartScan() }.buttonStyle(SecondaryButtonStyle())
            }
        case .done:
            VStack(alignment: .leading, spacing: Tokens.Spacing.s) {
                HStack(alignment: .firstTextBaseline) {
                    ByteCounter(value: model.recoverableBytes, font: Tokens.Typography.number)
                        .foregroundStyle(Tokens.Palette.brandGradient)
                    Text(L("can be recovered safely")).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                }
                Button {
                    model.module = .smartScan
                    openMain()
                } label: {
                    Label(L("Review and Clean"), systemImage: "arrow.up.forward.app").frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
    }

    private func reading(_ symbol: String, _ title: String, _ value: String, _ fraction: Double, _ color: Color) -> some View {
        HStack(spacing: Tokens.Spacing.s) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: Tokens.Size.checkbox)
            Text(title).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                .frame(width: Tokens.Size.columnSize, alignment: .leading)
            SizeBar(fraction: fraction, color: color)
            Text(value).font(Tokens.Typography.captionStrong).monospacedDigit()
                .frame(width: Tokens.Size.columnValue, alignment: .trailing)
                .contentTransition(.numericText())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }

    private func openMain() {
        openWindow(id: WindowID.main)
        NSApp.activate(ignoringOtherApps: true)
    }
}
