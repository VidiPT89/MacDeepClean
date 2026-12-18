import CryptoKit
import Foundation

/// Rules shared by the scanners that look at the user's own folders.
enum PersonalWalk {
    /// Visits regular files and packages below `folders`. Packages are reported as one entry and
    /// never entered; hidden folders, the Library and iCloud placeholders are skipped.
    static func visit(_ folders: [URL], root: FileSystemRoot, exclusions: ExclusionList,
                      tracker: ProgressTracker, includePackages: Bool,
                      body: (FileEntry) throws -> Void) throws {
        let library = root.library.canonical.path
        let trash = root.trash.canonical.path
        try FileWalker.walk(folders.map(\.canonical)) { entry in
            if exclusions.contains(path: entry.path) { return .skipContents }
            if entry.isDirectory {
                if entry.path == library || entry.path == trash { return .skipContents }
                if entry.level > 0, entry.name.hasPrefix(".") { return .skipContents }
                if Packages.isPackage(path: entry.path) {
                    if includePackages { try body(entry) }
                    return .skipContents
                }
                tracker.visiting(entry.path)
                return .proceed
            }
            guard entry.isRegularFile, !entry.isDataless, !entry.name.hasPrefix(".") else { return .proceed }
            try body(entry)
            return .proceed
        }
    }
}

/// Big files in the folders the user picked. Nothing it finds is ever selected automatically.
public struct LargeFilesScanner: Scanner {
    public var folders: [URL]
    public var minimumSize: Int64
    public var exclusions: ExclusionList

    public init(folders: [URL], minimumSize: Int64 = 50_000_000, exclusions: ExclusionList = .none) {
        self.folders = folders
        self.minimumSize = minimumSize
        self.exclusions = exclusions
    }

    public static func defaultFolders(for root: FileSystemRoot) -> [URL] {
        ["Downloads", "Documents", "Desktop", "Movies"].map { root.home($0) }
    }

    public func scan(root: FileSystemRoot, progress: @escaping ProgressHandler) async throws -> [CleanItem] {
        let tracker = ProgressTracker(progress)
        var items: [CleanItem] = []
        // A folder listed inside another one would give every file twice.
        var seen = Set<String>()
        try PersonalWalk.visit(folders, root: root, exclusions: exclusions, tracker: tracker, includePackages: true) { entry in
            guard seen.insert(entry.path).inserted else { return }
            var size = entry.allocatedSize
            if entry.isDirectory {
                // A package counts as one item, with the size of everything inside it.
                size = try DiskMeasure.size(of: entry.url, exclusions: exclusions)
            }
            guard size >= minimumSize else { return }
            items.append(CleanItem(url: entry.url, size: size, modified: entry.modified,
                                   accessed: max(entry.accessed, entry.modified), category: .largeFiles,
                                   safety: .personal, kind: .personalFile,
                                   group: entry.url.deletingLastPathComponent().lastPathComponent,
                                   isDirectory: entry.isDirectory))
            tracker.found(entry.path, bytes: size, countsAsStep: false)
        }
        return items.sorted { $0.size > $1.size }
    }
}

/// Files with exactly the same content.
public struct DuplicateGroup: Identifiable, Sendable, Hashable {
    public var id: String { digest }
    public let digest: String
    /// Size of one copy.
    public let size: Int64
    public var files: [CleanItem]

    /// Space recovered if a single copy is kept.
    public var reclaimable: Int64 { size * Int64(max(0, files.count - 1)) }
}

public struct DuplicateFinder: Scanner {
    public var folders: [URL]
    public var minimumSize: Int64
    public var exclusions: ExclusionList

    static let edgeLength = 64 * 1024

    public init(folders: [URL], minimumSize: Int64 = 1, exclusions: ExclusionList = .none) {
        self.folders = folders
        self.minimumSize = max(1, minimumSize)
        self.exclusions = exclusions
    }

    public func scan(root: FileSystemRoot, progress: @escaping ProgressHandler) async throws -> [CleanItem] {
        try await findGroups(root: root, progress: progress).flatMap(\.files)
    }

    private struct Candidate: Sendable {
        let url: URL
        let logicalSize: Int64
        let allocatedSize: Int64
        let modified: Date
        let accessed: Date
    }

