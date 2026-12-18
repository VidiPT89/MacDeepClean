import Foundation
@testable import CleanCore

/// A throwaway file tree laid out like a Mac. Every test works on one of these, never on the real home folder.
final class TempTree {
    let base: URL
    let root: FileSystemRoot
    private let fm = FileManager.default

    init() throws {
        let folder = fm.temporaryDirectory.appendingPathComponent("CleanCoreTests-\(UUID().uuidString)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        base = folder.resolvingSymlinksInPath().standardizedFileURL
        root = .simulated(base: base)
        for path in ["Library/Caches", "Library/Logs", "Documents", "Desktop", "Downloads", "Movies", ".Trash"] {
            try fm.createDirectory(at: root.home(path), withIntermediateDirectories: true)
        }
        try fm.createDirectory(at: root.applicationDirs[0], withIntermediateDirectories: true)
    }

    /// A tree filled with the demo contents, at a fraction of their size.
    static func demo() throws -> TempTree {
        let tree = try TempTree()
        try DemoFixture.create(at: tree.base, scale: .reduced(1000))
        return tree
    }

    deinit { try? fm.removeItem(at: base) }

    @discardableResult
    func write(_ path: String, bytes: Int = 4096, content: UInt8? = nil, ageDays: Int? = nil) throws -> URL {
        try write(at: root.home(path), bytes: bytes, content: content, ageDays: ageDays)
    }

    @discardableResult
    func write(at url: URL, bytes: Int = 4096, content: UInt8? = nil, ageDays: Int? = nil) throws -> URL {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = Data(repeating: content ?? UInt8(truncatingIfNeeded: url.path.hashValue), count: bytes)
        if content == nil, bytes >= 8 {
            // Make the file unique so it is never mistaken for a duplicate.
            data.replaceSubrange(0..<min(bytes, 36), with: Data(UUID().uuidString.utf8).prefix(min(bytes, 36)))
        }
        try data.write(to: url)
        if let ageDays { DemoFixture.setAge(url, days: ageDays, now: Date()) }
        return url
    }

    @discardableResult
    func folder(_ path: String) throws -> URL {
        let url = root.home(path)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func exists(_ path: String) -> Bool { fm.fileExists(atPath: root.home(path).path) }

    /// Every file below the base, relative to it. Used to check that nothing changed.
    func snapshot() -> Set<String> {
        var result = Set<String>()
        let enumerator = fm.enumerator(atPath: base.path)
        while let path = enumerator?.nextObject() as? String { result.insert(path) }
        return result
    }
}

let noProgress: ProgressHandler = { _ in }
