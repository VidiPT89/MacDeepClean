import CleanCore
import SwiftUI

/// The home screen: live readings of the Mac, one big button, and what the scan found.
struct SmartScanView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cardsVisible = false

    private var categories: [CleanCategory] { AppSettings.smartCategories.filter(model.settings.smartCategories.contains) }

    var body: some View {
        ModulePage(module: .smartScan) {
            if model.smartPhase == .done {
                Button { model.runSmartScan() } label: { Label(L("Scan Again"), systemImage: "arrow.clockwise") }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("rescanButton")
            }
        } content: {
            ScrollView {
                VStack(spacing: Tokens.Spacing.xl) {
                    DashboardRow()
                    switch model.smartPhase {
                    case .idle: idle
                    case .scanning: scanning
                    case .done: results
                    }
                }
                .padding(.horizontal, Tokens.Spacing.xl)
                .padding(.bottom, Tokens.Spacing.xl)
                .frame(maxWidth: .infinity)
            }
        } footer: {
            if model.smartPhase == .done, !model.smartItems.isEmpty {
                SelectionBar(count: model.smartSelected.count, bytes: model.smartSelected.reduce(0) { $0 + $1.size },
                             accent: AppModule.smartScan.accent, actionTitle: L("Clean…")) {
                    model.requestClean(model.smartSelected, module: .smartScan)
                }
            }
        }
        .animation(Tokens.Motion.adaptive(Tokens.Motion.spring, reduceMotion: reduceMotion), value: model.smartPhase)
    }

    // MARK: Idle

    private var idle: some View {
        VStack(spacing: Tokens.Spacing.m) {
            ScanOrb(mode: .idle, accent: AppModule.smartScan.accent, title: L("Scan")) { model.runSmartScan() }
            Text(L("Checks caches, logs, browser data and developer files. Nothing is removed until you say so."))
                .font(Tokens.Typography.body)
                .foregroundStyle(Tokens.Palette.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: Tokens.Size.text)
            HealthList()
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    // MARK: Scanning

    private var scanning: some View {
        VStack(spacing: Tokens.Spacing.m) {
            ScanOrb(mode: .scanning(model.smartFraction), accent: AppModule.smartScan.accent,
                    title: Fmt.percent(model.smartFraction), subtitle: L("Analysing…")) {}
            VStack(spacing: Tokens.Spacing.xs) {
                ByteCounter(value: model.smartBytesFound, font: Tokens.Typography.hero)
                    .foregroundStyle(Tokens.Palette.brandGradient)
                    .accessibilityIdentifier("foundBytes")
                Text(L("found so far")).font(Tokens.Typography.body).foregroundStyle(Tokens.Palette.textSecondary)
            }
            FlowLayout(spacing: Tokens.Spacing.s) {
                ForEach(categories, id: \.self) { category in
                    let finished = store(for: category).hasResults
                    Pill(text: category.title, symbol: finished ? "checkmark.circle.fill" : category.symbol,
                         color: finished ? category.accent : Tokens.Palette.textTertiary)
                        .opacity(finished ? 1 : 0.6)
                        .scaleEffect(finished && !reduceMotion ? 1.04 : 1)
                        .animation(Tokens.Motion.adaptive(Tokens.Motion.bouncy, reduceMotion: reduceMotion), value: finished)
                }
            }
            .frame(maxWidth: Tokens.Size.wideText)
            Text(model.smartCurrentPath.isEmpty ? " " : model.smartCurrentPath)
                .font(Tokens.Typography.mono).foregroundStyle(Tokens.Palette.textTertiary)
                .lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: Tokens.Size.wideText)
            Button(L("Stop")) { model.stopSmartScan() }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("stopButton")
        }
        .transition(.opacity)
    }

    private func store(for category: CleanCategory) -> ScanStore {
        category.module == .developer ? model.developer : model.junk
    }

    // MARK: Results

    private var results: some View {
        let found = categories.compactMap { category -> (CleanCategory, [CleanItem])? in
            let items = model.smartItems.filter { $0.category == category }
            return items.isEmpty ? nil : (category, items)
        }
        return VStack(spacing: Tokens.Spacing.l) {
            if found.isEmpty {
                EmptyState(symbol: "checkmark.seal.fill", accent: Tokens.Palette.safe, title: L("Your Mac is clean"),
                           message: L("The scan found nothing to remove."))
                    .frame(minHeight: Tokens.Size.panel)
            } else {
                VStack(spacing: Tokens.Spacing.xs) {
                    ByteCounter(value: model.recoverableBytes, font: Tokens.Typography.hero)
                        .foregroundStyle(Tokens.Palette.brandGradient)
                        .accessibilityIdentifier("recoverableBytes")
                    Text(L("can be recovered safely")).font(Tokens.Typography.heading)
                        .foregroundStyle(Tokens.Palette.textSecondary)
                    Text(L("%@ found in total. Items marked Review are not selected.", Fmt.bytes(model.smartItems.reduce(0) { $0 + $1.size })))
                        .font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textTertiary)
                }
                .padding(.top, Tokens.Spacing.s)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: Tokens.Spacing.m)], spacing: Tokens.Spacing.m) {
                    ForEach(Array(found.enumerated()), id: \.element.0) { index, entry in
                        CategoryCard(category: entry.0, items: entry.1, store: store(for: entry.0))
                            .cascade(index: index, visible: cardsVisible)
                    }
                    if model.trash.totalBytes > 0 {
                        TrashCard(bytes: model.trash.totalBytes, count: model.trash.items.count)
                            .cascade(index: found.count, visible: cardsVisible)
                    }
                }

                Button { model.module = model.junk.items.isEmpty ? .developer : .systemJunk } label: {
                    Label(L("Review Details"), systemImage: "list.bullet.indent")
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("reviewDetails")
            }
        }
        .onAppear { cardsVisible = true }
        .onDisappear { cardsVisible = false }
        .transition(.opacity)
    }
}

