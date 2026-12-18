import AppKit
import CleanCore
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// Icons and names of files and of the apps that own them, looked up once and remembered.
@MainActor
enum AppIcons {
    private static let cache = NSCache<NSString, NSImage>()
    private static var names: [String: String] = [:]
    private static var missing = Set<String>()

    static func icon(forFile url: URL) -> NSImage {
        let key = url.path as NSString
        if let cached = cache.object(forKey: key) { return cached }
        var image = NSWorkspace.shared.icon(forFile: url.path)
        if url.pathExtension.lowercased() == "app", let info = Bundle(url: url)?.infoDictionary,
           info["CFBundleIconFile"] == nil, info["CFBundleIconName"] == nil {
            // An app that ships no icon of its own gets the standard one, not an empty square.
            image = NSWorkspace.shared.icon(for: .applicationBundle)
        }
        cache.setObject(image, forKey: key)
        return image
    }

    static func appURL(forBundleID id: String) -> URL? {
        guard !missing.contains(id) else { return nil }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return url }
        missing.insert(id)
        return nil
    }

    static func name(forBundleID id: String) -> String? {
        if let name = names[id] { return name }
        guard let url = appURL(forBundleID: id) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        names[id] = name
        return name
    }

    /// The owning app's icon when the item is named after it, otherwise the file's own icon.
    static func icon(for item: CleanItem) -> NSImage {
        if item.category != .leftovers, let owner = item.ownerBundleID, item.kind != .appBundle,
           let app = appURL(forBundleID: owner) {
            return icon(forFile: app)
        }
        return icon(forFile: item.url)
    }
}

enum ItemSort: String, CaseIterable, Identifiable {
    case size, name, date
    var id: String { rawValue }

    @MainActor var title: String {
        switch self {
        case .size: L("Size")
        case .name: L("Name")
        case .date: L("Date")
        }
    }

    @MainActor func sorted(_ items: [CleanItem]) -> [CleanItem] {
        switch self {
        case .size: items.sorted { $0.size > $1.size }
        case .name: items.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        case .date: items.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        }
    }
}

/// The detail list every cleaning tool uses: categories that open and close, checkboxes with three
/// states, sorting, search, and Show in Finder, Quick Look and Add to Exclusions on each item.
struct ItemListView: View {
    @Environment(AppModel.self) private var model
    let store: ScanStore
    let accent: Color
    var allowsExclusion = true
    /// Narrows what is listed (the large files tool filters by size, age and type).
    var filter: ((CleanItem) -> Bool)?

    @State private var search = ""
    @State private var sort: ItemSort = .size
    @State private var collapsed = Set<CleanCategory>()
    @State private var preview: URL?
    @State private var appeared = false

    private struct Group: Identifiable {
        let category: CleanCategory
        let items: [CleanItem]
        var id: String { category.rawValue }
        var bytes: Int64 { items.reduce(0) { $0 + $1.size } }
    }

