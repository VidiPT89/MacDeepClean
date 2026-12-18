import AppKit
import CleanCore
import QuickLookThumbnailing
import SwiftUI

/// A preview of the file when Quick Look can make one, its icon otherwise.
struct ThumbnailView: View {
    let url: URL
    var size: CGFloat = Tokens.Size.thumbnail
    @State private var thumbnail: NSImage?

    var body: some View {
        Image(nsImage: thumbnail ?? AppIcons.icon(forFile: url))
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.small, style: .continuous))
            .task(id: url) {
                let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size),
                                                           scale: NSScreen.main?.backingScaleFactor ?? 2,
                                                           representationTypes: .thumbnail)
                if let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                    thumbnail = representation.nsImage
                }
            }
            .accessibilityHidden(true)
    }
}

/// The folders a tool looks in, with a way to add and remove them.
struct FolderChips: View {
    @Binding var folders: [URL]
    let accent: Color

    var body: some View {
        FlowLayout(spacing: Tokens.Spacing.s) {
            ForEach(folders, id: \.self) { folder in
                HStack(spacing: Tokens.Spacing.xs) {
                    Image(systemName: "folder.fill").foregroundStyle(accent)
                    Text(folder.lastPathComponent).font(Tokens.Typography.caption)
                    Button { folders.removeAll { $0 == folder } } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(Tokens.Palette.textTertiary)
                        .accessibilityLabel(L("Remove %@", folder.lastPathComponent))
                }
                .padding(.horizontal, Tokens.Spacing.s)
                .frame(height: Tokens.Size.badgeHeight + Tokens.Spacing.xs)
                .background { Capsule().fill(Tokens.Palette.surfaceRaised) }
                .overlay { Capsule().strokeBorder(Tokens.Palette.stroke) }
                .help(folder.path)
            }
            Button { addFolder() } label: { Label(L("Add Folder…"), systemImage: "plus") }
                .buttonStyle(.plain)
                .font(Tokens.Typography.captionStrong)
                .foregroundStyle(accent)
                .padding(.horizontal, Tokens.Spacing.s)
                .frame(height: Tokens.Size.badgeHeight + Tokens.Spacing.xs)
                .accessibilityIdentifier("addFolder")
        }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = L("Choose")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !folders.contains(url) { folders.append(url) }
    }
}

// MARK: Large and old files

struct LargeFilesView: View {
    @Environment(AppModel.self) private var model
    @State private var minimumMB = AppSettings.shared.largeFileMinimumMB
    @State private var notOpenedMonths = 0
    @State private var kind: FileKind?
    @State private var showsGrid = false
    @State private var preview: URL?

    private static let ageChoices = [0, 1, 6, 12]

    private func matches(_ item: CleanItem) -> Bool {
        guard item.size >= Int64(minimumMB) * 1_000_000 else { return false }
        if let kind, item.fileKind != kind { return false }
        if notOpenedMonths > 0 {
            let cutoff = Calendar.current.date(byAdding: .month, value: -notOpenedMonths, to: Date()) ?? Date()
            guard let accessed = item.accessed, accessed < cutoff else { return false }
        }
        return true
    }

    private var visible: [CleanItem] { model.large.items.filter(matches) }

