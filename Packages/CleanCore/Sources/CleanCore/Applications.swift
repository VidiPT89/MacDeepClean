import CoreServices
import Foundation

public struct InstalledApp: Identifiable, Sendable, Hashable {
    public var id: String { url.path }
    public let url: URL
    public let name: String
    public let bundleID: String
    public let version: String
    public let lastUsed: Date?
    /// Part of macOS: shown locked, never removable.
    public let isProtected: Bool
}

public enum AppInventory {
    /// Apple apps the user installs and may remove like any other.
    static let removableApplePrefixes = [
        "com.apple.dt.", "com.apple.iWork.", "com.apple.garageband", "com.apple.iMovieApp", "com.apple.FinalCut",
        "com.apple.logic", "com.apple.TestFlight", "com.apple.configurator", "com.apple.Transporter",
        "com.apple.SFSymbols", "com.apple.RealityComposer", "com.apple.mainstage", "com.apple.Compressor",
        "com.apple.motionapp"
    ]

    static func plist(of bundle: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: bundle.appendingPathComponent("Contents/Info.plist")) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }

    public static func bundleID(of bundle: URL) -> String? {
        plist(of: bundle)?["CFBundleIdentifier"] as? String
    }

    public static func isProtected(bundle: URL) -> Bool {
        var info = stat()
        if lstat(bundle.path, &info) == 0, (info.st_flags & 0x0008_0000) != 0 { return true } // SF_RESTRICTED
        let resolved = bundle.canonical.path
        if resolved.hasPrefix("/System/") { return true }
        guard let id = bundleID(of: bundle), id.hasPrefix("com.apple.") else { return false }
        return !removableApplePrefixes.contains { id.hasPrefix($0) }
    }

    public static func app(at bundle: URL) -> InstalledApp? {
        guard bundle.pathExtension.lowercased() == "app", let info = plist(of: bundle),
              let id = info["CFBundleIdentifier"] as? String else { return nil }
        let name = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String)
            ?? bundle.deletingPathExtension().lastPathComponent
        let version = (info["CFBundleShortVersionString"] as? String) ?? (info["CFBundleVersion"] as? String) ?? ""
        return InstalledApp(url: bundle, name: name, bundleID: id, version: version, lastUsed: lastUsed(bundle),
                            isProtected: isProtected(bundle: bundle))
    }

    static func lastUsed(_ bundle: URL) -> Date? {
        guard let item = MDItemCreateWithURL(nil, bundle as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }

    /// App bundles directly inside a folder, or one level down (as in /Applications/Utilities).
    static func bundles(in dir: URL) -> [URL] {
        var result: [URL] = []
        for child in DiskMeasure.children(of: dir) where !child.lastPathComponent.hasPrefix(".") {
            if child.pathExtension.lowercased() == "app" {
                result.append(child)
            } else if DiskMeasure.attributes(of: child).isDirectory, !Packages.isPackage(path: child.path) {
                result += DiskMeasure.children(of: child).filter { $0.pathExtension.lowercased() == "app" }
            }
        }
        return result
    }

    public static func installedApps(root: FileSystemRoot) -> [InstalledApp] {
        root.applicationDirs.flatMap(bundles(in:)).compactMap(app(at:))
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Identifiers of everything installed, including the apps that ship with macOS.
    public static func installedBundleIDs(root: FileSystemRoot) -> Set<String> {
        var dirs = root.applicationDirs
        if !root.isSimulated {
            dirs.append(URL(fileURLWithPath: "/System/Applications"))
            dirs.append(URL(fileURLWithPath: "/System/Library/CoreServices"))
        }
        return Set(dirs.flatMap(bundles(in:)).compactMap(bundleID(of:)))
    }

    /// The bundle itself, measured.
    public static func bundleItem(for app: InstalledApp) async throws -> CleanItem {
        let size = try DiskMeasure.size(of: app.url)
        let attributes = DiskMeasure.attributes(of: app.url)
        return CleanItem(url: app.url, size: size, modified: attributes.modified, accessed: app.lastUsed,
                         category: .application, safety: .review, kind: .appBundle, group: app.name, isDirectory: true,
                         ownerBundleID: app.bundleID)
    }

    /// Files in the user's Library that belong to the app, found by its bundle identifier.
    public static func relatedItems(for app: InstalledApp, root: FileSystemRoot, exclusions: ExclusionList = .none,
                                    progress: @escaping ProgressHandler = { _ in }) async throws -> [CleanItem] {
        let tracker = ProgressTracker(progress)
        let id = app.bundleID.lowercased()
        let nameMatchLocations: Set<String> = ["Application Support", "Caches", "Logs"]
        // Other installed apps with a longer identifier: "com.acme.notes.beta" is not part of "com.acme.notes".
        let relatives = installedBundleIDs(root: root).map { $0.lowercased() }.filter { $0 != id && $0.count > id.count }
        var items: [CleanItem] = []
        for location in AppDataLocations.all {
            var byName = Set<URL>()
            let matches = DiskMeasure.children(of: root.library(location)).filter { url in
                let name = url.lastPathComponent.lowercased()
                let base = LeftoversScanner.identifier(from: url.lastPathComponent).lowercased()
                if base == id { return true }
                if name.hasPrefix(id + ".") || name.hasSuffix("." + id) {
                    if relatives.contains(where: { base == $0 || base.hasPrefix($0 + ".") || base.hasSuffix("." + $0) }) {
                        return false
                    }
                    // Close to the identifier but not it: shown, and left for the user to tick.
                    byName.insert(url)
                    return true
                }
                if nameMatchLocations.contains(location), name == app.name.lowercased() {
                    byName.insert(url)
                    return true
                }
                return false
            }
            let onlyByName = byName
            items += try await ScanSupport.measure(matches, exclusions: exclusions, tracker: tracker) { url, size, modified, accessed, isDir in
                // A match by name alone is less certain than one by identifier: the user decides.
                CleanItem(url: url, size: size, modified: modified, accessed: accessed, category: .appData,
                          safety: onlyByName.contains(url) ? .review : .safe, kind: .appSupportFile, group: location,
                          isDirectory: isDir, ownerBundleID: app.bundleID)
            }
        }
        return items
    }
}

/// Files left in the Library by apps that are no longer installed.
public struct LeftoversScanner: Scanner {
    public var exclusions: ExclusionList
    /// When nil, the installed apps are read from the root.
    public var installedBundleIDs: Set<String>?

    static let locations = ["Application Support", "Preferences", "Containers", "Saved Application State",
                            "HTTPStorages", "WebKit", "Application Scripts"]
    static let strippedExtensions = ["plist", "savedState", "binarycookies"]
    static let genericWords: Set<String> = ["app", "mac", "macos", "osx", "desktop", "client", "helper", "agent"]

    public init(exclusions: ExclusionList = .none, installedBundleIDs: Set<String>? = nil) {
        self.exclusions = exclusions
        self.installedBundleIDs = installedBundleIDs
    }

    static func identifier(from name: String) -> String {
        for ext in strippedExtensions where name.hasSuffix("." + ext) {
            return String(name.dropLast(ext.count + 1))
        }
        return name
    }

    static func vendor(_ id: String) -> String {
        id.split(separator: ".").prefix(2).joined(separator: ".")
    }

    /// A readable guess at the app an identifier belongs to: "com.acme.notes-mac" gives "Notes Mac".
    static func probableOwner(_ id: String) -> String {
        let parts = id.split(separator: ".").map(String.init)
        let chosen = parts.dropFirst().last { !genericWords.contains($0.lowercased()) } ?? parts.last ?? id
        return chosen.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
            .split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    public func scan(root: FileSystemRoot, progress: @escaping ProgressHandler) async throws -> [CleanItem] {
        let tracker = ProgressTracker(progress)
        let installed = (installedBundleIDs ?? AppInventory.installedBundleIDs(root: root)).map { $0.lowercased() }
        let installedSet = Set(installed)
        let vendors = Set(installed.map(Self.vendor))

        func belongsToInstalledApp(_ id: String) -> Bool {
            if installedSet.contains(id) || vendors.contains(Self.vendor(id)) { return true }
            if installed.contains(where: { id.hasPrefix($0 + ".") || $0.hasPrefix(id + ".") }) { return true }
            // Apps kept outside the Applications folders (a games library, an external drive) are known to the system.
            guard !root.isSimulated,
                  let found = LSCopyApplicationURLsForBundleIdentifier(id as CFString, nil)?.takeRetainedValue() as? [URL]
            else { return false }
            return !found.isEmpty
        }

        var items: [CleanItem] = []
        for location in Self.locations {
            let orphans = DiskMeasure.children(of: root.library(location)).filter { url in
                let id = Self.identifier(from: url.lastPathComponent).lowercased()
                guard ScanSupport.looksLikeBundleID(id) else { return false }
                if id.hasPrefix("com.apple.") || id.hasPrefix("group.") || id == "dev.ividi.macdeepclean" { return false }
                return !belongsToInstalledApp(id)
            }
            items += try await ScanSupport.measure(orphans, exclusions: exclusions, tracker: tracker) { url, size, modified, accessed, isDir in
                let id = Self.identifier(from: url.lastPathComponent)
                return CleanItem(url: url, size: size, modified: modified, accessed: accessed, category: .leftovers,
                                 safety: .review, kind: .leftover, group: Self.probableOwner(id), detail: id,
                                 isDirectory: isDir, ownerBundleID: id)
            }
        }
        return items
    }
}
