import CleanCore
import SwiftUI

/// One slice of the sunburst.
private struct Slice: Identifiable {
    let node: DiskNode
    let depth: Int
    let start: Double
    let end: Double
    let family: Int
    var id: String { node.id }
}

private enum SunburstGeometry {
    static let rings = 4
    static let hole = 0.26
    /// Slices thinner than this are not drawn: they would be slivers.
    static let minimumAngle = 0.012

    static func slices(of root: DiskNode) -> [Slice] {
        var result: [Slice] = []
        func add(_ node: DiskNode, depth: Int, start: Double, end: Double, family: Int?) {
            guard depth <= rings, node.size > 0 else { return }
            var cursor = start
            for (index, child) in node.children.enumerated() {
                let span = (end - start) * Double(child.size) / Double(node.size)
                defer { cursor += span }
                guard span >= minimumAngle else { continue }
                let childFamily = family ?? index
                result.append(Slice(node: child, depth: depth, start: cursor, end: cursor + span, family: childFamily))
                if !child.isRemainder { add(child, depth: depth + 1, start: cursor, end: cursor + span, family: childFamily) }
            }
        }
        add(root, depth: 1, start: 0, end: 2 * .pi, family: nil)
        return result
    }

    static func radii(depth: Int, outer: Double) -> (inner: Double, outer: Double) {
        let holeRadius = outer * hole
        let band = (outer - holeRadius) / Double(rings)
        return (holeRadius + band * Double(depth - 1), holeRadius + band * Double(depth))
    }

    static let families: [Color] = [
        AppModule.diskMap.accent, AppModule.systemJunk.accent, AppModule.duplicates.accent, AppModule.developer.accent,
        AppModule.uninstaller.accent, AppModule.startup.accent, AppModule.leftovers.accent, AppModule.largeFiles.accent,
        AppModule.history.accent, AppModule.trash.accent
    ]

    static func color(_ slice: Slice) -> Color {
        if slice.node.isRemainder { return Tokens.Palette.textTertiary.opacity(0.5) }
        let base = families[slice.family % families.count]
        return base.mix(with: .white, by: Double(slice.depth - 1) * 0.14)
    }
}

/// The sunburst, drawn in one canvas. `grow` animates it open from the centre.
private struct SunburstCanvas: View, @preconcurrency Animatable {
    let slices: [Slice]
    let highlighted: String?
    var grow: Double

    var animatableData: Double {
        get { grow }
        set { grow = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let outer = min(size.width, size.height) / 2 - Tokens.Spacing.s
            for slice in slices {
                let radii = SunburstGeometry.radii(depth: slice.depth, outer: outer)
                // Inner rings open first, and every slice sweeps round to its place.
                let delay = Double(slice.depth - 1) * 0.12
                let local = min(1, max(0, (grow - delay) / (1 - delay)))
                guard local > 0 else { continue }
                let inner = radii.inner
                let edge = inner + (radii.outer - inner) * local
                let start = slice.start * local - .pi / 2
                let end = slice.end * local - .pi / 2
                var path = Path()
                path.addArc(center: centre, radius: edge, startAngle: .radians(start), endAngle: .radians(end), clockwise: false)
                path.addArc(center: centre, radius: inner, startAngle: .radians(end), endAngle: .radians(start), clockwise: true)
                path.closeSubpath()
                let isHighlighted = slice.id == highlighted
                context.fill(path, with: .color(SunburstGeometry.color(slice).opacity(highlighted == nil || isHighlighted ? 1 : 0.55)))
                context.stroke(path, with: .color(Tokens.Palette.windowBackground), lineWidth: isHighlighted ? 0.5 : 1.5)
                if isHighlighted {
                    context.stroke(path, with: .color(.white.opacity(0.9)), lineWidth: 2)
                }
            }
        }
    }
}