    var body: some View {
        @Bindable var model = model
        ModulePage(module: .largeFiles) {
            if model.large.hasResults {
                Button { model.scanLarge() } label: { Label(L("Scan Again"), systemImage: "arrow.clockwise") }
                    .buttonStyle(SecondaryButtonStyle())
            }
        } content: {
            VStack(spacing: 0) {
                FolderChips(folders: $model.largeFolders, accent: AppModule.largeFiles.accent)
                    .padding(.horizontal, Tokens.Spacing.xl)
                    .padding(.bottom, Tokens.Spacing.s)
                switch model.large.phase {
                case .idle:
                    EmptyState(symbol: AppModule.largeFiles.symbol, accent: AppModule.largeFiles.accent,
                               title: AppModule.largeFiles.title,
                               message: L("Looks in the folders above for files of 50 MB or more. Nothing is selected for you."),
                               actionTitle: L("Scan"), action: { model.scanLarge() })
                case .scanning:
                    ScanningPanel(progress: model.large.progress, accent: AppModule.largeFiles.accent) { model.large.cancel() }
                case .done:
                    filters
                    if visible.isEmpty {
                        EmptyState(symbol: "checkmark.seal.fill", accent: AppModule.largeFiles.accent, title: L("No files match"),
                                   message: L("Try a smaller size, a shorter time or another type."))
                    } else if showsGrid {
                        grid
                    } else {
                        ItemListView(store: model.large, accent: AppModule.largeFiles.accent, filter: matches)
                    }
                }
            }
        } footer: {
            if model.large.hasResults, !model.large.items.isEmpty {
                SelectionBar(count: model.large.selectedItems.count, bytes: model.large.selectedBytes,
                             accent: AppModule.largeFiles.accent, actionTitle: L("Remove…")) {
                    model.requestClean(model.large.selectedItems, module: .largeFiles, scope: model.largeFolders)
                }
            }
        }
        .quickLookPreview($preview)
        .onChange(of: [minimumMB, notOpenedMonths]) { dropHiddenSelection() }
        .onChange(of: kind) { dropHiddenSelection() }
    }

    /// A file that a filter hides must not stay ticked, or it could be removed without being seen.
    private func dropHiddenSelection() {
        let shown = Set(visible.map(\.id))
        model.large.selection.formIntersection(shown)
    }

    private var filters: some View {
        HStack(spacing: Tokens.Spacing.l) {
            Picker(L("Minimum size"), selection: $minimumMB) {
                ForEach(AppSettings.sizeChoices, id: \.self) { Text(Fmt.bytes(Int64($0) * 1_000_000)).tag($0) }
            }
            .accessibilityIdentifier("sizeFilter")
            Picker(L("Not opened for"), selection: $notOpenedMonths) {
                ForEach(Self.ageChoices, id: \.self) { months in
                    Text(months == 0 ? L("Any time") : (months == 1 ? L("1 month") : L("%lld months", months))).tag(months)
                }
            }
            Picker(L("Type"), selection: $kind) {
                Text(L("All types")).tag(FileKind?.none)
                ForEach(FileKind.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag(FileKind?.some($0)) }
            }
            Spacer()
            Picker(L("View"), selection: $showsGrid) {
                Image(systemName: "list.bullet").accessibilityLabel(L("List")).tag(false)
                Image(systemName: "square.grid.2x2").accessibilityLabel(L("Grid")).tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .accessibilityIdentifier("viewMode")
        }
        .pickerStyle(.menu)
        .font(Tokens.Typography.caption)
        .padding(.horizontal, Tokens.Spacing.xl)
        .padding(.vertical, Tokens.Spacing.xs)
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Tokens.Size.gridCell), spacing: Tokens.Spacing.m)], spacing: Tokens.Spacing.m) {
                ForEach(visible) { item in
                    let ticked = model.large.selection.contains(item.id)
                    VStack(spacing: Tokens.Spacing.s) {
                        ThumbnailView(url: item.url)
                            .overlay(alignment: .topLeading) {
                                TriStateCheckbox(state: ticked ? .on : .off, color: AppModule.largeFiles.accent, label: item.name) {
                                    model.large.setSelected([item.id], !ticked)
                                }
                                .padding(Tokens.Spacing.xxs)
                            }
                        Text(item.name).font(Tokens.Typography.caption).lineLimit(2).multilineTextAlignment(.center)
                            .truncationMode(.middle)
                        Text(Fmt.bytes(item.size)).font(Tokens.Typography.smallNumber).monospacedDigit()
                            .foregroundStyle(AppModule.largeFiles.accent)
                        Text(L("Opened %@", Fmt.date(item.accessed))).font(Tokens.Typography.caption)
                            .foregroundStyle(Tokens.Palette.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .card(interactive: true, padding: Tokens.Spacing.m, tint: ticked ? AppModule.largeFiles.accent : nil)
                    .contextMenu { ItemActions(item: item, preview: $preview) }
                    .help(item.url.path)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("\(item.name), \(Fmt.bytes(item.size))")
                }
            }
            .padding(Tokens.Spacing.xl)
        }
    }
}

