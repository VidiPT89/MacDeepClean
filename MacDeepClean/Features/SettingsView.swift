import AppKit
import CleanCore
import SwiftUI
import UniformTypeIdentifiers

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, scanning, exclusions, reminders, privacy, about
    var id: String { rawValue }

    @MainActor var title: String {
        switch self {
        case .general: L("General")
        case .scanning: L("Scanning")
        case .exclusions: L("Exclusions")
        case .reminders: L("Reminders")
        case .privacy: L("Privacy")
        case .about: L("About")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .scanning: "sparkle.magnifyingglass"
        case .exclusions: "eye.slash.fill"
        case .reminders: "bell.fill"
        case .privacy: "hand.raised.fill"
        case .about: "info.circle.fill"
        }
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var router = SettingsRouter.shared

    var body: some View {
        TabView(selection: $router.tab) {
            ForEach(SettingsTab.allCases) { tab in
                Group {
                    switch tab {
                    case .general: GeneralSettings()
                    case .scanning: ScanningSettings()
                    case .exclusions: ExclusionSettings()
                    case .reminders: ReminderSettings()
                    case .privacy: PrivacySettings()
                    case .about: AboutSettings()
                    }
                }
                .tabItem { Label(tab.title, systemImage: tab.symbol) }
                .tag(tab)
            }
        }
        .frame(width: Tokens.Size.settings.width, height: Tokens.Size.settings.height)
        .onAppear { model.settings.applyAppearance() }
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(LanguageManager.self) private var language

    var body: some View {
        @Bindable var settings = model.settings
        @Bindable var language = language
        Form {
            Section {
                Picker(L("Language"), selection: $language.language) {
                    ForEach(AppLanguage.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("languagePicker")

                Picker(L("Appearance"), selection: $settings.appearance) {
                    Text(L("Dark")).tag(AppAppearance.dark)
                    Text(L("Light")).tag(AppAppearance.light)
                    Text(L("System")).tag(AppAppearance.system)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("appearancePicker")
            } footer: {
                Text(L("Both apply at once, in every window."))
            }

            Section {
                Toggle(L("Open at login"), isOn: Binding(get: { settings.launchAtLogin }, set: { settings.setLaunchAtLogin($0) }))
                Toggle(L("Show in the menu bar"), isOn: $settings.showMenuBarIcon)
                Toggle(L("Play sounds"), isOn: $settings.soundsEnabled)
                Toggle(L("Show the opening presentation"), isOn: $settings.showSplash)
                    .accessibilityIdentifier("splashToggle")
            }
        }
        .formStyle(.grouped)
    }
}

private struct ScanningSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section(L("Included in Smart Scan")) {
                ForEach(AppSettings.smartCategories, id: \.self) { category in
                    Toggle(isOn: Binding(get: { settings.smartCategories.contains(category) }, set: { isOn in
                        if isOn { settings.smartCategories.insert(category) } else { settings.smartCategories.remove(category) }
                    })) {
                        Label(category.title, systemImage: category.symbol)
                    }
                }
            }
            Section(L("Limits")) {
                Picker(L("Installers count as old after"), selection: $settings.installerAgeDays) {
                    ForEach(AppSettings.installerAgeChoices, id: \.self) { Text(L("%lld days", $0)).tag($0) }
                }
                Picker(L("Projects count as forgotten after"), selection: $settings.projectAgeDays) {
                    ForEach(AppSettings.projectAgeChoices, id: \.self) { Text(L("%lld days", $0)).tag($0) }
                }
                Picker(L("Large files start at"), selection: $settings.largeFileMinimumMB) {
                    ForEach(AppSettings.sizeChoices, id: \.self) { Text(Fmt.bytes(Int64($0) * 1_000_000)).tag($0) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct ExclusionSettings: View {
    @Environment(AppModel.self) private var model
    @State private var targeted = false

    var body: some View {
        @Bindable var settings = model.settings
        VStack(alignment: .leading, spacing: Tokens.Spacing.m) {
            Text(L("MacDeepClean never analyses or touches these files and folders. Drag items here, or add them."))
                .font(Tokens.Typography.body).foregroundStyle(Tokens.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Group {
                if settings.exclusions.isEmpty {
                    EmptyState(symbol: "eye.slash.fill", accent: Tokens.Palette.cyan, title: L("No exclusions"),
                               message: L("Drop a file or folder here."))
                } else {
                    List {
                        ForEach(settings.exclusions, id: \.self) { path in
                            HStack(spacing: Tokens.Spacing.s) {
                                Image(nsImage: AppIcons.icon(forFile: URL(fileURLWithPath: path))).resizable()
                                    .frame(width: Tokens.Size.sidebarIcon, height: Tokens.Size.sidebarIcon)
                                Text(Fmt.path(path)).font(Tokens.Typography.body).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Button { settings.exclusions.removeAll { $0 == path } } label: { Image(systemName: "minus.circle.fill") }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(Tokens.Palette.danger)
                                    .accessibilityLabel(L("Remove %@", Fmt.path(path)))
                                    .accessibilityIdentifier("removeExclusion")
                            }
                            .accessibilityIdentifier("exclusionRow")
                        }
                    }
                    .listStyle(.inset)
                    .accessibilityIdentifier("exclusionList")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { RoundedRectangle(cornerRadius: Tokens.Radius.medium, style: .continuous).fill(Tokens.Palette.surfaceSunken) }
            .overlay {
                RoundedRectangle(cornerRadius: Tokens.Radius.medium, style: .continuous)
                    .strokeBorder(targeted ? Tokens.Palette.cyan : Tokens.Palette.stroke, lineWidth: targeted ? 2 : Tokens.Size.hairline)
            }
            .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
                for provider in providers {
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        Task { @MainActor in AppModel.shared.exclude(url) }
                    }
                }
                return true
            }

            HStack {
                Spacer()
                Button(L("Add…")) {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = true
                    panel.allowsMultipleSelection = true
                    panel.prompt = L("Exclude")
                    if panel.runModal() == .OK { panel.urls.forEach(model.exclude) }
                }
                .accessibilityIdentifier("addExclusion")
            }
        }
        .padding(Tokens.Spacing.xl)
    }
}

private struct ReminderSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section {
                Picker(L("Suggest a scan"), selection: $settings.reminderFrequency) {
                    Text(L("Never")).tag(ReminderFrequency.off)
                    Text(L("Every week")).tag(ReminderFrequency.weekly)
                    Text(L("Every month")).tag(ReminderFrequency.monthly)
                }
            } footer: {
                Text(L("A notification suggests a scan. MacDeepClean never cleans on its own."))
            }
            Section {
                Toggle(L("Warn me when the disk is nearly full"), isOn: $settings.diskAlertEnabled)
                Picker(L("Warn when the disk is"), selection: $settings.diskAlertThreshold) {
                    ForEach(AppSettings.thresholdChoices, id: \.self) { Text(L("%lld%% full", $0)).tag($0) }
                }
                .disabled(!settings.diskAlertEnabled)
            }
        }
        .formStyle(.grouped)
    }
}

private struct PrivacySettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var confirmsErase = false

    var body: some View {
        Form {
            Section(L("Full Disk Access")) {
                HStack {
                    Label(model.hasFullDiskAccess ? L("Granted") : L("Not granted"),
                          systemImage: model.hasFullDiskAccess ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .foregroundStyle(model.hasFullDiskAccess ? Tokens.Palette.safe : Tokens.Palette.review)
                        .accessibilityIdentifier("accessStatus")
                    Spacer()
                    Button(L("Open System Settings")) { FullDiskAccess.openSystemSettings() }
                }
                Text(L("With it, MacDeepClean can also look in the folders macOS protects, such as Mail downloads, Safari's cache and the Trash. Without it the app still works, with fewer locations covered."))
                    .font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
            }
            Section(L("Your data")) {
                Text(L("MacDeepClean collects nothing. It has no accounts, no ads and no analytics, and it never connects to the network. Everything it analyses stays on this Mac."))
                    .font(Tokens.Typography.caption).foregroundStyle(Tokens.Palette.textSecondary)
                Button(L("Read the Privacy Policy")) { openURL(SystemLinks.privacy) }
                Button(L("Erase History and Settings…"), role: .destructive) { confirmsErase = true }
                    .accessibilityIdentifier("eraseData")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(L("Erase the cleanup history and every setting?"), isPresented: $confirmsErase) {
            Button(L("Erase"), role: .destructive) { model.eraseAllData() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("Your files are not affected. This cannot be undone."))
        }
    }
}

private struct AboutSettings: View {
    @Environment(\.openURL) private var openURL

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: Tokens.Spacing.m) {
            Spacer()
            Image("Logo").resizable().interpolation(.high)
                .frame(width: Tokens.Size.splashLogo * 0.75, height: Tokens.Size.splashLogo * 0.75)
                .accessibilityHidden(true)
            HStack(spacing: 0) {
                Text("Mac").foregroundStyle(Tokens.Palette.textPrimary)
                Text("DeepClean").foregroundStyle(LinearGradient(colors: [Tokens.Palette.cyan, Tokens.Palette.blue], startPoint: .top, endPoint: .bottom))
            }
            .font(Tokens.Typography.title)
            .accessibilityElement()
            .accessibilityLabel("MacDeepClean")
            Text(L("Version %@", version)).font(Tokens.Typography.body).foregroundStyle(Tokens.Palette.textSecondary)
                .accessibilityIdentifier("aboutVersion")
            Text(SplashView.author).font(Tokens.Typography.bodyStrong)
                .padding(.top, Tokens.Spacing.s)
                .accessibilityIdentifier("aboutAuthor")
            HStack(spacing: Tokens.Spacing.l) {
                Button { openURL(SystemLinks.website) } label: { Label("ividi.dev", systemImage: "globe") }
                    .accessibilityIdentifier("aboutWebsite")
                Button { openURL(SystemLinks.github) } label: { Label("github.com/VidiPT89", systemImage: "chevron.left.forwardslash.chevron.right") }
                    .accessibilityIdentifier("aboutGitHub")
            }
            .buttonStyle(.link)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(Tokens.Spacing.xl)
    }
}