/// One category found by Smart Scan: tick it to include it, click it to see every item.
private struct CategoryCard: View {
    @Environment(AppModel.self) private var model
    let category: CleanCategory
    let items: [CleanItem]
    let store: ScanStore

    private var bytes: Int64 { items.reduce(0) { $0 + $1.size } }
    private var selectable: [CleanItem] { items.filter { !$0.ownerIsRunning } }
    private var state: CheckState {
        let ticked = selectable.filter { store.selection.contains($0.id) }.count
        return ticked == 0 ? .off : (ticked == selectable.count ? .on : .mixed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.m) {
            HStack(spacing: Tokens.Spacing.s) {
                IconBadge(symbol: category.symbol, color: category.accent, size: Tokens.Size.rowIcon + Tokens.Spacing.xs)
                Spacer()
                if items.contains(where: { $0.safety != .safe }) { SafetyBadge(level: .review) }
                TriStateCheckbox(state: state, color: category.accent, label: L("Include %@", category.title)) {
                    store.setSelected(selectable.map(\.id), state != .on)
                }
                .accessibilityIdentifier("card.check.\(category.rawValue)")
            }
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                Text(category.title).font(Tokens.Typography.bodyStrong).foregroundStyle(Tokens.Palette.textPrimary)
                Text(Fmt.items(items.count)).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                    .monospacedDigit()
            }
            ByteCounter(value: bytes, font: Tokens.Typography.number).foregroundStyle(category.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(interactive: true, tint: category.accent)
        .contentShape(Rectangle())
        .onTapGesture { model.module = category.module.appModule }
        .help(category.explanation)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(category.title), \(Fmt.bytes(bytes))")
        .accessibilityIdentifier("card.\(category.rawValue)")
    }
}

private struct TrashCard: View {
    @Environment(AppModel.self) private var model
    let bytes: Int64
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.m) {
            HStack {
                IconBadge(symbol: AppModule.trash.symbol, color: AppModule.trash.accent, size: Tokens.Size.rowIcon + Tokens.Spacing.xs)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Tokens.Palette.textTertiary)
            }
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                Text(L("In the Trash")).font(Tokens.Typography.bodyStrong)
                Text(Fmt.items(count)).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
            }
            ByteCounter(value: bytes, font: Tokens.Typography.number).foregroundStyle(AppModule.trash.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(interactive: true, tint: AppModule.trash.accent)
        .contentShape(Rectangle())
        .onTapGesture { model.module = .trash }
        .help(L("Open the Trash tool to empty it."))
        .accessibilityElement(children: .combine)
    }
}