// MARK: Duplicates

struct DuplicatesView: View {
    @Environment(AppModel.self) private var model
    @State private var preview: URL?
    @State private var appeared = false

    private var accent: Color { AppModule.duplicates.accent }

    var body: some View {
        @Bindable var model = model
        ModulePage(module: .duplicates) {
            if model.duplicates.hasResults {
                Button { model.scanDuplicates() } label: { Label(L("Scan Again"), systemImage: "arrow.clockwise") }
                    .buttonStyle(SecondaryButtonStyle())
            }
        } content: {
            VStack(spacing: 0) {
                FolderChips(folders: $model.duplicateFolders, accent: accent)
                    .padding(.horizontal, Tokens.Spacing.xl)
                    .padding(.bottom, Tokens.Spacing.s)
                switch model.duplicates.phase {
                case .idle:
                    EmptyState(symbol: AppModule.duplicates.symbol, accent: accent, title: AppModule.duplicates.title,
                               message: L("Compares the content of the files in the folders above. Apps, libraries and other packages are never opened."),
                               actionTitle: L("Find Duplicates"), action: { model.scanDuplicates() })
                case .scanning:
                    ScanningPanel(progress: model.duplicates.progress, accent: accent) { model.duplicates.cancel() }
                case .done:
                    if model.duplicateGroups.isEmpty {
                        EmptyState(symbol: "checkmark.seal.fill", accent: accent, title: L("No duplicates"),
                                   message: L("Every file in these folders is unique."),
                                   actionTitle: L("Scan Again"), action: { model.scanDuplicates() })
                    } else {
                        results
                    }
                }
            }
        } footer: {
            if model.duplicates.hasResults, !model.duplicateGroups.isEmpty {
                SelectionBar(count: model.duplicates.selectedItems.count, bytes: model.duplicates.selectedBytes, accent: accent,
                             actionTitle: L("Remove Duplicates…")) {
                    model.requestClean(model.duplicates.selectedItems, module: .duplicates, scope: model.duplicateFolders,
                                       groups: model.duplicateGroups.map { $0.files.map(\.url) })
                }
            }
        }
        .quickLookPreview($preview)
    }

    private var results: some View {
        VStack(spacing: Tokens.Spacing.s) {
            HStack(spacing: Tokens.Spacing.m) {
                Text(L("%lld groups", model.duplicateGroups.count)).font(Tokens.Typography.bodyStrong).monospacedDigit()
                    .accessibilityIdentifier("groupCount")
                Spacer()
                Menu(L("Select…")) {
                    Button(L("Keep the Oldest")) { keep { $0.first } }
                    Button(L("Keep the Newest")) { keep { $0.last } }
                    Menu(L("Keep the One in Folder")) {
                        ForEach(model.duplicateFolders, id: \.self) { folder in
                            Button(folder.lastPathComponent) {
                                keep { files in files.first { $0.url.path.hasPrefix(folder.path + "/") } }
                            }
                        }
                    }
                    Divider()
                    Button(L("Deselect All")) { model.duplicates.selection = [] }
                }
                .fixedSize()
                .accessibilityIdentifier("selectionHelpers")
            }
            .padding(.horizontal, Tokens.Spacing.xl)

            InfoBanner(symbol: "info.circle.fill",
                       text: L("One copy of each group always stays, whatever is ticked. On APFS, cloned copies may not free space when removed."),
                       color: accent)
                .padding(.horizontal, Tokens.Spacing.xl)

            ScrollView {
                LazyVStack(spacing: Tokens.Spacing.m) {
                    ForEach(Array(model.duplicateGroups.enumerated()), id: \.element.id) { index, group in
                        groupCard(group).cascade(index: min(index, 8), visible: appeared)
                    }
                }
                .padding(.horizontal, Tokens.Spacing.xl)
                .padding(.vertical, Tokens.Spacing.s)
            }
            .onAppear { appeared = true }
        }
    }

