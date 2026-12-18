import Foundation
import os

/// Why the guard would not let an item be removed.
public enum Refusal: String, Error, Sendable, Codable, CaseIterable {
    case protectedLocation
    case outsideAllowedArea
    case symbolicLinkEscape
    case excluded
    case notAnApplication
    case protectedApplication
    case lastCopy
    case changedSinceScan
    case appIsRunning
    case containsProtectedItem
    case appNotRemoved
}

public enum GuardVerdict: Equatable, Sendable {
    case allowed
    case refused(Refusal)

    public var isAllowed: Bool { self == .allowed }
}

/// Keeps a record of everything the guard refused.
public final class RefusalLog: @unchecked Sendable {
    public struct Entry: Sendable, Equatable {
        public let path: String
        public let category: CleanCategory
        public let reason: Refusal
        public let date: Date
    }

    private let lock = NSLock()
    private var stored: [Entry] = []
    private let logger = Logger(subsystem: "dev.ividi.MacDeepClean", category: "DeletionGuard")

    public init() {}

    public var entries: [Entry] {
        lock.lock(); defer { lock.unlock() }
        return stored
    }

    func record(_ path: String, category: CleanCategory, reason: Refusal) {
        logger.notice("Refused \(path, privacy: .private) [\(category.rawValue)]: \(reason.rawValue)")
        lock.lock(); defer { lock.unlock() }
        stored.append(Entry(path: path, category: category, reason: reason, date: Date()))
        if stored.count > 2000 { stored.removeFirst(stored.count - 2000) }
    }
}

/// The single gate every removal goes through. An item is removed only if it sits inside the
/// area its category is allowed to touch and outside every protected location.
public struct DeletionGuard: Sendable {
    public let root: FileSystemRoot
    public let exclusions: ExclusionList
    public let log: RefusalLog

    public init(root: FileSystemRoot, exclusions: ExclusionList = .none, log: RefusalLog = RefusalLog()) {
        self.root = root
        self.exclusions = exclusions
        self.log = log
    }

