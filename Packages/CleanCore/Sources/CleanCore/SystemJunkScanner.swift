import Foundation

public struct Browser: Sendable {
    public let name: String
    public let bundleID: String
    /// Cache folders, relative to ~/Library. Only caches: never history, cookies, passwords or sessions.
    public let cacheFolders: [String]
}

public enum BrowserCatalog {
    public static let all = [
        Browser(name: "Safari", bundleID: "com.apple.Safari",
                cacheFolders: ["Caches/com.apple.Safari", "Containers/com.apple.Safari/Data/Library/Caches"]),
        Browser(name: "Google Chrome", bundleID: "com.google.Chrome",
                cacheFolders: ["Caches/Google/Chrome", "Caches/com.google.Chrome"]),
        Browser(name: "Firefox", bundleID: "org.mozilla.firefox",
                cacheFolders: ["Caches/Firefox", "Caches/org.mozilla.firefox"]),
        Browser(name: "Microsoft Edge", bundleID: "com.microsoft.edgemac",
                cacheFolders: ["Caches/Microsoft Edge", "Caches/com.microsoft.edgemac"]),
        Browser(name: "Brave", bundleID: "com.brave.Browser",
                cacheFolders: ["Caches/BraveSoftware", "Caches/com.brave.Browser"]),
        Browser(name: "Arc", bundleID: "company.thebrowser.Browser",
                cacheFolders: ["Caches/Arc", "Caches/company.thebrowser.Browser"])
    ]

    /// Names directly inside ~/Library/Caches that belong to a browser.
    static let claimedCacheNames: Set<String> = Set(all.flatMap(\.cacheFolders).compactMap { folder in
        let parts = folder.split(separator: "/")
        return parts.first == "Caches" && parts.count > 1 ? String(parts[1]) : nil
    })
}

/// Caches, logs, browser caches, Mail downloads, old installers and device backups.
public struct SystemJunkScanner: Scanner {
    public var exclusions: ExclusionList
    public var runningBundleIDs: Set<String>
    public var installerAgeDays: Int
    public var categories: Set<CleanCategory>
    public var now: Date

    /// Caches that are better left alone because the system rebuilds them slowly or relies on them.
    static let skippedCacheNames: Set<String> = [
        "CloudKit", "com.apple.HomeKit", "com.apple.homed", "FamilyCircle", "com.apple.containermanagerd",
        "com.apple.Safari.SafeBrowsing", "com.apple.ap.adprivacyd", "com.apple.cloudd", "com.apple.bird",
        "dev.ividi.MacDeepClean"
    ]
    static let installerExtensions: Set<String> = ["dmg", "pkg", "zip"]

    public init(exclusions: ExclusionList = .none, runningBundleIDs: Set<String> = [], installerAgeDays: Int = 30,
                categories: Set<CleanCategory> = [.appCaches, .logs, .browserCaches, .mailDownloads, .oldInstallers,
                                                  .deviceBackups],
                now: Date = Date()) {
        self.exclusions = exclusions
        self.runningBundleIDs = runningBundleIDs
        self.installerAgeDays = installerAgeDays
        self.categories = categories
        self.now = now
    }

    public func scan(root: FileSystemRoot, progress: @escaping ProgressHandler) async throws -> [CleanItem] {
        let tracker = ProgressTracker(progress)
        var items: [CleanItem] = []
        if categories.contains(.appCaches) { items += try await appCaches(root, tracker) }
        if categories.contains(.logs) { items += try await logs(root, tracker) }
        if categories.contains(.browserCaches) { items += try await browserCaches(root, tracker) }
        if categories.contains(.mailDownloads) { items += try await mailDownloads(root, tracker) }
        if categories.contains(.oldInstallers) { items += try await oldInstallers(root, tracker) }
        if categories.contains(.deviceBackups) { items += try await deviceBackups(root, tracker) }
        return items
    }

    private func appCaches(_ root: FileSystemRoot, _ tracker: ProgressTracker) async throws -> [CleanItem] {
        let claimed = BrowserCatalog.claimedCacheNames.union(DeveloperTools.claimedCacheNames)
            .union(Self.skippedCacheNames)
        let folders = DiskMeasure.children(of: root.caches).filter { !claimed.contains($0.lastPathComponent) }
        let running = runningBundleIDs
        return try await ScanSupport.measure(folders, exclusions: exclusions, tracker: tracker) { url, size, modified, accessed, isDir in
            let name = url.lastPathComponent
            let owner = ScanSupport.looksLikeBundleID(name) ? name : nil
            return CleanItem(url: url, size: size, modified: modified, accessed: accessed, category: .appCaches,
                             safety: .safe, kind: .appCache, group: name, isDirectory: isDir, ownerBundleID: owner,
                             ownerIsRunning: owner.map(running.contains) ?? false)
        }
    }