struct DiskMapView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var highlighted: String?
    @State private var selected: DiskNode?
    @State private var grow = 1.0
    @State private var showsList = false

    private var accent: Color { AppModule.diskMap.accent }
    private var store: DiskMapStore { model.diskMap }

    var body: some View {
        ModulePage(module: .diskMap) {
            if store.phase == .done {
                Picker(L("View"), selection: $showsList) {
                    Image(systemName: "chart.pie.fill").accessibilityLabel(L("Map")).tag(false)
                    Image(systemName: "list.bullet").accessibilityLabel(L("List")).tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityIdentifier("mapMode")
                Button { model.scanDiskMap() } label: { Label(L("Scan Again"), systemImage: "arrow.clockwise") }
                    .buttonStyle(SecondaryButtonStyle())
            }
        } content: {
            switch store.phase {
            case .idle:
                EmptyState(symbol: AppModule.diskMap.symbol, accent: accent, title: AppModule.diskMap.title,
                           message: L("Measures your home folder and draws it as rings: the wider a slice, the more space it takes."),
                           actionTitle: L("Map My Home Folder"), action: { model.scanDiskMap() })
            case .scanning:
                ScanningPanel(progress: store.progress, accent: accent) { store.cancel() }
            case .done:
                if let current = store.current {
                    VStack(spacing: Tokens.Spacing.s) {
                        breadcrumbs
                        HStack(spacing: Tokens.Spacing.l) {
                            if !showsList {
                                sunburst(current).frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            panel(current)
                                .frame(maxWidth: showsList ? .infinity : Tokens.Size.sidePanel + Tokens.Spacing.xxl)
                        }
                        .padding(.horizontal, Tokens.Spacing.xl)
                        .padding(.bottom, Tokens.Spacing.l)
                    }
                }
            }
        } footer: {
            EmptyView()
        }
        .onChange(of: store.current?.id) { animateOpen() }
        .onAppear { if store.phase == .done { animateOpen() } }
    }

    private func animateOpen() {
        selected = nil
        highlighted = nil
        guard !reduceMotion else {
            grow = 1
            return
        }
        grow = 0
        withAnimation(.spring(response: 0.85, dampingFraction: 0.82)) { grow = 1 }
    }

    // MARK: Navigation

    private var breadcrumbs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Tokens.Spacing.xs) {
                ForEach(Array(store.path.enumerated()), id: \.offset) { index, node in
                    if index > 0 {
                        Image(systemName: "chevron.right").font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textTertiary)
                    }
                    Button(index == 0 ? L("Home") : node.name) { store.goBack(to: index) }
                        .buttonStyle(.plain)
                        .font(index == store.path.count - 1 ? Tokens.Typography.bodyStrong : Tokens.Typography.body)
                        .foregroundStyle(index == store.path.count - 1 ? Tokens.Palette.textPrimary : accent)
                        .disabled(index == store.path.count - 1)
                        .accessibilityIdentifier("crumb.\(index)")
                }
            }
            .padding(.horizontal, Tokens.Spacing.xl)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Path"))
    }

    private func open(_ node: DiskNode) {
        guard node.isDirectory, !node.isRemainder, !node.isPackage else {
            selected = node
            return
        }
        Haptics.tap()
        store.open(node, exclusions: model.exclusions)
    }

    // MARK: Sunburst

    private func sunburst(_ current: DiskNode) -> some View {
        let slices = SunburstGeometry.slices(of: current)
        let focus = slices.first { $0.id == highlighted }?.node ?? selected
        return GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                SunburstCanvas(slices: slices, highlighted: highlighted ?? selected?.id, grow: grow)
                VStack(spacing: Tokens.Spacing.xxs) {
                    Text(focus?.isRemainder == true ? L("Smaller items") : (focus?.name ?? (store.path.count > 1 ? current.name : L("Home"))))
                        .font(Tokens.Typography.captionStrong).lineLimit(1).truncationMode(.middle)
                    Text(Fmt.bytes(focus?.size ?? current.size)).font(Tokens.Typography.number).monospacedDigit()
                        .contentTransition(.numericText())
                    if store.path.count > 1, focus == nil {
                        Label(L("Back"), systemImage: "arrow.uturn.backward").font(Tokens.Typography.caption).foregroundStyle(accent)
                    }
                }
                .frame(width: min(size.width, size.height) * SunburstGeometry.hole * 0.9)
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location): highlighted = slice(at: location, in: size, slices)?.id
                case .ended: highlighted = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { value in
                if let hit = slice(at: value.location, in: size, slices) {
                    open(hit.node)
                } else if isInHole(value.location, in: size) {
                    store.goBack(to: store.path.count - 2)
                }
            })
        }
        .accessibilityRepresentation {
            // The same content as a plain list of buttons, for VoiceOver and the keyboard.
            VStack {
                ForEach(current.children) { child in
                    Button { open(child) } label: {
                        Text("\(child.isRemainder ? L("Smaller items") : child.name), \(Fmt.bytes(child.size))")
                    }
                }
            }
        }
        .accessibilityLabel(L("Disk map"))
        .accessibilityIdentifier("sunburst")
    }

    private func isInHole(_ point: CGPoint, in size: CGSize) -> Bool {
        let outer = min(size.width, size.height) / 2 - Tokens.Spacing.s
        return hypot(point.x - size.width / 2, point.y - size.height / 2) < outer * SunburstGeometry.hole
    }

    private func slice(at point: CGPoint, in size: CGSize, _ slices: [Slice]) -> Slice? {
        let dx = point.x - size.width / 2, dy = point.y - size.height / 2
        let distance = hypot(dx, dy)
        let outer = min(size.width, size.height) / 2 - Tokens.Spacing.s
        var angle = atan2(dy, dx) + .pi / 2
        if angle < 0 { angle += 2 * .pi }
        return slices.first { slice in
            let radii = SunburstGeometry.radii(depth: slice.depth, outer: outer)
            return distance >= radii.inner && distance < radii.outer && angle >= slice.start && angle < slice.end
        }
    }

    // MARK: Largest items

    private func panel(_ current: DiskNode) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.s) {
            HStack {
                Text(L("Largest items")).font(Tokens.Typography.bodyStrong)
                Spacer()
                Text(Fmt.bytes(current.size)).font(Tokens.Typography.smallNumber).monospacedDigit()
                    .foregroundStyle(Tokens.Palette.textSecondary)
            }
            List(selection: Binding(get: { selected?.id }, set: { id in selected = current.children.first { $0.id == id } })) {
                ForEach(Array(current.children.enumerated()), id: \.element.id) { index, child in
                    row(child, in: current, family: index)
                        .tag(child.id)
                        .listRowSeparator(.hidden)
                        .listRowBackground(RoundedRectangle(cornerRadius: Tokens.Radius.small, style: .continuous)
                            .fill((highlighted == child.id || selected?.id == child.id) ? accent.opacity(Tokens.Opacity.tint) : .clear))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .onKeyPress(.return) {
                guard let selected else { return .ignored }
                open(selected)
                return .handled
            }
            .accessibilityIdentifier("mapList")

            if let selected, !selected.isRemainder {
                HStack(spacing: Tokens.Spacing.s) {
                    Button { SystemLinks.reveal(selected.url) } label: { Label(L("Show in Finder"), systemImage: "folder") }
                        .buttonStyle(SecondaryButtonStyle())
                    if model.canRemoveFromMap(selected.url) {
                        Button { model.requestRemovalFromMap(selected) } label: { Label(L("Move to Trash…"), systemImage: "trash") }
                            .buttonStyle(SecondaryButtonStyle())
                            .accessibilityIdentifier("mapTrash")
                    } else {
                        Pill(text: L("Protected"), symbol: "lock.fill", color: Tokens.Palette.textTertiary)
                            .help(L("This location is protected: it can be shown, not removed."))
                    }
                }
                .transition(.opacity)
            }
        }
        .card(padding: Tokens.Spacing.m)
    }

    private func row(_ child: DiskNode, in current: DiskNode, family: Int) -> some View {
        let color = child.isRemainder ? Tokens.Palette.textTertiary : SunburstGeometry.families[family % SunburstGeometry.families.count]
        return HStack(spacing: Tokens.Spacing.s) {
            Image(systemName: child.isRemainder ? "ellipsis.circle.fill" : (child.isDirectory && !child.isPackage ? "folder.fill" : "doc.fill"))
                .foregroundStyle(color)
                .frame(width: Tokens.Size.checkbox)
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                Text(child.isRemainder ? L("Smaller items") : child.name).font(Tokens.Typography.body).lineLimit(1)
                    .truncationMode(.middle)
                SizeBar(fraction: current.size > 0 ? Double(child.size) / Double(current.size) : 0, color: color)
            }
            Text(Fmt.bytes(child.size)).font(Tokens.Typography.caption).monospacedDigit()
                .frame(width: Tokens.Size.columnValue, alignment: .trailing)
            if child.isDirectory, !child.isRemainder, !child.isPackage {
                Button { open(child) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.plain)
                    .foregroundStyle(Tokens.Palette.textTertiary)
                    .accessibilityLabel(L("Open %@", child.name))
            }
        }
        .padding(.vertical, Tokens.Spacing.xxs)
        .contentShape(Rectangle())
        .onHover { highlighted = $0 ? child.id : (highlighted == child.id ? nil : highlighted) }
        .onTapGesture(count: 2) { open(child) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(child.isRemainder ? L("Smaller items") : child.name), \(Fmt.bytes(child.size))")
    }
}