    public func findGroups(root: FileSystemRoot, progress: @escaping ProgressHandler) async throws -> [DuplicateGroup] {
        let tracker = ProgressTracker(progress)

        // Phase 1: group by size. Empty files and extra hard links to the same file are left out.
        var bySize: [Int64: [Candidate]] = [:]
        var seenInodes = Set<InodeKey>()
        try PersonalWalk.visit(folders, root: root, exclusions: exclusions, tracker: tracker, includePackages: false) { entry in
            guard entry.logicalSize >= minimumSize else { return }
            guard seenInodes.insert(entry.inode).inserted else { return }
            bySize[entry.logicalSize, default: []].append(
                Candidate(url: entry.url, logicalSize: entry.logicalSize, allocatedSize: entry.allocatedSize,
                          modified: entry.modified, accessed: entry.accessed))
        }
        let sameSize = bySize.values.filter { $0.count > 1 }.flatMap { $0 }
        guard !sameSize.isEmpty else { return [] }

        // Phase 2: hash of the first and last 64 KB.
        tracker.expect(sameSize.count)
        let edges: [(Candidate, String?)] = try await ScanSupport.concurrentMap(sameSize) { candidate in
            try Task.checkCancellation()
            tracker.visiting(candidate.url.path)
            tracker.step()
            return (candidate, Self.edgeDigest(candidate.url, size: candidate.logicalSize))
        }
        var byEdge: [String: [Candidate]] = [:]
        for (candidate, digest) in edges {
            guard let digest else { continue }
            byEdge["\(candidate.logicalSize):\(digest)", default: []].append(candidate)
        }
        let sameEdges = byEdge.values.filter { $0.count > 1 }.flatMap { $0 }

        // Phase 3: full SHA-256, only for the files still tied.
        tracker.expect(sameEdges.count)
        let full: [(Candidate, String?)] = try await ScanSupport.concurrentMap(sameEdges) { candidate in
            try Task.checkCancellation()
            tracker.visiting(candidate.url.path)
            let digest = candidate.logicalSize <= Int64(Self.edgeLength * 2)
                ? Self.edgeDigest(candidate.url, size: candidate.logicalSize)
                : try Self.fullDigest(candidate.url)
            tracker.step()
            return (candidate, digest)
        }
        var byDigest: [String: [Candidate]] = [:]
        for (candidate, digest) in full {
            guard let digest else { continue }
            byDigest["\(candidate.logicalSize):\(digest)", default: []].append(candidate)
        }

        let groups: [DuplicateGroup] = byDigest.compactMap { digest, candidates in
            guard candidates.count > 1, let first = candidates.first else { return nil }
            let files = candidates.sorted { ($0.modified, $0.url.path) < ($1.modified, $1.url.path) }.map { candidate in
                CleanItem(url: candidate.url, size: candidate.allocatedSize, modified: candidate.modified,
                          accessed: candidate.accessed, category: .duplicates, safety: .personal, kind: .duplicate,
                          group: digest)
            }
            return DuplicateGroup(digest: digest, size: first.allocatedSize, files: files)
        }
        for group in groups { tracker.found(group.files[0].url.path, bytes: group.reclaimable, countsAsStep: false) }
        return groups.sorted { ($0.reclaimable, $0.digest) > ($1.reclaimable, $1.digest) }
    }

    /// A file kept in iCloud whose content is not on this Mac. Reading it would download it.
    static func isNotDownloaded(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_flags & UInt32(SF_DATALESS) != 0
    }

    static func edgeDigest(_ url: URL, size: Int64) -> String? {
        guard !isNotDownloaded(url), let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        guard let head = try? handle.read(upToCount: edgeLength) else { return nil }
        hasher.update(data: head)
        if size > Int64(edgeLength * 2) {
            guard (try? handle.seek(toOffset: UInt64(size) - UInt64(edgeLength))) != nil,
                  let tail = try? handle.read(upToCount: edgeLength) else { return nil }
            hasher.update(data: tail)
        } else if let rest = try? handle.readToEnd() {
            hasher.update(data: rest)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func fullDigest(_ url: URL) throws -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        var chunks = 0
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
            chunks += 1
            if chunks & 0x1F == 0 { try Task.checkCancellation() }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
