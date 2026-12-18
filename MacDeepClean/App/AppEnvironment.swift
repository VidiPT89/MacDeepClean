import CleanCore
import Foundation

/// How this launch was started: normally, in demo mode, or by the tests.
enum AppEnvironment {
    static let arguments = ProcessInfo.processInfo.arguments

    /// Started by the UI tests: sample files, clean storage, English, no opening presentation.
    static let isUITesting = arguments.contains("-uiTesting")
    /// Hosting the unit tests.
    static let isUnitTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    static let isTesting = isUITesting || isUnitTesting
    /// Start on the sample files (also used to take the screenshots).
    static let startsInDemo = isTesting || arguments.contains("-demo")
    /// The UI test of the opening presentation asks for it explicitly.
    static let forcesSplash = arguments.contains("-showSplash")
    /// Keeps the presentation on screen until it is dismissed by hand, so a test has time to read it.
    static let holdsSplash = arguments.contains("-holdSplash")
    static let skipsOnboarding = isTesting || arguments.contains("-skipOnboarding")

    static let forcedLanguage = value(after: "-language")
    static let forcedAppearance = value(after: "-appearance")
    static let initialModule = value(after: "-module")
    /// Opens Settings on the given tab as soon as the window is up (screenshots).
    static let initialSettingsTab = value(after: "-settingsTab")
    /// Runs a scan as soon as the window opens (screenshots).
    static let autoScan = arguments.contains("-autoScan")

    private static func value(after flag: String) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    private static let usesScratchStorage = isTesting || arguments.contains("-scratchStorage")

    /// Where history and switched-off startup items are kept.
    static let storage: URL = {
        let fm = FileManager.default
        let folder: URL
        if usesScratchStorage {
            folder = fm.temporaryDirectory.appendingPathComponent("MacDeepClean-Scratch-\(ProcessInfo.processInfo.processIdentifier)")
        } else {
            let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            folder = support.appendingPathComponent("MacDeepClean")
        }
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    /// Settings. Tests and screenshots get an empty, throwaway set.
    nonisolated(unsafe) static let defaults: UserDefaults = {
        guard usesScratchStorage else { return .standard }
        let name = "dev.ividi.MacDeepClean.scratch"
        UserDefaults.standard.removePersistentDomain(forName: name)
        return UserDefaults(suiteName: name) ?? .standard
    }()

    static let demoBase = FileManager.default.temporaryDirectory
        .appendingPathComponent("MacDeepClean-Demo-\(ProcessInfo.processInfo.processIdentifier)")

    /// Removes what an earlier launch left in the temporary folder if it did not get to tidy up, for example after a crash.
    /// Only folders this app names itself, and only when the process that made them is gone.
    static func removeStaleTemporaryFiles() {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: fm.temporaryDirectory.path)) ?? []
        for name in names {
            guard let prefix = ["MacDeepClean-Demo-", "MacDeepClean-Scratch-"].first(where: name.hasPrefix),
                  let pid = Int32(name.dropFirst(prefix.count)), pid != ProcessInfo.processInfo.processIdentifier,
                  kill(pid, 0) != 0, errno == ESRCH else { continue }
            try? fm.removeItem(at: fm.temporaryDirectory.appendingPathComponent(name))
        }
    }

    /// Removes the sample files and scratch storage of this launch.
    static func removeTemporaryFiles() {
        try? FileManager.default.removeItem(at: demoBase)
        if usesScratchStorage { try? FileManager.default.removeItem(at: storage) }
    }
}
