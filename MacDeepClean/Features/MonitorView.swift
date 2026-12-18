import Charts
import SwiftUI

/// Live readings of the Mac. The app shows what macOS reports and changes none of it.
struct MonitorView: View {
    @Environment(AppModel.self) private var model
    @State private var appeared = false

    private var accent: Color { AppModule.monitor.accent }
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: Tokens.Size.monitorCard), spacing: Tokens.Spacing.m, alignment: .top)]
    }

    var body: some View {
        let monitor = model.monitor
        ModulePage(module: .monitor) {
            Button(L("Open Activity Monitor")) { SystemLinks.openActivityMonitor() }
                .buttonStyle(SecondaryButtonStyle())
                .help(L("Activity Monitor shows which apps are using the processor and the memory."))
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Spacing.m) {
                    LazyVGrid(columns: columns, spacing: Tokens.Spacing.m) {
                        processor(monitor).cascade(index: 0, visible: appeared)
                        memory(monitor).cascade(index: 1, visible: appeared)
                        disk(monitor).cascade(index: 2, visible: appeared)
                        if let level = monitor.batteryLevel { battery(monitor, level: level).cascade(index: 3, visible: appeared) }
                        thisMac(monitor).cascade(index: 4, visible: appeared)
                    }
                    InfoBanner(symbol: "info.circle.fill",
                               text: L("macOS manages memory and the processor by itself. MacDeepClean shows these readings and does not try to change them."),
                               color: accent)
                }
                .padding(.horizontal, Tokens.Spacing.xl)
                .padding(.bottom, Tokens.Spacing.xl)
            }
        } footer: {
            EmptyView()
        }
        .onAppear { appeared = true }
    }

    // MARK: Cards

    private func processor(_ monitor: SystemMonitor) -> some View {
        MonitorCard(symbol: "cpu.fill", title: L("Processor"), color: Tokens.Palette.violet,
                    value: monitor.cpuLoad.map(Fmt.percent) ?? "—", detail: L("%lld cores", monitor.coreCount)) {
            LoadChart(samples: monitor.history, value: \.cpu, color: Tokens.Palette.violet, label: L("Processor"))
        }
    }

    private func memory(_ monitor: SystemMonitor) -> some View {
        MonitorCard(symbol: "memorychip.fill", title: L("Memory"), color: pressureColor(monitor.memoryPressure),
                    value: Fmt.percent(monitor.memoryUsedFraction),
                    detail: L("%@ of %@", Fmt.bytes(monitor.memoryUsed), Fmt.bytes(monitor.memoryTotal)),
                    pill: (pressureText(monitor.memoryPressure), pressureSymbol(monitor.memoryPressure))) {
            LoadChart(samples: monitor.history, value: \.memory, color: pressureColor(monitor.memoryPressure), label: L("Memory"))
        }
    }

    private func disk(_ monitor: SystemMonitor) -> some View {
        MonitorCard(symbol: "internaldrive.fill", title: L("Startup disk"), color: Tokens.Palette.cyan,
                    value: Fmt.bytes(monitor.diskFree), detail: L("free of %@", Fmt.bytes(monitor.diskTotal))) {
            VStack(alignment: .leading, spacing: Tokens.Spacing.m) {
                SizeBar(fraction: monitor.diskUsedFraction, color: Tokens.Palette.cyan)
                    .accessibilityLabel(L("Used"))
                    .accessibilityValue(Fmt.percent(monitor.diskUsedFraction))
                HStack {
                    Text(L("%@ used", Fmt.bytes(monitor.diskUsed))).font(Tokens.Typography.caption)
                        .foregroundStyle(Tokens.Palette.textSecondary)
                    Spacer()
                    Button(L("Storage Settings")) { SystemLinks.openStorageSettings() }
                        .buttonStyle(.link)
                        .help(L("Opens System Settings › General › Storage."))
                }
                Button(L("See What Takes Up Space")) { model.module = .diskMap }
                    .buttonStyle(SecondaryButtonStyle())
            }
            .frame(height: Tokens.Size.monitorChart, alignment: .top)
        }
    }

    private func battery(_ monitor: SystemMonitor, level: Double) -> some View {
        MonitorCard(symbol: monitor.batteryCharging ? "battery.100.bolt" : "battery.75", title: L("Battery"),
                    color: Tokens.Palette.safe, value: Fmt.percent(level),
                    detail: monitor.batteryCharging ? L("charging") : L("on battery")) {
            VStack(alignment: .leading, spacing: Tokens.Spacing.m) {
                SizeBar(fraction: level, color: Tokens.Palette.safe)
                    .accessibilityHidden(true)
                row(L("Low Power Mode"), monitor.lowPowerMode ? L("On") : L("Off"))
            }
            .frame(height: Tokens.Size.monitorChart, alignment: .top)
        }
    }

    private func thisMac(_ monitor: SystemMonitor) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.m) {
            HStack(spacing: Tokens.Spacing.m) {
                IconBadge(symbol: "desktopcomputer", color: accent, size: Tokens.Size.rowIcon)
                Text(L("This Mac")).font(Tokens.Typography.bodyStrong)
            }
            // Sample-data mode is what gets shown to other people, so the Mac's own name stays out of it.
            if !monitor.computerName.isEmpty, !model.isDemo { row(L("Name"), monitor.computerName) }
            row(L("macOS"), monitor.systemVersion)
            row(L("Running for"), monitor.startedAt.map(Fmt.duration(since:)) ?? L("Unavailable"))
            row(L("Temperature state"), thermalText(monitor.thermalState))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
            Spacer(minLength: Tokens.Spacing.m)
            Text(value).font(Tokens.Typography.caption).monospacedDigit().multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Words

    private func pressureText(_ pressure: SystemMonitor.MemoryPressure) -> String {
        switch pressure {
        case .normal: L("pressure normal")
        case .elevated: L("pressure elevated")
        case .high: L("pressure high")
        }
    }

    private func pressureSymbol(_ pressure: SystemMonitor.MemoryPressure) -> String {
        switch pressure {
        case .normal: "checkmark.circle.fill"
        case .elevated: "exclamationmark.circle.fill"
        case .high: "exclamationmark.triangle.fill"
        }
    }

    private func pressureColor(_ pressure: SystemMonitor.MemoryPressure) -> Color {
        switch pressure {
        case .normal: Tokens.Palette.safe
        case .elevated: Tokens.Palette.review
        case .high: Tokens.Palette.danger
        }
    }

    private func thermalText(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: L("Normal")
        case .fair: L("Slightly raised")
        case .serious: L("High")
        case .critical: L("Very high")
        @unknown default: L("Unavailable")
        }
    }
}

