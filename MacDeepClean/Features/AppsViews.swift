import AppKit
import Charts
import CleanCore
import SwiftUI

// MARK: Uninstaller

struct UninstallerView: View {
    @Environment(AppModel.self) private var model
    @State private var search = ""

    private var accent: Color { AppModule.uninstaller.accent }
    private var apps: [InstalledApp] {
        let query = search.trimmingCharacters(in: .whitespaces)
        return query.isEmpty ? model.apps : model.apps.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        ModulePage(module: .uninstaller) {
            SearchField(text: $search, prompt: L("Search apps"))
        } content: {
            HStack(spacing: 0) {
                appList
                    .frame(width: Tokens.Size.sidePanel)
                Rectangle().fill(Tokens.Palette.stroke).frame(width: Tokens.Size.hairline)
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } footer: {
            if let app = model.selectedApp, !app.isProtected, model.appFiles.hasResults {
                SelectionBar(count: model.appFiles.selectedItems.count, bytes: model.appFiles.selectedBytes, accent: accent,
                             actionTitle: L("Uninstall…")) { model.requestUninstall() }
            }
        }
        .task { model.loadApps() }
    }

    private var appList: some View {
        Group {
            if !model.appsLoaded {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: Binding(get: { model.selectedApp?.id }, set: { id in
                    model.select(app: model.apps.first { $0.id == id })
                })) {
                    ForEach(apps) { app in
                        HStack(spacing: Tokens.Spacing.s) {
                            Image(nsImage: AppIcons.icon(forFile: app.url)).resizable()
                                .frame(width: Tokens.Size.rowIcon, height: Tokens.Size.rowIcon)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(app.name).font(Tokens.Typography.body).lineLimit(1)
                                Text([app.version.isEmpty ? nil : L("Version %@", app.version),
                                      app.lastUsed.map { L("Used %@", Fmt.date($0)) }].compactMap { $0 }.joined(separator: " · "))
                                    .font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textTertiary).lineLimit(1)
                            }
                            Spacer(minLength: Tokens.Spacing.xs)
                            if app.isProtected {
                                Image(systemName: "lock.fill").foregroundStyle(Tokens.Palette.textTertiary)
                                    .help(L("Part of macOS. It cannot be removed."))
                                    .accessibilityLabel(L("Protected"))
                            } else if let size = model.appSizes[app.id] {
                                Text(Fmt.bytes(size)).font(Tokens.Typography.caption).monospacedDigit()
                                    .foregroundStyle(Tokens.Palette.textSecondary)
                            }
                        }
                        .padding(.vertical, Tokens.Spacing.xxs)
                        .tag(app.id)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("app.\(app.name)")
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .accessibilityIdentifier("appList")
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if let app = model.selectedApp {
            VStack(spacing: 0) {
                HStack(spacing: Tokens.Spacing.m) {
                    Image(nsImage: AppIcons.icon(forFile: app.url)).resizable()
                        .frame(width: Tokens.Size.headerIcon + Tokens.Spacing.m, height: Tokens.Size.headerIcon + Tokens.Spacing.m)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                        Text(app.name).font(Tokens.Typography.heading).accessibilityIdentifier("selectedAppName")
                        Text(app.bundleID).font(Tokens.Typography.mono).foregroundStyle(Tokens.Palette.textTertiary)
                        if !app.version.isEmpty {
                            Text(L("Version %@", app.version)).font(Tokens.Typography.caption)
                                .foregroundStyle(Tokens.Palette.textSecondary)
                        }
                    }
                    Spacer()
                    Button { SystemLinks.reveal(app.url) } label: { Label(L("Show in Finder"), systemImage: "folder") }
                        .buttonStyle(SecondaryButtonStyle())
                }
                .padding(Tokens.Spacing.l)

                if app.isProtected {
                    EmptyState(symbol: "lock.fill", accent: Tokens.Palette.textTertiary, title: L("Protected by macOS"),
                               message: L("This app is part of the system. MacDeepClean never removes it."))
                } else {
                    if model.isRunning(app) {
                        HStack {
                            InfoBanner(symbol: "app.badge", text: L("%@ is open. Quit it before uninstalling.", app.name))
                            Button(L("Quit")) {
                                NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).forEach { $0.terminate() }
                            }
                            .buttonStyle(SecondaryButtonStyle())
                        }
                        .padding(.horizontal, Tokens.Spacing.l)
                    }
                    switch model.appFiles.phase {
                    case .idle, .scanning:
                        ScanningPanel(progress: model.appFiles.progress, accent: accent) { model.select(app: nil) }
                    case .done:
                        ItemListView(store: model.appFiles, accent: accent, allowsExclusion: false)
                    }
                }
            }
        } else {
            EmptyState(symbol: "arrow.down.app.fill", accent: accent, title: L("Choose an app"),
                       message: L("Pick an app on the left, or drag one onto this window, to see everything it installed."))
        }
    }
}

