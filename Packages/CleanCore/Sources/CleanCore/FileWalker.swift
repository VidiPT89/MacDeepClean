import Foundation

/// A file or folder met while walking the disk.
public struct FileEntry {
    public let path: String
    public let level: Int
    let info: stat

    public var isDirectory: Bool { (info.st_mode & S_IFMT) == S_IFDIR }
    public var isRegularFile: Bool { (info.st_mode & S_IFMT) == S_IFREG }
    public var isSymbolicLink: Bool { (info.st_mode & S_IFMT) == S_IFLNK }
    /// Space really taken on disk.
    public var allocatedSize: Int64 { Int64(info.st_blocks) * 512 }
    public var logicalSize: Int64 { Int64(info.st_size) }
    public var modified: Date { Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)) }
    public var accessed: Date { Date(timeIntervalSince1970: TimeInterval(info.st_atimespec.tv_sec)) }
    public var hasMultipleLinks: Bool { info.st_nlink > 1 }
    public var inode: InodeKey { InodeKey(device: Int64(info.st_dev), inode: UInt64(info.st_ino)) }
    /// An iCloud file whose content is not on this Mac. Reading it would trigger a download.
    public var isDataless: Bool { (info.st_flags & 0x4000_0000) != 0 }
    public var name: String { (path as NSString).lastPathComponent }
    public var url: URL { URL(fileURLWithPath: path, isDirectory: isDirectory) }
}

public struct InodeKey: Hashable, Sendable {
    let device: Int64
    let inode: UInt64
}

public enum WalkDecision {
    case proceed
    /// Do not look inside this folder.
    case skipContents
}

public enum FileWalker {
    /// Visits `roots` and everything below them without following symbolic links.
    /// Stops with `CancellationError` as soon as the surrounding task is cancelled.
    public static func walk(_ roots: [URL], visit: (FileEntry) throws -> WalkDecision) throws {
        let existing = roots.map(\.path).filter { FileManager.default.fileExists(atPath: $0) }
        guard !existing.isEmpty else { return }

        var cPaths: [UnsafeMutablePointer<CChar>?] = existing.map { strdup($0) }
        cPaths.append(nil)
        defer { cPaths.forEach { free($0) } }

        guard let stream = fts_open(cPaths, FTS_PHYSICAL | FTS_NOCHDIR, nil) else { return }
        defer { fts_close(stream) }

        var counter = 0
        while let node = fts_read(stream) {
            counter &+= 1
            if counter & 0xFF == 0 { try Task.checkCancellation() }

            let info = Int32(node.pointee.fts_info)
            guard info == FTS_D || info == FTS_F || info == FTS_SL || info == FTS_SLNONE || info == FTS_DEFAULT,
                  let statPointer = node.pointee.fts_statp else { continue }

            let entry = FileEntry(path: String(cString: node.pointee.fts_path),
                                  level: Int(node.pointee.fts_level),
                                  info: statPointer.pointee)
            if try visit(entry) == .skipContents, info == FTS_D {
                fts_set(stream, node, FTS_SKIP)
            }
        }
        try Task.checkCancellation()
    }

    public static func walk(_ root: URL, visit: (FileEntry) throws -> WalkDecision) throws {
        try walk([root], visit: visit)
    }
}

/// Adds up disk space, counting each file once even when several hard links point to it.
public struct SizeCounter {
    private var seen = Set<InodeKey>()
    public private(set) var total: Int64 = 0

    public init() {}

    /// Returns the bytes this entry adds to the total (0 for a hard link already counted).
    @discardableResult
    public mutating func add(_ entry: FileEntry) -> Int64 {
        if entry.hasMultipleLinks, !entry.isDirectory {
            guard seen.insert(entry.inode).inserted else { return 0 }
        }
        total += entry.allocatedSize
        return entry.allocatedSize
    }
}

public enum DiskMeasure {
    /// Space taken by a file, or by a folder with everything inside it.
    public static func size(of url: URL, exclusions: ExclusionList = .none) throws -> Int64 {
        var counter = SizeCounter()
        try FileWalker.walk(url) { entry in
            if exclusions.contains(path: entry.path) { return .skipContents }
            counter.add(entry)
            return .proceed
        }
        return counter.total
    }

    static func attributes(of url: URL) -> (modified: Date?, accessed: Date?, isDirectory: Bool) {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return (nil, nil, false) }
        return (Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)),
                Date(timeIntervalSince1970: TimeInterval(info.st_atimespec.tv_sec)),
                (info.st_mode & S_IFMT) == S_IFDIR)
    }

    /// Entries directly inside a folder, hidden ones included, sorted by name.
    static func children(of url: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        return names.filter { $0 != ".DS_Store" && $0 != ".localized" }.sorted().map { url.appendingPathComponent($0) }
    }
}