/// One reading: its name, the current value in large type, and a chart or bar below.
private struct MonitorCard<Content: View>: View {
    let symbol: String
    let title: String
    let color: Color
    let value: String
    let detail: String
    var pill: (text: String, symbol: String)?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.m) {
            HStack(spacing: Tokens.Spacing.m) {
                IconBadge(symbol: symbol, color: color, size: Tokens.Size.rowIcon)
                Text(title).font(Tokens.Typography.bodyStrong)
                Spacer(minLength: 0)
                if let pill { Pill(text: pill.text, symbol: pill.symbol, color: color) }
            }
            HStack(alignment: .firstTextBaseline, spacing: Tokens.Spacing.s) {
                Text(value).font(Tokens.Typography.bigNumber).monospacedDigit().lineLimit(1)
                    .contentTransition(.numericText())
                    .animation(Tokens.Motion.snappy, value: value)
                Text(detail).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary).lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue("\(value), \(detail)")
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// The last two minutes of a reading, from 0 to 100%.
private struct LoadChart: View {
    let samples: [SystemMonitor.Sample]
    let value: KeyPath<SystemMonitor.Sample, Double>
    let color: Color
    let label: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let last = samples.last?.id ?? 0
        Chart(samples) { sample in
            AreaMark(x: .value("t", sample.id), y: .value(label, sample[keyPath: value] * 100))
                .interpolationMethod(.monotone)
                .foregroundStyle(LinearGradient(colors: [color.opacity(Tokens.Opacity.tintStrong), color.opacity(0)],
                                                startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("t", sample.id), y: .value(label, sample[keyPath: value] * 100))
                .interpolationMethod(.monotone)
                .foregroundStyle(color)
        }
        .chartXScale(domain: (last - SystemMonitor.historyLength + 1)...max(last, 1))
        .chartYScale(domain: 0...100)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(values: [0, 50, 100]) { mark in
                AxisGridLine()
                AxisValueLabel {
                    if let percent = mark.as(Double.self) { Text(Fmt.percent(percent / 100)) }
                }
            }
        }
        .frame(height: Tokens.Size.monitorChart)
        .animation(reduceMotion ? nil : Tokens.Motion.ease, value: last)
        .accessibilityLabel(L("%@, last two minutes", label))
        .accessibilityValue(samples.last.map { Fmt.percent($0[keyPath: value]) } ?? "—")
    }
}
