import Foundation

/// The file system the engine works on. In production it is the real Mac; in tests and in demo
/// mode it is a temporary folder laid out the same way, so nothing outside it can be reached.
public struct FileSystemRoot: Sendable, Hashable {
    /// The user's home folder.
    public let home: URL
    /// Folders where applications are installed.
    public let applicationDirs: [URL]
    /// System-wide Library (launch agents and daemons are read from here, never changed).
    public let systemLibrary: URL
    /// Where external volumes are mounted.
    public let volumes: URL
    /// Set when the root is a temporary tree: the folder that contains all of it.
    public let sandboxBase: URL?

    public var isSimulated: Bool { sandboxBase != nil }

    /// The user's real home folder. Inside the App Sandbox the usual calls answer with the app's
    /// own container instead, so the account record is asked.
    static let userHome: URL = {
        if let record = getpwuid(getuid()), let directory = record.pointee.pw_dir {
            return URL(fileURLWithFileSystemRepresentation: directory, isDirectory: true, relativeTo: nil)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }()

    public static let real = FileSystemRoot(
        home: userHome.resolvingSymlinksInPath().standardizedFileURL,
        applicationDirs: [
            URL(fileURLWithPath: "/Applications"),
            userHome.appendingPathComponent("Applications")
        ],
        systemLibrary: URL(fileURLWithPath: "/Library"),
        volumes: URL(fileURLWithPath: "/Volumes"),
        sandboxBase: nil
    )

    /// A root living entirely inside `base`, with the same layout as a real Mac.
    public static func simulated(base: URL) -> FileSystemRoot {
        let base = base.resolvingSymlinksInPath().standardizedFileURL
        let home = base.appendingPathComponent("Users/demo")
        return FileSystemRoot(
            home: home,
            applicationDirs: [base.appendingPathComponent("Applications"), home.appendingPathComponent("Applications")],
            systemLibrary: base.appendingPathComponent("Library"),
            volumes: base.appendingPathComponent("Volumes"),
            sandboxBase: base
        )
    }

    public var library: URL { home.appendingPathComponent("Library") }
    public var caches: URL { library.appendingPathComponent("Caches") }
    public var trash: URL { home.appendingPathComponent(".Trash") }

    public func home(_ relative: String) -> URL { home.appendingPathComponent(relative) }
    public func library(_ relative: String) -> URL { library.appendingPathComponent(relative) }

    /// Trash folders: the home one and the per-user one on each mounted external volume.
    public var trashLocations: [URL] {
        var result = [trash]
        let fm = FileManager.default
        let uid = isSimulated ? "501" : String(getuid())
        for name in (try? fm.contentsOfDirectory(atPath: volumes.path)) ?? [] {
            let volume = volumes.appendingPathComponent(name)
            // The startup disk is also listed in /Volumes, as a link back to "/".
            if (try? fm.destinationOfSymbolicLink(atPath: volume.path)) != nil { continue }
            let candidate = volume.appendingPathComponent(".Trashes/\(uid)")
            if fm.fileExists(atPath: candidate.path) { result.append(candidate) }
        }
        return result
    }

    /// Moves an item to the Trash. On a simulated root the item goes to the simulated Trash,
    /// so the real one is never touched.
    @discardableResult
    public func moveToTrash(_ url: URL) throws -> URL {
        let fm = FileManager.default
        guard isSimulated else {
            var resulting: NSURL?
            try fm.trashItem(at: url, resultingItemURL: &resulting)
            return (resulting as URL?) ?? url
        }
        try fm.createDirectory(at: trash, withIntermediateDirectories: true)
        var destination = trash.appendingPathComponent(url.lastPathComponent)
        var attempt = 1
        while fm.fileExists(atPath: destination.path) {
            attempt += 1
            let base = url.deletingPathExtension().lastPathComponent
            let ext = url.pathExtension
            destination = trash.appendingPathComponent(ext.isEmpty ? "\(base) \(attempt)" : "\(base) \(attempt).\(ext)")
        }
        try fm.moveItem(at: url, to: destination)
        return destination
    }
}

extension URL {
    /// Canonical form used for every comparison: no `..`, no symbolic links.
    var canonical: URL { resolvingSymlinksInPath().standardizedFileURL }

    func isInside(_ parent: URL) -> Bool {
        let p = parent.path.hasSuffix("/") ? String(parent.path.dropLast()) : parent.path
        return path.hasPrefix(p + "/")
    }

    func isSameOrInside(_ parent: URL) -> Bool { path == parent.path || isInside(parent) }
}
