import SwiftUI
import UniformTypeIdentifiers

private struct ModuleNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    /// Shared by every tool's header, so icon and title glide from one tool to the next.
    var moduleNamespace: Namespace.ID? {
        get { self[ModuleNamespaceKey.self] }
        set { self[ModuleNamespaceKey.self] = newValue }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showSplash = AppEnvironment.forcesSplash || (!AppEnvironment.isTesting && AppSettings.shared.showSplash)
    @State private var dropTargeted = false
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        @Bindable var model = model
        ZStack {
            MainView()
                .opacity(showSplash ? 0 : 1)
                .scaleEffect(showSplash && !reduceMotion ? 0.97 : 1)
                .allowsHitTesting(!showSplash)
                .accessibilityHidden(showSplash)

            if !model.settings.onboardingDone, !showSplash {
                OnboardingView()
                    .transition(.opacity)
                    .zIndex(1)
            }

            if let run = model.cleanRun {
                CleanResultOverlay(run: run)
                    .transition(.opacity)
                    .zIndex(2)
            }

            if showSplash {
                SplashView {
                    withAnimation(.easeInOut(duration: Tokens.Motion.splashFade)) { showSplash = false }
                }
                .transition(.opacity)
                .zIndex(3)
            }
        }
        .background(Tokens.Palette.windowBackground)
        .animation(Tokens.Motion.ease, value: model.settings.onboardingDone)
        .animation(Tokens.Motion.ease, value: model.cleanRun?.id)
        .task {
            await model.start()
            if let tab = AppEnvironment.initialSettingsTab.flatMap(SettingsTab.init(rawValue:)) {
                SettingsRouter.shared.tab = tab
                openSettings()
            }
        }
        .sheet(item: $model.cleanRequest) { request in
            ConfirmCleanSheet(request: request)
        }
        .alert(L("MacDeepClean"), isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button(L("OK")) { model.notice = nil }
        } message: {
            Text(model.notice ?? "")
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.pathExtension.lowercased() == "app" else { return }
                Task { @MainActor in AppModel.shared.openInUninstaller(url) }
            }
            return true
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: Tokens.Radius.large, style: .continuous)
                    .strokeBorder(AppModule.uninstaller.accent, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                    .padding(Tokens.Spacing.s)
                    .allowsHitTesting(false)
            }
        }
    }
}

struct MainView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: Tokens.Size.sidebar, ideal: Tokens.Size.sidebar, max: Tokens.Size.sidebar + Tokens.Spacing.xxxl)
        } detail: {
            ZStack {
                ModuleBackground(accent: model.module.accent)
                content
                    .id(model.module)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: Tokens.Spacing.m)),
                                                                      removal: .opacity))
            }
            // An explicit minimum: without it the split view asks its content how small it can get,
            // and long wrapped texts answer with a column far taller than the window.
            .frame(minWidth: Tokens.Size.windowMin.width - Tokens.Size.sidebar, minHeight: Tokens.Size.detailMinHeight)
            .environment(\.moduleNamespace, namespace)
            .animation(Tokens.Motion.adaptive(Tokens.Motion.spring, reduceMotion: reduceMotion), value: model.module)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    if model.isDemo { DemoBadge() }
                }
            }
        }
        .navigationTitle("MacDeepClean")
    }

    /// The tools that read files wait until the home folder has been handed over.
    @ViewBuilder private var content: some View {
        if model.needsHomeAccess, model.module != .monitor, model.module != .history {
            EmptyState(symbol: "folder.fill.badge.person.crop", accent: model.module.accent,
                           title: L("Let MacDeepClean see your home folder"),
                           message: L("macOS lets this app look only where you allow. Choose your home folder once, and MacDeepClean can find what is taking up space. Nothing is removed without your confirmation."),
                       actionTitle: L("Choose Home Folder…"), action: { model.grantHomeAccess() },
                       secondaryTitle: L("Explore with sample data"), secondaryAction: { Task { await model.enterDemo() } })
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("homeAccessNeeded")
        } else {
            moduleView
        }
    }

    @ViewBuilder private var moduleView: some View {
        switch model.module {
        case .smartScan: SmartScanView()
        case .systemJunk: SystemJunkView()
        case .developer: DeveloperView()
        case .trash: TrashView()
        case .largeFiles: LargeFilesView()
        case .duplicates: DuplicatesView()
        case .diskMap: DiskMapView()
        case .uninstaller: UninstallerView()
        case .leftovers: LeftoversView()
        case .startup: StartupView()
        case .history: HistoryView()
        case .monitor: MonitorView()
        }
    }
}

