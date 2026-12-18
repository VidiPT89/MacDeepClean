import Foundation

public struct DeveloperTool: Sendable {
    public let name: String
    /// Cache folder, relative to the home folder.
    public let path: String
}

public enum DeveloperTools {
    public static let all = [
        DeveloperTool(name: "Homebrew", path: "Library/Caches/Homebrew"),
        DeveloperTool(name: "npm", path: ".npm/_cacache"),
        DeveloperTool(name: "Yarn", path: "Library/Caches/Yarn"),
        DeveloperTool(name: "pnpm", path: "Library/pnpm/store"),
        DeveloperTool(name: "pip", path: "Library/Caches/pip"),
        DeveloperTool(name: "CocoaPods", path: "Library/Caches/CocoaPods"),
        DeveloperTool(name: "Swift Package Manager", path: "Library/Caches/org.swift.swiftpm"),
        DeveloperTool(name: "Gradle", path: ".gradle/caches"),
        DeveloperTool(name: "Carthage", path: "Library/Caches/org.carthage.CarthageKit")
    ]

    static let claimedCacheNames: Set<String> = Set(all.compactMap { tool in
        let parts = tool.path.split(separator: "/")
        return parts.count == 3 && parts[1] == "Caches" ? String(parts[2]) : nil
    }).union(["com.apple.dt.Xcode"])
}

public struct XcodeLocation: Sendable {
    public let kind: ItemKind
    public let title: String
    /// Relative to ~/Library.
    public let path: String
    public let safety: SafetyLevel
}

public enum XcodeLocations {
    public static let all = [
        XcodeLocation(kind: .derivedData, title: "DerivedData", path: "Developer/Xcode/DerivedData", safety: .safe),
        XcodeLocation(kind: .simulatorCache, title: "Simulator caches", path: "Developer/CoreSimulator/Caches", safety: .safe),
        XcodeLocation(kind: .deviceSupport, title: "iOS DeviceSupport", path: "Developer/Xcode/iOS DeviceSupport", safety: .safe),
        XcodeLocation(kind: .previewCache, title: "Previews", path: "Developer/Xcode/UserData/Previews", safety: .safe),
        XcodeLocation(kind: .appCache, title: "Xcode cache", path: "Caches/com.apple.dt.Xcode", safety: .safe),
        XcodeLocation(kind: .xcodeArchive, title: "Archives", path: "Developer/Xcode/Archives", safety: .review)
    ]
}

/// Xcode build products, package manager caches and forgotten `node_modules` folders.
public struct DeveloperScanner: Scanner {
    public var exclusions: ExclusionList
    public var runningBundleIDs: Set<String>
    public var nodeModulesAgeDays: Int
    public var categories: Set<CleanCategory>
    public var now: Date

    /// Home folders never searched for projects.
    static let skippedProjectFolders: Set<String> = ["Library", "Applications", "Music", "Pictures", "Movies", "Public"]
    static let maxProjectDepth = 6

    public init(exclusions: ExclusionList = .none, runningBundleIDs: Set<String> = [], nodeModulesAgeDays: Int = 60,
                categories: Set<CleanCategory> = [.xcode, .devCaches, .nodeModules], now: Date = Date()) {
        self.exclusions = exclusions
        self.runningBundleIDs = runningBundleIDs
        self.nodeModulesAgeDays = nodeModulesAgeDays
        self.categories = categories
        self.now = now
    }

    public func scan(root: FileSystemRoot, progress: @escaping ProgressHandler) async throws -> [CleanItem] {
        let tracker = ProgressTracker(progress)
        var items: [CleanItem] = []
        if categories.contains(.xcode) { items += try await xcode(root, tracker) }
        if categories.contains(.devCaches) { items += try await toolCaches(root, tracker) }
        if categories.contains(.nodeModules) { items += try await nodeModules(root, tracker) }
        return items
    }