// MARK: Dashboard

/// Disk, memory, processor and battery, read from the system and updated as they change.
struct DashboardRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let monitor = model.monitor
        HStack(spacing: Tokens.Spacing.m) {
            DiskTile(used: monitor.diskUsed, free: monitor.diskFree, total: monitor.diskTotal,
                     recoverable: model.smartPhase == .done && !model.isDemo ? model.recoverableBytes : 0)
            StatTile(symbol: "memorychip.fill", title: L("Memory"), value: Fmt.percent(monitor.memoryUsedFraction),
                     detail: pressureText(monitor.memoryPressure), fraction: monitor.memoryUsedFraction,
                     color: pressureColor(monitor.memoryPressure))
            StatTile(symbol: "cpu.fill", title: L("Processor"), value: monitor.cpuLoad.map(Fmt.percent) ?? "—",
                     detail: L("in use"), fraction: monitor.cpuLoad ?? 0, color: Tokens.Palette.violet)
            if let level = monitor.batteryLevel {
                StatTile(symbol: monitor.batteryCharging ? "battery.100.bolt" : "battery.75", title: L("Battery"),
                         value: Fmt.percent(level), detail: monitor.batteryCharging ? L("charging") : L("on battery"),
                         fraction: level, color: Tokens.Palette.safe)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func pressureText(_ pressure: SystemMonitor.MemoryPressure) -> String {
        switch pressure {
        case .normal: L("pressure normal")
        case .elevated: L("pressure elevated")
        case .high: L("pressure high")
        }
    }

    private func pressureColor(_ pressure: SystemMonitor.MemoryPressure) -> Color {
        switch pressure {
        case .normal: Tokens.Palette.safe
        case .elevated: Tokens.Palette.review
        case .high: Tokens.Palette.danger
        }
    }
}

private struct StatTile: View {
    let symbol: String
    let title: String
    let value: String
    let detail: String
    let fraction: Double
    let color: Color

    var body: some View {
        HStack(spacing: Tokens.Spacing.m) {
            ZStack {
                RingProgress(fraction: fraction, color: color, lineWidth: Tokens.Spacing.xs + 1)
                Image(systemName: symbol).font(Tokens.Typography.body).foregroundStyle(color)
            }
            .frame(width: Tokens.Size.gauge, height: Tokens.Size.gauge)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary).lineLimit(1)
                Text(value).font(Tokens.Typography.number).monospacedDigit().lineLimit(1)
                    .contentTransition(.numericText())
                    .animation(Tokens.Motion.snappy, value: value)
                Text(detail).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textTertiary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card(padding: Tokens.Spacing.m)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(value), \(detail)")
    }
}

private struct DiskTile: View {
    let used: Int64
    let free: Int64
    let total: Int64
    let recoverable: Int64
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
    private var recoverableFraction: Double { total > 0 ? min(usedFraction, Double(recoverable) / Double(total)) : 0 }

    var body: some View {
        HStack(spacing: Tokens.Spacing.m) {
            ZStack {
                Circle().stroke(Tokens.Palette.cyan.opacity(Tokens.Opacity.tint), lineWidth: Tokens.Spacing.s)
                Circle().trim(from: 0, to: max(0.001, usedFraction))
                    .stroke(Tokens.Palette.brandGradient, style: StrokeStyle(lineWidth: Tokens.Spacing.s, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                // The slice that a cleanup would give back.
                Circle().trim(from: max(0, usedFraction - recoverableFraction), to: max(0.001, usedFraction))
                    .stroke(Tokens.Palette.safe, style: StrokeStyle(lineWidth: Tokens.Spacing.s, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .opacity(recoverable > 0 ? 1 : 0)
                Text(Fmt.percent(usedFraction)).font(Tokens.Typography.smallNumber).monospacedDigit()
            }
            .frame(width: Tokens.Size.diskGauge, height: Tokens.Size.diskGauge)
            .animation(Tokens.Motion.adaptive(Tokens.Motion.spring, reduceMotion: reduceMotion), value: usedFraction)
            .animation(Tokens.Motion.adaptive(Tokens.Motion.spring, reduceMotion: reduceMotion), value: recoverableFraction)

            VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                Text(L("Disk")).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                Text(L("%@ free", Fmt.bytes(free))).font(Tokens.Typography.number).monospacedDigit().lineLimit(1)
                Text(L("%@ used of %@", Fmt.bytes(used), Fmt.bytes(total)))
                    .font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textTertiary).monospacedDigit().lineLimit(1)
                if recoverable > 0 {
                    Text(L("%@ recoverable", Fmt.bytes(recoverable)))
                        .font(Tokens.Typography.captionStrong).foregroundStyle(Tokens.Palette.safe).monospacedDigit()
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .frame(maxHeight: .infinity)
        .card(padding: Tokens.Spacing.m)
        .layoutPriority(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Disk"))
        .accessibilityValue(L("%@ used of %@", Fmt.bytes(used), Fmt.bytes(total)))
    }
}

/// Plain, true sentences about the state of the Mac.
struct HealthList: View {
    @Environment(AppModel.self) private var model

    private var lines: [(symbol: String, color: Color, text: String)] {
        var result: [(String, Color, String)] = []
        let monitor = model.monitor
        if monitor.diskTotal > 0 {
            let fraction = monitor.diskUsedFraction
            let color = fraction > 0.9 ? Tokens.Palette.danger : (fraction > 0.8 ? Tokens.Palette.review : Tokens.Palette.safe)
            result.append(("internaldrive.fill", color, L("The disk is %@ full.", Fmt.percent(fraction))))
        }
        if model.smartPhase == .done, model.recoverableBytes > 0 {
            result.append(("sparkles", Tokens.Palette.cyan, L("You have %@ that can be recovered.", Fmt.bytes(model.recoverableBytes))))
        }
        switch monitor.memoryPressure {
        case .normal: result.append(("memorychip.fill", Tokens.Palette.safe, L("Memory pressure is normal.")))
        case .elevated: result.append(("memorychip.fill", Tokens.Palette.review, L("Memory pressure is elevated. Closing apps you are not using helps.")))
        case .high: result.append(("memorychip.fill", Tokens.Palette.danger, L("Memory pressure is high. Closing apps you are not using helps.")))
        }
        if let last = model.history.first {
            result.append(("clock.arrow.circlepath", Tokens.Palette.textSecondary,
                           L("Last cleanup: %@, %@ recovered.", Fmt.relative(last.date), Fmt.bytes(last.bytesFreed))))
        } else {
            result.append(("clock.arrow.circlepath", Tokens.Palette.textSecondary, L("No cleanup has been run yet.")))
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.s) {
            Text(L("Mac Health")).font(Tokens.Typography.captionStrong).foregroundStyle(Tokens.Palette.textSecondary)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(spacing: Tokens.Spacing.s) {
                    Image(systemName: line.symbol).foregroundStyle(line.color).frame(width: Tokens.Size.checkbox)
                    Text(line.text).font(Tokens.Typography.body).foregroundStyle(Tokens.Palette.textPrimary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: Tokens.Size.text, alignment: .leading)
        .card(padding: Tokens.Spacing.m)
        .accessibilityIdentifier("healthList")
    }
}

/// Lays children out in rows, wrapping to the next row when one is full.
struct FlowLayout: Layout {
    var spacing: CGFloat
    var centred = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX + (centred ? (bounds.width - row.width) / 2 : 0)
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [(indices: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(indices: [Int], width: CGFloat, height: CGFloat)] = []
        var current: (indices: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = ([index], size.width, size.height)
            } else {
                current = (current.indices + [index], needed, max(current.height, size.height))
            }
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