/// The frame every tool shares: header on top, content, and an optional bar at the bottom.
struct ModulePage<Trailing: View, Content: View, Footer: View>: View {
    let module: AppModule
    var subtitle: String?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer
    @Environment(\.moduleNamespace) private var namespace
    @Namespace private var fallback

    var body: some View {
        VStack(spacing: 0) {
            ModuleHeader(module: module, subtitle: subtitle ?? module.subtitle, namespace: namespace ?? fallback) { trailing }
                .padding(.horizontal, Tokens.Spacing.xl)
                .padding(.top, Tokens.Spacing.l)
                .padding(.bottom, Tokens.Spacing.m)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
    }
}

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        @Bindable var model = model
        List(selection: Binding(get: { model.module }, set: { if let value = $0 { model.module = value } })) {
            ForEach(AppModule.Section.allCases, id: \.self) { section in
                Section(section.title) {
                    ForEach(AppModule.allCases.filter { $0.section == section }) { module in
                        row(module).tag(module)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
    }

    private func row(_ module: AppModule) -> some View {
        HStack(spacing: Tokens.Spacing.s) {
            IconBadge(symbol: module.symbol, color: module.accent)
            Text(module.shortTitle).font(Tokens.Typography.body).lineLimit(1)
            Spacer(minLength: Tokens.Spacing.xs)
            if let bytes = found(module), bytes > 0 {
                Text(Fmt.bytes(bytes))
                    .font(Tokens.Typography.captionStrong)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: Double(bytes)))
                    .transition(.opacity)
            }
        }
        .padding(.vertical, Tokens.Spacing.xxs)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sidebar.\(module.rawValue)")
    }

    /// What the tool found, once it has been run.
    private func found(_ module: AppModule) -> Int64? {
        switch module {
        case .smartScan: model.smartPhase == .done ? model.junk.totalBytes + model.developer.totalBytes : nil
        case .systemJunk: model.junk.hasResults ? model.junk.totalBytes : nil
        case .developer: model.developer.hasResults ? model.developer.totalBytes : nil
        case .trash: model.trash.hasResults ? model.trash.totalBytes : nil
        case .largeFiles: model.large.hasResults ? model.large.totalBytes : nil
        case .duplicates: model.duplicates.hasResults ? model.duplicateGroups.reduce(0) { $0 + $1.reclaimable } : nil
        case .leftovers: model.leftovers.hasResults ? model.leftovers.totalBytes : nil
        default: nil
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.s) {
            if model.isDemo, !AppEnvironment.isTesting {
                Button(L("Leave demo mode")) { model.exitDemo() }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("leaveDemo")
            }
            HStack(spacing: Tokens.Spacing.s) {
                RingProgress(fraction: model.monitor.diskUsedFraction, color: Tokens.Palette.cyan, lineWidth: Tokens.Spacing.xs)
                    .frame(width: Tokens.Size.sidebarIcon, height: Tokens.Size.sidebarIcon)
                VStack(alignment: .leading, spacing: 0) {
                    Text(L("%@ free", Fmt.bytes(model.monitor.diskFree)))
                        .font(Tokens.Typography.captionStrong).monospacedDigit()
                    Text(L("of %@", Fmt.bytes(model.monitor.diskTotal)))
                        .font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary).monospacedDigit()
                }
                Spacer()
            }
            // Language, appearance and every other preference live in Settings, so the way in is spelled out.
            Button { openSettings() } label: {
                HStack(spacing: Tokens.Spacing.s) {
                    IconBadge(symbol: "gearshape.fill", color: Tokens.Palette.textSecondary)
                    Text(L("Settings")).font(Tokens.Typography.body).lineLimit(1)
                    Spacer(minLength: Tokens.Spacing.xs)
                    Text("⌘,").font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("Language, appearance and other settings"))
            .accessibilityLabel(L("Settings"))
            .accessibilityIdentifier("openSettings")
        }
        .padding(Tokens.Spacing.m)
        .accessibilityElement(children: .contain)
    }
}