// MARK: Startup items

struct StartupView: View {
    @Environment(AppModel.self) private var model
    @State private var appeared = false

    private var accent: Color { AppModule.startup.accent }

    var body: some View {
        ModulePage(module: .startup) {
            Button { SystemLinks.openLoginItems() } label: { Label(L("Login Items Settings"), systemImage: "gearshape") }
                .buttonStyle(SecondaryButtonStyle())
                .help(L("Opens System Settings › General › Login Items."))
        } content: {
            if model.startupItems.isEmpty {
                EmptyState(symbol: AppModule.startup.symbol, accent: accent, title: L("Nothing starts by itself"),
                           message: L("No launch agents or daemons were found."))
            } else {
                List {
                    section(L("Yours"), model.canToggleStartupItems ? L("You can switch these off and back on. Nothing is deleted.")
                                : L("To switch one off, use Login Items in System Settings."), scope: .userAgent)
                    section(L("For every user"), L("Installed for all accounts. Read-only."), scope: .globalAgent)
                    section(L("System services"), L("Run in the background as the system. Read-only."), scope: .globalDaemon)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .accessibilityIdentifier("startupList")
            }
        } footer: {
            EmptyView()
        }
        .onAppear {
            model.refreshStartupItems()
            appeared = true
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ note: String, scope: StartupItem.Scope) -> some View {
        let items = model.startupItems.filter { $0.scope == scope }
        if !items.isEmpty {
            Section {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    row(item)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .cascade(index: min(index, 8), visible: appeared)
                }
            } header: {
                VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                    Text(title).font(Tokens.Typography.bodyStrong).foregroundStyle(Tokens.Palette.textPrimary)
                    Text(note).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                }
                .textCase(nil)
                .padding(.vertical, Tokens.Spacing.xs)
            }
        }
    }

    private func row(_ item: StartupItem) -> some View {
        HStack(spacing: Tokens.Spacing.m) {
            IconBadge(symbol: item.scope == .userAgent ? "power" : "lock.fill",
                      color: item.isDisabled ? Tokens.Palette.textTertiary : (item.scope == .userAgent ? accent : AppModule.trash.accent),
                      size: Tokens.Size.rowIcon)
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                HStack(spacing: Tokens.Spacing.s) {
                    Text(item.label).font(Tokens.Typography.body).lineLimit(1).truncationMode(.middle)
                    if let owner = item.owner { Pill(text: owner, symbol: "app.fill", color: accent) }
                    if !item.programExists {
                        Pill(text: L("Program missing"), symbol: "exclamationmark.triangle.fill", color: Tokens.Palette.review)
                            .help(L("The program this item starts is no longer on the Mac."))
                    }
                }
                Text(item.program.map(Fmt.path) ?? L("No program")).font(Tokens.Typography.mono)
                    .foregroundStyle(Tokens.Palette.textTertiary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if item.scope == .userAgent, model.canToggleStartupItems {
                Toggle(L("Enabled"), isOn: Binding(get: { !item.isDisabled }, set: { model.setStartupItem(item, enabled: $0) }))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .tint(accent)
                    .accessibilityLabel(L("%@ enabled", item.label))
                    .accessibilityIdentifier("startup.\(item.label)")
            } else {
                Text(L("Read-only")).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textTertiary)
            }
        }
        .padding(.vertical, Tokens.Spacing.xs)
        .opacity(item.isDisabled ? 0.7 : 1)
        .contextMenu { Button(L("Show in Finder")) { SystemLinks.reveal(item.plist) } }
    }
}

