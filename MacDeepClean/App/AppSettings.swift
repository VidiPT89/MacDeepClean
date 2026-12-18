import AppKit
import CleanCore
import Observation
import ServiceManagement

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum ReminderFrequency: String, CaseIterable, Identifiable {
    case off, weekly, monthly
    var id: String { rawValue }
}

/// Everything the user can change in Settings, saved as soon as it changes.
@MainActor @Observable
final class AppSettings {
    static let shared = AppSettings()
    private let defaults = AppEnvironment.defaults

    static let smartCategories: [CleanCategory] = [.appCaches, .logs, .browserCaches, .mailDownloads, .oldInstallers,
                                                   .deviceBackups, .xcode, .devCaches, .nodeModules]
    static let sizeChoices = [50, 100, 500, 1000]
    static let installerAgeChoices = [7, 30, 90, 180]
    static let projectAgeChoices = [30, 60, 120, 365]
    static let thresholdChoices = [80, 85, 90, 95]

    var appearance: AppAppearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance"); applyAppearance() } }
    var showMenuBarIcon: Bool { didSet { defaults.set(showMenuBarIcon, forKey: "showMenuBarIcon") } }
    var soundsEnabled: Bool { didSet { defaults.set(soundsEnabled, forKey: "soundsEnabled") } }
    var showSplash: Bool { didSet { defaults.set(showSplash, forKey: "showSplash") } }
    var onboardingDone: Bool { didSet { defaults.set(onboardingDone, forKey: "onboardingDone") } }
    var smartCategories: Set<CleanCategory> {
        didSet { defaults.set(smartCategories.map(\.rawValue).sorted(), forKey: "smartCategories") }
    }
    var installerAgeDays: Int { didSet { defaults.set(installerAgeDays, forKey: "installerAgeDays") } }
    var projectAgeDays: Int { didSet { defaults.set(projectAgeDays, forKey: "projectAgeDays") } }
    var largeFileMinimumMB: Int { didSet { defaults.set(largeFileMinimumMB, forKey: "largeFileMinimumMB") } }
    var exclusions: [String] { didSet { defaults.set(exclusions, forKey: "exclusions") } }
    var reminderFrequency: ReminderFrequency {
        didSet { defaults.set(reminderFrequency.rawValue, forKey: "reminderFrequency"); Reminders.reschedule(self) }
    }
    var diskAlertEnabled: Bool { didSet { defaults.set(diskAlertEnabled, forKey: "diskAlertEnabled") } }
    var diskAlertThreshold: Int { didSet { defaults.set(diskAlertThreshold, forKey: "diskAlertThreshold") } }
    private(set) var launchAtLogin: Bool

    private init() {
        let d = AppEnvironment.defaults
        func bool(_ key: String, _ fallback: Bool) -> Bool { d.object(forKey: key) == nil ? fallback : d.bool(forKey: key) }
        func int(_ key: String, _ fallback: Int) -> Int { d.object(forKey: key) == nil ? fallback : d.integer(forKey: key) }

        appearance = (AppEnvironment.forcedAppearance ?? d.string(forKey: "appearance")).flatMap(AppAppearance.init) ?? .system
        showMenuBarIcon = bool("showMenuBarIcon", true)
        soundsEnabled = bool("soundsEnabled", !AppEnvironment.isTesting)
        showSplash = bool("showSplash", true)
        onboardingDone = bool("onboardingDone", false) || AppEnvironment.skipsOnboarding
        if let stored = d.stringArray(forKey: "smartCategories") {
            smartCategories = Set(stored.compactMap(CleanCategory.init))
        } else {
            smartCategories = Set(Self.smartCategories)
        }
        installerAgeDays = int("installerAgeDays", 30)
        projectAgeDays = int("projectAgeDays", 60)
        largeFileMinimumMB = int("largeFileMinimumMB", 50)
        exclusions = d.stringArray(forKey: "exclusions") ?? []
        reminderFrequency = d.string(forKey: "reminderFrequency").flatMap(ReminderFrequency.init) ?? .off
        diskAlertEnabled = bool("diskAlertEnabled", false)
        diskAlertThreshold = int("diskAlertThreshold", 90)
        launchAtLogin = !AppEnvironment.isTesting && SMAppService.mainApp.status == .enabled
    }

    var exclusionList: ExclusionList { ExclusionList(exclusions) }

    func applyAppearance() {
        NSApp?.appearance = appearance.nsAppearance
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard !AppEnvironment.isTesting else {
            launchAtLogin = enabled
            return
        }
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            // The system refused (for example, the app is not in a folder it accepts). Show the real state.
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func addExclusion(_ url: URL) {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        if !exclusions.contains(path) { exclusions.append(path) }
    }

    /// Forgets every choice and goes back to how the app was on first launch.
    func reset() {
        for key in ["appearance", "showMenuBarIcon", "soundsEnabled", "showSplash", "onboardingDone", "smartCategories",
                    "installerAgeDays", "projectAgeDays", "largeFileMinimumMB", "exclusions", "reminderFrequency",
                    "diskAlertEnabled", "diskAlertThreshold", "largeFolders"] {
            defaults.removeObject(forKey: key)
        }
        appearance = .system
        showMenuBarIcon = true
        soundsEnabled = true
        showSplash = true
        smartCategories = Set(Self.smartCategories)
        installerAgeDays = 30
        projectAgeDays = 60
        largeFileMinimumMB = 50
        exclusions = []
        reminderFrequency = .off
        diskAlertEnabled = false
        diskAlertThreshold = 90
    }
}