    private func xcode(_ root: FileSystemRoot, _ tracker: ProgressTracker) async throws -> [CleanItem] {
        let xcodeIsRunning = runningBundleIDs.contains("com.apple.dt.Xcode")
        var items: [CleanItem] = []
        for location in XcodeLocations.all {
            let children = DiskMeasure.children(of: root.library(location.path))
            // The newest device support folder is still useful: keep it unless the user ticks it.
            let newest = location.kind == .deviceSupport ? Self.newestVersion(children) : nil
            items += try await ScanSupport.measure(children, exclusions: exclusions, tracker: tracker) { url, size, modified, accessed, isDir in
                CleanItem(url: url, size: size, modified: modified, accessed: accessed, category: .xcode,
                          safety: location.safety, kind: location.kind, group: location.title, isDirectory: isDir,
                          ownerBundleID: "com.apple.dt.Xcode", ownerIsRunning: xcodeIsRunning && location.kind != .xcodeArchive,
                          preselected: url != newest)
            }
        }
        return items
    }

    static func newestVersion(_ folders: [URL]) -> URL? {
        func version(_ url: URL) -> [Int] {
            let head = url.lastPathComponent.split(separator: " ").first { $0.first?.isNumber == true } ?? ""
            return head.split(separator: ".").map { Int($0) ?? 0 }
        }
        return folders.max { a, b in
            let (va, vb) = (version(a), version(b))
            return va == vb ? a.lastPathComponent < b.lastPathComponent : va.lexicographicallyPrecedes(vb)
        }
    }

    private func toolCaches(_ root: FileSystemRoot, _ tracker: ProgressTracker) async throws -> [CleanItem] {
        var items: [CleanItem] = []
        for tool in DeveloperTools.all {
            let children = DiskMeasure.children(of: root.home(tool.path))
            items += try await ScanSupport.measure(children, exclusions: exclusions, tracker: tracker) { url, size, modified, accessed, isDir in
                CleanItem(url: url, size: size, modified: modified, accessed: accessed, category: .devCaches,
                          safety: .safe, kind: .packageCache, group: tool.name, isDirectory: isDir)
            }
        }
        return items
    }

    private func nodeModules(_ root: FileSystemRoot, _ tracker: ProgressTracker) async throws -> [CleanItem] {
        let cutoff = now.addingTimeInterval(-Double(nodeModulesAgeDays) * 86_400)
        let searchRoots = DiskMeasure.children(of: root.home).filter { url in
            let name = url.lastPathComponent
            return !name.hasPrefix(".") && !Self.skippedProjectFolders.contains(name)
                && DiskMeasure.attributes(of: url).isDirectory
        }
        var found: [URL] = []
        try FileWalker.walk(searchRoots) { entry in
            guard entry.isDirectory else { return .proceed }
            if exclusions.contains(path: entry.path) || entry.level > Self.maxProjectDepth { return .skipContents }
            let name = entry.name
            if name == "node_modules" {
                found.append(entry.url)
                return .skipContents
            }
            if entry.level > 0, name.hasPrefix(".") || Packages.isPackage(path: entry.path) { return .skipContents }
            tracker.visiting(entry.path)
            return .proceed
        }
        let stale = found.filter { Self.lastProjectChange($0.deletingLastPathComponent()) < cutoff }
        return try await ScanSupport.measure(stale, exclusions: exclusions, tracker: tracker) { url, size, modified, accessed, _ in
            let project = url.deletingLastPathComponent()
            return CleanItem(url: url, size: size, modified: Self.lastProjectChange(project), accessed: accessed,
                             category: .nodeModules, safety: .review, kind: .nodeModules, group: "node_modules",
                             detail: project.lastPathComponent, isDirectory: true)
        }
    }

    /// Most recent change among the files directly inside a project, ignoring `node_modules`.
    static func lastProjectChange(_ project: URL) -> Date {
        let dates = DiskMeasure.children(of: project)
            .filter { $0.lastPathComponent != "node_modules" }
            .compactMap { DiskMeasure.attributes(of: $0).modified }
        return dates.max() ?? DiskMeasure.attributes(of: project).modified ?? .distantPast
    }
}