// MARK: History

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var appeared = false
    @State private var expanded = Set<UUID>()
    @State private var showsAll = Set<UUID>()
    @State private var exportsPaths = false
    private static let listedItems = 12

    private var accent: Color { AppModule.history.accent }
    private var total: Int64 { model.history.reduce(0) { $0 + $1.bytesFreed } }

    var body: some View {
        ModulePage(module: .history) {
            if !model.history.isEmpty { exportMenu }
        } content: {
            if model.history.isEmpty {
                EmptyState(symbol: AppModule.history.symbol, accent: accent, title: L("No cleanups yet"),
                           message: L("Each cleanup you run is recorded here, with the space it recovered."),
                           actionTitle: L("Go to Smart Scan"), action: { model.module = .smartScan })
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Tokens.Spacing.l) {
                        summary
                        chart
                        timeline
                    }
                    .padding(.horizontal, Tokens.Spacing.xl)
                    .padding(.bottom, Tokens.Spacing.xl)
                }
            }
        } footer: {
            EmptyView()
        }
        .onAppear { appeared = true }
    }

    private var exportMenu: some View {
        Menu {
            Button(L("As a Spreadsheet (CSV)…")) { model.exportHistory(.csv, includePaths: exportsPaths) }
            Button(L("As JSON…")) { model.exportHistory(.json, includePaths: exportsPaths) }
            Divider()
            Toggle(L("Include File Names and Locations"), isOn: $exportsPaths)
        } label: {
            Label(L("Export"), systemImage: "square.and.arrow.up")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(L("Saves the history to a file you choose. File names are left out unless you include them."))
        .accessibilityIdentifier("exportHistory")
    }

    /// What a cleanup moved to the Trash, each with a way back.
    @ViewBuilder
    private func trashed(_ items: [TrashedItem], in entry: HistoryEntry) -> some View {
        let all = showsAll.contains(entry.id)
        let listed = all ? items : Array(items.prefix(Self.listedItems))
        let states = Dictionary(uniqueKeysWithValues: listed.map { ($0.id, model.canRestore ? model.restoreProblem($0) : nil) })
        let ready = model.canRestore ? items.filter { model.restoreProblem($0) == nil } : []
        VStack(alignment: .leading, spacing: Tokens.Spacing.s) {
            Divider()
            HStack {
                Text(L("Moved to the Trash")).font(Tokens.Typography.captionStrong)
                    .foregroundStyle(Tokens.Palette.textSecondary)
                Spacer()
                if ready.count > 1 {
                    Button(L("Put All Back")) { model.restore(ready, from: entry) }
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityIdentifier("putAllBack")
                }
            }
            if !model.canRestore {
                InfoBanner(symbol: "lock.fill",
                           text: L("Putting items back needs Full Disk Access. Until then, you can take them out of the Trash in Finder."))
            }
            ForEach(listed) { item in
                HStack(spacing: Tokens.Spacing.m) {
                    Image(systemName: item.category.symbol).foregroundStyle(item.category.accent)
                        .frame(width: Tokens.Size.rowIcon)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                        Text(item.name).font(Tokens.Typography.body).lineLimit(1).truncationMode(.middle)
                        Text(Fmt.path(URL(fileURLWithPath: item.originalPath).deletingLastPathComponent()))
                            .font(Tokens.Typography.mono).foregroundStyle(Tokens.Palette.textTertiary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: Tokens.Spacing.s)
                    Text(Fmt.bytes(item.size)).font(Tokens.Typography.caption).monospacedDigit()
                        .foregroundStyle(Tokens.Palette.textSecondary)
                    if let problem = states[item.id] ?? nil {
                        Text(problem.title).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textTertiary)
                            .help(problem.message)
                    } else {
                        Button(L("Put Back")) { model.restore([item], from: entry) }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(!model.canRestore)
                            .accessibilityLabel(L("Put back %@", item.name))
                            .accessibilityIdentifier("putBack")
                    }
                }
                .contextMenu {
                    Button(L("Show in Finder")) { SystemLinks.reveal(URL(fileURLWithPath: item.trashedPath)) }
                }
            }
            if items.count > Self.listedItems, !all {
                Button(L("Show all %lld items", items.count)) {
                    withAnimation(Tokens.Motion.snappy) { _ = showsAll.insert(entry.id) }
                }
                .buttonStyle(.link)
            }
            if entry.itemCount > items.count {
                Text(L("Only the largest items of this cleanup are listed. The rest are in the Trash too."))
                    .font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textTertiary)
            }
        }
        .padding(.leading, Tokens.Spacing.xl)
    }

    private var summary: some View {
        HStack(spacing: Tokens.Spacing.m) {
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                Text(L("Recovered in total")).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                ByteCounter(value: appeared ? total : 0, font: Tokens.Typography.hero)
                    .foregroundStyle(Tokens.Palette.brandGradient)
                    .accessibilityIdentifier("historyTotal")
            }
            Spacer()
            VStack(alignment: .trailing, spacing: Tokens.Spacing.xxs) {
                Text(L("Cleanups")).font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                Text("\(model.history.count)").font(Tokens.Typography.bigNumber).monospacedDigit()
                    .accessibilityIdentifier("historyCount")
            }
        }
        .card()
    }

    private var chart: some View {
        let months = HistoryStore.monthlyTotals(model.history)
        return VStack(alignment: .leading, spacing: Tokens.Spacing.s) {
            Text(L("Space recovered per month")).font(Tokens.Typography.bodyStrong)
            Chart(months, id: \.month) { entry in
                BarMark(x: .value(L("Month"), Fmt.month(entry.month)),
                        y: .value(L("Recovered"), appeared ? Double(entry.bytes) / 1_000_000_000 : 0))
                    .foregroundStyle(LinearGradient(colors: [accent, Tokens.Palette.blue], startPoint: .top, endPoint: .bottom))
                    .cornerRadius(Tokens.Radius.small)
                    .accessibilityLabel(Fmt.month(entry.month))
                    .accessibilityValue(Fmt.bytes(entry.bytes))
            }
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let gigabytes = value.as(Double.self) { Text(Fmt.bytes(Int64(gigabytes * 1_000_000_000))) }
                    }
                }
            }
            .frame(height: Tokens.Size.chartHeight)
            .animation(Tokens.Motion.spring, value: appeared)
        }
        .card()
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.s) {
            Text(L("Timeline")).font(Tokens.Typography.bodyStrong)
            ForEach(Array(model.history.enumerated()), id: \.element.id) { index, entry in
                let isOpen = expanded.contains(entry.id)
                VStack(alignment: .leading, spacing: Tokens.Spacing.s) {
                    Button {
                        withAnimation(Tokens.Motion.snappy) {
                            if isOpen { expanded.remove(entry.id) } else { expanded.insert(entry.id) }
                        }
                    } label: {
                        HStack(spacing: Tokens.Spacing.m) {
                            Circle().fill(accent).frame(width: Tokens.Spacing.s, height: Tokens.Spacing.s)
                            Text(Fmt.dateTime(entry.date)).font(Tokens.Typography.body)
                            Spacer()
                            Text(Fmt.items(entry.itemCount)).font(Tokens.Typography.caption)
                                .foregroundStyle(Tokens.Palette.textSecondary).monospacedDigit()
                            Text(Fmt.bytes(entry.bytesFreed)).font(Tokens.Typography.smallNumber).monospacedDigit()
                                .frame(width: Tokens.Size.columnDate, alignment: .trailing)
                            Image(systemName: "chevron.right").font(Tokens.Typography.caption)
                                .rotationEffect(.degrees(isOpen ? 90 : 0))
                                .foregroundStyle(Tokens.Palette.textTertiary)
                                .opacity(entry.categories.isEmpty && entry.items == nil ? 0 : 1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(entry.categories.isEmpty && entry.items == nil)
                    .accessibilityIdentifier("historyEntry")

                    if isOpen {
                        let largest = entry.categories.map(\.bytes).max() ?? 1
                        ForEach(entry.categories, id: \.category) { total in
                            HStack(spacing: Tokens.Spacing.m) {
                                Text(total.category.title).font(Tokens.Typography.caption)
                                    .frame(width: Tokens.Size.columnName, alignment: .leading)
                                SizeBar(fraction: Double(total.bytes) / Double(max(1, largest)), color: total.category.accent)
                                Text(Fmt.bytes(total.bytes)).font(Tokens.Typography.caption).monospacedDigit()
                                    .frame(width: Tokens.Size.columnDate, alignment: .trailing)
                            }
                            .padding(.leading, Tokens.Spacing.xl)
                            .accessibilityElement(children: .combine)
                        }
                        if let items = entry.items, !items.isEmpty { trashed(items, in: entry) }
                    }
                }
                .card(padding: Tokens.Spacing.m)
                .cascade(index: min(index, 8), visible: appeared)
            }
        }
    }
}
