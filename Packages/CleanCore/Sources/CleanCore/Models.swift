import Foundation

/// How confident the engine is that removing an item has no side effects.
public enum SafetyLevel: String, Codable, Sendable, CaseIterable {
    /// Regenerated automatically by the system or the owning app.
    case safe
    /// Probably unneeded, but the user should look before removing.
    case review
    /// A personal file. Never selected automatically.
    case personal
}

/// The tools the app offers. Each category of item belongs to one of them.
public enum CleanModule: String, Codable, Sendable, CaseIterable {
    case systemJunk, developer, largeFiles, duplicates, uninstaller, leftovers, startup, diskMap, trash
}

public enum CleanCategory: String, Codable, Sendable, CaseIterable {
    case appCaches, logs, browserCaches, mailDownloads, oldInstallers, deviceBackups
    case xcode, devCaches, nodeModules
    case largeFiles, duplicates
    case application, appData, leftovers
    case diskMap, trash

    public var module: CleanModule {
        switch self {
        case .appCaches, .logs, .browserCaches, .mailDownloads, .oldInstallers, .deviceBackups: .systemJunk
        case .xcode, .devCaches, .nodeModules: .developer
        case .largeFiles: .largeFiles
        case .duplicates: .duplicates
        case .application, .appData: .uninstaller
        case .leftovers: .leftovers
        case .diskMap: .diskMap
        case .trash: .trash
        }
    }
}

/// What an item is, so the interface can explain it in the user's language.
public enum ItemKind: String, Codable, Sendable {
    case appCache, logFile, crashReport, browserCache, mailDownload, installer, deviceBackup
    case derivedData, simulatorCache, deviceSupport, previewCache, xcodeArchive
    case packageCache, nodeModules
    case personalFile, duplicate
    case appBundle, appSupportFile, leftover
    case trashed, other
}

public enum FileKind: String, Codable, Sendable, CaseIterable {
    case video, image, archive, diskImage, document, other

    private static let table: [FileKind: Set<String>] = [
        .video: ["mp4", "mov", "m4v", "mkv", "avi", "wmv", "webm", "mpg", "mpeg", "flv", "mts"],
        .image: ["jpg", "jpeg", "png", "heic", "heif", "tiff", "tif", "gif", "bmp", "raw", "cr2", "cr3", "nef",
                 "arw", "dng", "psd", "webp", "svg"],
        .archive: ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "zst"],
        .diskImage: ["dmg", "iso", "img", "sparseimage", "sparsebundle", "pkg"],
        .document: ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "txt", "rtf",
                    "md", "csv", "epub"]
    ]

    public static func of(_ url: URL) -> FileKind {
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty else { return .other }
        for (kind, extensions) in table where extensions.contains(ext) { return kind }
        return .other
    }
}

/// One thing the user can decide to remove.
public struct CleanItem: Identifiable, Hashable, Sendable, Codable {
    public var id: String { url.path }
    public var url: URL
    /// Space the item really takes on disk, in bytes.
    public var size: Int64
    public var modified: Date?
    public var accessed: Date?
    public var category: CleanCategory
    public var safety: SafetyLevel
    public var kind: ItemKind
    /// Heading the item is shown under (an app, a browser, a tool).
    public var group: String
    /// Extra context: project name, device and date, probable owner.
    public var detail: String?
    public var isDirectory: Bool
    /// Bundle identifier of the app that owns the item, when known.
    public var ownerBundleID: String?
    /// The owning app is open, so the item should not be removed now.
    public var ownerIsRunning: Bool
    /// Whether the interface should tick the item by default.
    public var preselected: Bool

    public init(url: URL, size: Int64, modified: Date? = nil, accessed: Date? = nil, category: CleanCategory,
                safety: SafetyLevel, kind: ItemKind, group: String, detail: String? = nil, isDirectory: Bool = false,
                ownerBundleID: String? = nil, ownerIsRunning: Bool = false, preselected: Bool? = nil) {
        self.url = url
        self.size = size
        self.modified = modified
        self.accessed = accessed
        self.category = category
        self.safety = safety
        self.kind = kind
        self.group = group
        self.detail = detail
        self.isDirectory = isDirectory
        self.ownerBundleID = ownerBundleID
        self.ownerIsRunning = ownerIsRunning
        self.preselected = (preselected ?? (safety == .safe)) && !ownerIsRunning && safety == .safe
    }

    public var name: String { url.lastPathComponent }
    public var fileKind: FileKind { FileKind.of(url) }
}

public struct ScanProgress: Sendable {
    public var currentPath: String
    public var itemsFound: Int
    public var bytesFound: Int64
    /// 0...1 when the scanner can estimate it.
    public var fraction: Double?

    public init(currentPath: String = "", itemsFound: Int = 0, bytesFound: Int64 = 0, fraction: Double? = nil) {
        self.currentPath = currentPath
        self.itemsFound = itemsFound
        self.bytesFound = bytesFound
        self.fraction = fraction
    }
}

public typealias ProgressHandler = @Sendable (ScanProgress) -> Void

/// A unit of analysis. Scanners never use fixed absolute paths: everything starts from the root.
public protocol Scanner: Sendable {
    func scan(root: FileSystemRoot, progress: @escaping ProgressHandler) async throws -> [CleanItem]
}

/// Paths the user asked the app never to analyse or touch.
public struct ExclusionList: Sendable, Hashable, Codable {
    public private(set) var paths: [String]

    public init(_ paths: [String] = []) {
        self.paths = paths.map(Self.normalise)
    }

    public static let none = ExclusionList()

    private static func normalise(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    public func contains(_ url: URL) -> Bool { contains(path: url.path) }

    public func contains(path: String) -> Bool {
        guard !paths.isEmpty else { return false }
        return paths.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    /// True when the URL is excluded or holds something that is, so it must be left where it is.
    public func protects(_ url: URL) -> Bool {
        guard !paths.isEmpty else { return false }
        let prefix = url.path + "/"
        return contains(url) || paths.contains { $0.hasPrefix(prefix) }
    }

    public mutating func add(_ url: URL) {
        let path = Self.normalise(url.path)
        if !paths.contains(path) { paths.append(path) }
    }

    public mutating func remove(_ path: String) {
        paths.removeAll { $0 == path }
    }
}

/// Folders that the Finder shows as a single file. The engine never looks inside them.
public enum Packages {
    public static let extensions: Set<String> = [
        "app", "bundle", "framework", "plugin", "kext", "appex", "xpc", "photoslibrary", "musiclibrary", "tvlibrary",
        "xcodeproj", "xcworkspace", "xcarchive", "playground", "rtfd", "pages", "numbers", "key", "fcpbundle",
        "imovielibrary", "logicx", "band", "sparsebundle", "photolibrary", "aplibrary", "lproj", "docset",
        "prefpane", "saver", "qlgenerator", "component", "dsym", "scptd", "mpkg", "theater"
    ]

    public static func isPackage(path: String) -> Bool {
        guard let dot = path.lastIndex(of: "."), let slash = path.lastIndex(of: "/"), dot > slash else { return false }
        return extensions.contains(path[path.index(after: dot)...].lowercased())
    }
}