    private var groups: [Group] {
        let query = search.trimmingCharacters(in: .whitespaces)
        let source = filter.map { store.items.filter($0) } ?? store.items
        let visible = query.isEmpty ? source : source.filter {
            $0.displayName.localizedCaseInsensitiveContains(query) || $0.url.path.localizedCaseInsensitiveContains(query)
        }
        return CleanCategory.allCases.compactMap { category in
            let items = visible.filter { $0.category == category }
            return items.isEmpty ? nil : Group(category: category, items: sort.sorted(items))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            controls
            List {
                ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                    Section {
                        if !collapsed.contains(group.category) {
                            ForEach(group.items) { item in
                                row(item)
                                    .listRowSeparator(.hidden)
                                    .listRowBackground(Color.clear)
                                    .listRowInsets(EdgeInsets(top: Tokens.Spacing.xxs, leading: Tokens.Spacing.xxl,
                                                              bottom: Tokens.Spacing.xxs, trailing: Tokens.Spacing.l))
                            }
                        }
                    } header: {
                        header(group).cascade(index: index, visible: appeared)
                    }
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .accessibilityIdentifier("itemList")
        }
        .quickLookPreview($preview)
        .onAppear { appeared = true }
    }

    private var controls: some View {
        HStack(spacing: Tokens.Spacing.m) {
            TriStateCheckbox(state: state(of: listed), color: accent, label: L("Select all")) {
                toggle(listed)
            }
            Text(L("Select all")).font(Tokens.Typography.body).foregroundStyle(Tokens.Palette.textSecondary)
            Spacer()
            Picker(L("Sort by"), selection: $sort) {
                ForEach(ItemSort.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .accessibilityIdentifier("sortPicker")
            SearchField(text: $search, prompt: L("Search"))
        }
        .padding(.horizontal, Tokens.Spacing.xl)
        .padding(.vertical, Tokens.Spacing.s)
    }

    // MARK: Selection

    private var listed: [CleanItem] { groups.flatMap(\.items) }

    private func selectable(_ items: [CleanItem]) -> [CleanItem] {
        items.filter { !$0.ownerIsRunning }
    }

    private func state(of items: [CleanItem]) -> CheckState {
        let candidates = selectable(items)
        let ticked = candidates.filter { store.selection.contains($0.id) }.count
        if ticked == 0 { return .off }
        return ticked == candidates.count ? .on : .mixed
    }

    private func toggle(_ items: [CleanItem]) {
        let candidates = selectable(items)
        store.setSelected(candidates.map(\.id), state(of: items) != .on)
    }

    // MARK: Rows

    private func header(_ group: Group) -> some View {
        let isCollapsed = collapsed.contains(group.category)
        return HStack(spacing: Tokens.Spacing.m) {
            Button {
                withAnimation(Tokens.Motion.snappy) {
                    if isCollapsed { collapsed.remove(group.category) } else { collapsed.insert(group.category) }
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(Tokens.Typography.captionStrong)
                    .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                    .frame(width: Tokens.Size.checkbox, height: Tokens.Size.checkbox)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isCollapsed ? L("Expand %@", group.category.title) : L("Collapse %@", group.category.title))

            TriStateCheckbox(state: state(of: group.items), color: accent, label: group.category.title) {
                toggle(group.items)
            }
            .accessibilityIdentifier("group.\(group.category.rawValue)")
            IconBadge(symbol: group.category.symbol, color: group.category.accent, size: Tokens.Size.rowIcon)
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                Text(group.category.title).font(Tokens.Typography.bodyStrong).foregroundStyle(Tokens.Palette.textPrimary)
                Text(group.category.explanation).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                    .lineLimit(2)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: Tokens.Spacing.xxs) {
                Text(Fmt.bytes(group.bytes)).font(Tokens.Typography.smallNumber).monospacedDigit()
                    .foregroundStyle(Tokens.Palette.textPrimary)
                Text(Fmt.items(group.items.count)).font(Tokens.Typography.caption).monospacedDigit()
                    .foregroundStyle(Tokens.Palette.textSecondary)
            }
        }
        .padding(.vertical, Tokens.Spacing.s)
        .padding(.horizontal, Tokens.Spacing.s)
        .textCase(nil)
    }

    private func row(_ item: CleanItem) -> some View {
        let ticked = store.selection.contains(item.id)
        return HStack(spacing: Tokens.Spacing.m) {
            TriStateCheckbox(state: ticked ? .on : .off, color: accent, label: item.displayName) {
                store.setSelected([item.id], !ticked)
            }
            .disabled(item.ownerIsRunning)
            .opacity(item.ownerIsRunning ? Tokens.Opacity.disabled : 1)
            .accessibilityIdentifier("check.\(item.name)")
            Image(nsImage: AppIcons.icon(for: item))
                .resizable()
                .frame(width: Tokens.Size.rowIcon, height: Tokens.Size.rowIcon)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                Text(item.displayName).font(Tokens.Typography.body).foregroundStyle(Tokens.Palette.textPrimary)
                    .lineLimit(1).truncationMode(.middle)
                if let secondary = item.secondaryText {
                    Text(secondary).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textTertiary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: Tokens.Spacing.s)
            if item.ownerIsRunning {
                Pill(text: L("Close the app to clean"), symbol: "app.badge", color: Tokens.Palette.review)
            }
            if item.safety != .safe { SafetyBadge(level: item.safety) }
            Text(Fmt.date(item.modified))
                .font(Tokens.Typography.caption).monospacedDigit()
                .foregroundStyle(Tokens.Palette.textTertiary)
                .frame(width: Tokens.Size.columnDate, alignment: .trailing)
            Text(Fmt.bytes(item.size))
                .font(Tokens.Typography.smallNumber).monospacedDigit()
                .foregroundStyle(Tokens.Palette.textPrimary)
                .frame(width: Tokens.Size.columnSize, alignment: .trailing)
        }
        .padding(.vertical, Tokens.Spacing.xs)
        .contentShape(Rectangle())
        .help(item.url.path)
        .contextMenu { ItemActions(item: item, preview: $preview, allowsExclusion: allowsExclusion) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("row.\(item.name)")
    }
}

/// What can be done with any listed item, besides ticking it.
struct ItemActions: View {
    @Environment(AppModel.self) private var model
    let item: CleanItem
    @Binding var preview: URL?
    var allowsExclusion = true

    var body: some View {
        Button(L("Show in Finder")) { SystemLinks.reveal(item.url) }
        Button(L("Quick Look")) { preview = item.url }
        if allowsExclusion {
            Divider()
            Button(L("Add to Exclusions")) { model.exclude(item.url) }
        }
    }
}

/// A list tool from start to finish: invitation to scan, progress, results and the bar to clean them.
struct ScanModuleView<Banner: View>: View {
    @Environment(AppModel.self) private var model
    let module: AppModule
    let store: ScanStore
    let emptyTitle: String
    let emptyMessage: String
    var cleanTitle: String = L("Clean…")
    var isDestructive = false
    var allowsExclusion = true
    let scan: () -> Void
    let clean: ([CleanItem]) -> Void
    @ViewBuilder var banner: Banner

    var body: some View {
        ModulePage(module: module) {
            if store.hasResults {
                Button { scan() } label: { Label(L("Scan Again"), systemImage: "arrow.clockwise") }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("rescanButton")
            }
        } content: {
            switch store.phase {
            case .idle:
                EmptyState(symbol: module.symbol, accent: module.accent, title: module.title, message: module.subtitle,
                           actionTitle: L("Scan"), action: scan)
            case .scanning:
                ScanningPanel(progress: store.progress, accent: module.accent) { store.cancel() }
            case .done:
                if store.items.isEmpty {
                    EmptyState(symbol: "checkmark.seal.fill", accent: module.accent, title: emptyTitle, message: emptyMessage,
                               actionTitle: L("Scan Again"), action: scan)
                } else {
                    VStack(spacing: 0) {
                        banner.padding(.horizontal, Tokens.Spacing.xl)
                        ItemListView(store: store, accent: module.accent, allowsExclusion: allowsExclusion)
                    }
                }
            }
        } footer: {
            if store.hasResults, !store.items.isEmpty {
                SelectionBar(count: store.selectedItems.count, bytes: store.selectedBytes, accent: module.accent,
                             actionTitle: cleanTitle, isDestructive: isDestructive) { clean(store.selectedItems) }
            }
        }
    }
}

struct SystemJunkView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScanModuleView(module: .systemJunk, store: model.junk, emptyTitle: L("Nothing to clean"),
                       emptyMessage: L("No caches, logs or old installers were found."),
                       scan: { model.scanJunk() },
                       clean: { model.requestClean($0, module: .systemJunk) }) { EmptyView() }
    }
}

struct DeveloperView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScanModuleView(module: .developer, store: model.developer, emptyTitle: L("Nothing to clean"),
                       emptyMessage: L("No build products or package caches were found."),
                       scan: { model.scanDeveloper() },
                       clean: { model.requestClean($0, module: .developer) }) { EmptyView() }
    }
}

struct LeftoversView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScanModuleView(module: .leftovers, store: model.leftovers, emptyTitle: L("No leftovers"),
                       emptyMessage: L("Every file in your Library seems to belong to an installed app."),
                       scan: { model.scanLeftovers() },
                       clean: { model.requestClean($0, module: .leftovers) }) {
            InfoBanner(symbol: "eye.fill", text: L("These files look like they belong to apps that are gone. Nothing is selected: check each one before removing it."))
        }
    }
}

struct TrashView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScanModuleView(module: .trash, store: model.trash, emptyTitle: L("The Trash is empty"),
                       emptyMessage: L("There is nothing in the Trash, on this Mac or on external drives."),
                       cleanTitle: L("Empty Trash…"), isDestructive: true, allowsExclusion: false,
                       scan: { model.scanTrash() },
                       clean: { model.requestClean($0, module: .trash, permanent: true) }) {
            InfoBanner(symbol: "exclamationmark.triangle.fill",
                       text: L("Emptying the Trash is permanent. This is the only place where MacDeepClean deletes files for good."),
                       color: Tokens.Palette.danger)
        }
        .task { if model.trash.phase == .idle { model.scanTrash() } }
    }
}