    /// Ticks every copy except the one `choose` returns. Groups where it returns nothing are left alone.
    private func keep(_ choose: ([CleanItem]) -> CleanItem?) {
        var selection = Set<String>()
        for group in model.duplicateGroups {
            guard let kept = choose(group.files) else {
                selection.formUnion(group.files.map(\.id).filter(model.duplicates.selection.contains))
                continue
            }
            selection.formUnion(group.files.map(\.id).filter { $0 != kept.id })
        }
        withAnimation(Tokens.Motion.snappy) { model.duplicates.selection = selection }
        Haptics.tap()
    }

    private func groupCard(_ group: DuplicateGroup) -> some View {
        let ticked = group.files.filter { model.duplicates.selection.contains($0.id) }.count
        return VStack(alignment: .leading, spacing: Tokens.Spacing.m) {
            HStack(spacing: Tokens.Spacing.s) {
                Text(group.files.first?.name ?? "").font(Tokens.Typography.bodyStrong).lineLimit(1).truncationMode(.middle)
                Pill(text: L("%lld copies", group.files.count), color: accent)
                Spacer()
                if ticked == group.files.count {
                    Pill(text: L("One copy will be kept"), symbol: "shield.fill", color: Tokens.Palette.safe)
                }
                Text(L("%@ each", Fmt.bytes(group.size))).font(Tokens.Typography.caption).monospacedDigit()
                    .foregroundStyle(Tokens.Palette.textSecondary)
            }
            // Side by side, to compare where each copy is and how old it is.
            FlowLayout(spacing: Tokens.Spacing.m) {
                ForEach(group.files) { file in
                    copyCell(file)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("duplicateGroup")
    }

    private func copyCell(_ file: CleanItem) -> some View {
        let ticked = model.duplicates.selection.contains(file.id)
        return VStack(alignment: .leading, spacing: Tokens.Spacing.s) {
            HStack(alignment: .top) {
                ThumbnailView(url: file.url, size: Tokens.Size.thumbnail * 0.66)
                Spacer()
                TriStateCheckbox(state: ticked ? .on : .off, color: accent, label: L("Remove %@", Fmt.path(file.url))) {
                    model.duplicates.setSelected([file.id], !ticked)
                }
                .accessibilityIdentifier("duplicateCheck")
            }
            Text(file.url.deletingLastPathComponent().lastPathComponent).font(Tokens.Typography.captionStrong)
                .lineLimit(1)
            Text(Fmt.path(file.url)).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textTertiary)
                .lineLimit(1).truncationMode(.head)
            Text(L("Modified %@", Fmt.date(file.modified))).font(Tokens.Typography.caption)
                .foregroundStyle(Tokens.Palette.textSecondary)
            Text(ticked ? L("Will be removed") : L("Stays")).font(Tokens.Typography.badge)
                .foregroundStyle(ticked ? Tokens.Palette.danger : Tokens.Palette.safe)
        }
        .padding(Tokens.Spacing.m)
        .frame(width: Tokens.Size.copyCell, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Tokens.Radius.medium, style: .continuous)
                .fill(ticked ? Tokens.Palette.danger.opacity(Tokens.Opacity.tint) : Tokens.Palette.surfaceSunken)
        }
        .overlay {
            RoundedRectangle(cornerRadius: Tokens.Radius.medium, style: .continuous)
                .strokeBorder(ticked ? Tokens.Palette.danger.opacity(0.5) : Tokens.Palette.stroke)
        }
        .contextMenu { ItemActions(item: file, preview: $preview) }
        .help(file.url.path)
    }
}