    private func logs(_ root: FileSystemRoot, _ tracker: ProgressTracker) async throws -> [CleanItem] {
        let logs = root.library("Logs")
        let reports = logs.appendingPathComponent("DiagnosticReports")
        let plain = DiskMeasure.children(of: logs).filter { $0.lastPathComponent != "DiagnosticReports" }
        var items = try await ScanSupport.measure(plain, exclusions: exclusions, tracker: tracker) { url, size, modified, accessed, isDir in
            CleanItem(url: url, size: size, modified: modified, accessed: accessed, category: .logs, safety: .safe,
                      kind: .logFile, group: "Logs", isDirectory: isDir)
        }
        items += try await ScanSupport.measure(DiskMeasure.children(of: reports), exclusions: exclusions, tracker: tracker) { url, size, modified, accessed, isDir in
            CleanItem(url: url, size: size, modified: modified, accessed: accessed, category: .logs, safety: .safe,
                      kind: .crashReport, group: "DiagnosticReports", isDirectory: isDir)
        }
        return items
    }

    private func browserCaches(_ root: FileSystemRoot, _ tracker: ProgressTracker) async throws -> [CleanItem] {
        var items: [CleanItem] = []
        for browser in BrowserCatalog.all {
            let isRunning = runningBundleIDs.contains(browser.bundleID)
            let entries = browser.cacheFolders.flatMap { DiskMeasure.children(of: root.library($0)) }
            items += try await ScanSupport.measure(entries, exclusions: exclusions, tracker: tracker) { url, size, modified, accessed, isDir in
                CleanItem(url: url, size: size, modified: modified, accessed: accessed, category: .browserCaches,
                          safety: .safe, kind: .browserCache, group: browser.name, isDirectory: isDir,
                          ownerBundleID: browser.bundleID, ownerIsRunning: isRunning)
            }
        }
        return items
    }

    private func mailDownloads(_ root: FileSystemRoot, _ tracker: ProgressTracker) async throws -> [CleanItem] {
        let folder = root.library("Containers/com.apple.mail/Data/Library/Mail Downloads")
        return try await ScanSupport.measure(DiskMeasure.children(of: folder), exclusions: exclusions, tracker: tracker) { url, size, modified, accessed, isDir in
            CleanItem(url: url, size: size, modified: modified, accessed: accessed, category: .mailDownloads,
                      safety: .safe, kind: .mailDownload, group: "Mail", isDirectory: isDir,
                      ownerBundleID: "com.apple.mail")
        }
    }

    private func oldInstallers(_ root: FileSystemRoot, _ tracker: ProgressTracker) async throws -> [CleanItem] {
        let cutoff = now.addingTimeInterval(-Double(installerAgeDays) * 86_400)
        let candidates = DiskMeasure.children(of: root.home("Downloads")).filter { url in
            guard Self.installerExtensions.contains(url.pathExtension.lowercased()) else { return false }
            let attributes = DiskMeasure.attributes(of: url)
            guard !attributes.isDirectory, let modified = attributes.modified else { return false }
            return modified < cutoff
        }
        return try await ScanSupport.measure(candidates, exclusions: exclusions, tracker: tracker) { url, size, modified, accessed, _ in
            CleanItem(url: url, size: size, modified: modified, accessed: accessed, category: .oldInstallers,
                      safety: .review, kind: .installer, group: "Downloads")
        }
    }

    private func deviceBackups(_ root: FileSystemRoot, _ tracker: ProgressTracker) async throws -> [CleanItem] {
        let folder = root.library("Application Support/MobileSync/Backup")
        let backups = DiskMeasure.children(of: folder).filter { DiskMeasure.attributes(of: $0).isDirectory }
        return try await ScanSupport.measure(backups, exclusions: exclusions, tracker: tracker) { url, size, modified, accessed, _ in
            let info = Self.backupInfo(url)
            return CleanItem(url: url, size: size, modified: info.date ?? modified, accessed: accessed,
                             category: .deviceBackups, safety: .review, kind: .deviceBackup,
                             group: info.device ?? url.lastPathComponent, detail: info.model, isDirectory: true)
        }
    }

    static func backupInfo(_ backup: URL) -> (device: String?, model: String?, date: Date?) {
        guard let data = try? Data(contentsOf: backup.appendingPathComponent("Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return (nil, nil, nil)
        }
        return (plist["Device Name"] as? String, plist["Product Name"] as? String, plist["Last Backup Date"] as? Date)
    }
}