    static let standardHomeFolders = ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public",
                                      "Library", "Applications"]
    static let protectedHomeTrees = [
        "Library/Keychains", "Library/Mail", "Library/Messages", "Library/Mobile Documents", ".ssh", ".gnupg",
        "Library/Safari", "Library/Calendars", "Library/Accounts", "Library/Application Support/AddressBook",
        "Library/Application Support/com.apple.TCC", "Library/CloudStorage"
    ]
    static let protectedLibraryExtensions: Set<String> = ["photoslibrary", "musiclibrary", "tvlibrary"]
    static let passwordManagerMarkers = ["1password", "agilebits", "bitwarden", "keepass", "lastpass", "dashlane",
                                         "enpass", "nordpass", "keepersecurity", "strongbox", "com.apple.passwords"]
    static let systemTrees = ["/System", "/usr", "/bin", "/sbin", "/private", "/var", "/etc", "/tmp", "/opt",
                              "/cores", "/dev", "/Library"]

    /// Decides whether `url` may be removed as part of `category`.
    /// - Parameter scope: folders the user picked for this operation (large files, duplicates).
    /// - Parameter deep: also look inside a folder for protected items. Used right before removing, because it reads the whole folder.
    public func evaluate(_ url: URL, category: CleanCategory, scope: [URL] = [], deep: Bool = false) -> GuardVerdict {
        var verdict = decide(url, category: category, scope: scope)
        if deep, verdict.isAllowed, category == .diskMap, containsProtectedItem(url) {
            verdict = .refused(.containsProtectedItem)
        }
        if case .refused(let reason) = verdict {
            log.record(url.path, category: category, reason: reason)
        }
        return verdict
    }

    private func decide(_ url: URL, category: CleanCategory, scope: [URL]) -> GuardVerdict {
        // Normalise first: no "..", and the real location of the folder the entry lives in.
        let lexical = url.standardizedFileURL
        let location = lexical.deletingLastPathComponent().canonical.appendingPathComponent(lexical.lastPathComponent)
        if let refusal = check(location, category: category, scope: scope) { return .refused(refusal) }

        // If the entry is itself a link, what it points to must also be inside the allowed area.
        // In the Trash a link is deleted as a link, so where it points does not matter.
        let target = lexical.canonical
        if category != .trash, target.path != location.path, check(target, category: category, scope: scope) != nil {
            return .refused(.symbolicLinkEscape)
        }
        return .allowed
    }

    private func check(_ url: URL, category: CleanCategory, scope: [URL]) -> Refusal? {
        if exclusions.protects(url) { return .excluded }
        if let refusal = checkSystem(url, category: category) { return refusal }
        // Items already in the Trash are judged only by where they are, not by their names.
        if category != .trash, let refusal = checkHome(url) { return refusal }
        return checkAllowedArea(url, category: category, scope: scope)
    }

    private func checkSystem(_ url: URL, category: CleanCategory) -> Refusal? {
        if let base = root.sandboxBase {
            // A simulated root can never reach anything outside its own folder.
            guard url.isInside(base) else { return .outsideAllowedArea }
            if url.isSameOrInside(base.appendingPathComponent("System")) { return .protectedLocation }
        } else {
            for tree in Self.systemTrees where url.isSameOrInside(URL(fileURLWithPath: tree)) {
                return .protectedLocation
            }
        }
        if url.isSameOrInside(root.systemLibrary) { return .protectedLocation }
        if category != .application {
            for dir in root.applicationDirs where url.isSameOrInside(dir.canonical) { return .protectedLocation }
        }
        if category != .trash, url.isSameOrInside(root.volumes) {
            // External volumes are only reachable through folders the user picked.
            if category != .largeFiles && category != .duplicates { return .protectedLocation }
        }
        return nil
    }

    private func checkHome(_ url: URL) -> Refusal? {
        let home = root.home
        if url.path == home.path || home.isInside(url) { return .protectedLocation }
        var relative = Substring(url.path)
        if url.isInside(home) {
            for folder in Self.standardHomeFolders where url.path == home.appendingPathComponent(folder).path {
                return .protectedLocation
            }
            for tree in Self.protectedHomeTrees where url.isSameOrInside(home.appendingPathComponent(tree)) {
                return .protectedLocation
            }
            relative = url.path.dropFirst(home.path.count)
        } else {
            // Other people's home folders are theirs. The shared folder is for everyone.
            let users = home.deletingLastPathComponent()
            if url.isInside(users), !url.isInside(users.appendingPathComponent("Shared")) { return .protectedLocation }
            if let base = root.sandboxBase, url.isInside(base) { relative = url.path.dropFirst(base.path.count) }
        }
        // Photo and music libraries and password managers are off limits wherever they are kept.
        for component in relative.split(separator: "/") where Self.isProtectedName(component) {
            return .protectedLocation
        }
        return nil
    }

    static func isProtectedName(_ name: Substring) -> Bool {
        let lower = name.lowercased()
        if let dot = lower.lastIndex(of: "."),
           protectedLibraryExtensions.contains(String(lower[lower.index(after: dot)...])) {
            return true
        }
        return passwordManagerMarkers.contains { lower.contains($0) }
    }

    /// A folder is only as removable as what it holds. When it is too big to check, it stays.
    func containsProtectedItem(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values?.isDirectory == true, values?.isSymbolicLink != true, !Packages.isPackage(path: url.path) else { return false }
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { return true }
        var seen = 0
        for case let child as URL in enumerator {
            seen += 1
            if seen > 300_000 { return true }
            if Self.isProtectedName(Substring(child.lastPathComponent)) { return true }
            if Packages.isPackage(path: child.path) { enumerator.skipDescendants() }
        }
        return false
    }

    private func checkAllowedArea(_ url: URL, category: CleanCategory, scope: [URL]) -> Refusal? {
        let library = root.library.canonical
        switch category {
        case .application:
            guard url.pathExtension.lowercased() == "app" else { return .notAnApplication }
            guard let dir = root.applicationDirs.map(\.canonical).first(where: { url.isInside($0) }) else {
                return .outsideAllowedArea
            }
            // Never an app nested inside another app.
            let inner = url.deletingLastPathComponent().path.dropFirst(dir.path.count)
            if inner.contains(".app") { return .notAnApplication }
            if AppInventory.isProtected(bundle: url) { return .protectedApplication }
            return nil

        case .largeFiles, .duplicates:
            guard scope.map(\.canonical).contains(where: { url.isInside($0) }) else { return .outsideAllowedArea }
            if url.isSameOrInside(library) { return .protectedLocation }
            if isInsidePackage(url) { return .protectedLocation }
            return nil

        case .nodeModules:
            guard url.lastPathComponent == "node_modules", url.isInside(root.home.canonical) else {
                return .outsideAllowedArea
            }
            return url.isSameOrInside(library) ? .protectedLocation : nil

        case .diskMap:
            guard url.isInside(root.home.canonical) else { return .outsideAllowedArea }
            // Nothing directly inside ~/Library: those folders belong to the system.
            if url.deletingLastPathComponent().path == library.path { return .protectedLocation }
            return nil

        case .trash:
            return root.trashLocations.map(\.canonical).contains(where: { url.isInside($0) }) ? nil : .outsideAllowedArea

        default:
            let roots = Self.allowedRoots(for: category, root: root).map(\.canonical)
            return roots.contains(where: { url.isInside($0) }) ? nil : .outsideAllowedArea
        }
    }

    private func isInsidePackage(_ url: URL) -> Bool {
        var current = url.deletingLastPathComponent()
        while current.path.count > 1 {
            if Packages.isPackage(path: current.path) { return true }
            current = current.deletingLastPathComponent()
        }
        return false
    }

    /// Folders whose contents a category may remove. The folders themselves are never removed.
    public static func allowedRoots(for category: CleanCategory, root: FileSystemRoot) -> [URL] {
        switch category {
        case .appCaches:
            return [root.caches]
        case .logs:
            return [root.library("Logs")]
        case .browserCaches:
            return BrowserCatalog.all.flatMap { $0.cacheFolders }.map { root.library($0) }
        case .mailDownloads:
            return [root.library("Containers/com.apple.mail/Data/Library/Mail Downloads")]
        case .oldInstallers:
            return [root.home("Downloads")]
        case .deviceBackups:
            return [root.library("Application Support/MobileSync/Backup")]
        case .xcode:
            return XcodeLocations.all.map { root.library($0.path) }
        case .devCaches:
            return DeveloperTools.all.map { root.home($0.path) }
        case .appData, .leftovers:
            return AppDataLocations.all.map { root.library($0) }
        case .nodeModules, .largeFiles, .duplicates, .diskMap:
            return [root.home]
        case .application:
            return root.applicationDirs
        case .trash:
            return root.trashLocations
        }
    }
}

/// Library folders where apps keep their own files, searched by bundle identifier.
public enum AppDataLocations {
    public static let all = [
        "Application Support", "Caches", "Preferences", "Containers", "Group Containers", "Saved Application State",
        "HTTPStorages", "WebKit", "Logs", "LaunchAgents", "Application Scripts", "Cookies"
    ]
}
