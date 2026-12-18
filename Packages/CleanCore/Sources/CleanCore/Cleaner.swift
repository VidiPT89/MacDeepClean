import Foundation

public struct CleanOutcome: Sendable {
    public enum Result: Sendable, Equatable {
        case removed
        case refused(Refusal)
        case failed(String)
        /// The operation was stopped before reaching this item.
        case skipped
    }

    public let item: CleanItem
    public let result: Result
    /// Where the item now sits in the Trash, when it was moved there.
    public let trashedURL: URL?
    /// The file number of the item in the Trash, to recognise it later.
    public let trashedFileID: UInt64?

    public init(item: CleanItem, result: Result, trashedURL: URL? = nil, trashedFileID: UInt64? = nil) {
        self.item = item
        self.result = result
        self.trashedURL = trashedURL
        self.trashedFileID = trashedFileID
    }
}

public struct CleanReport: Sendable {
    public let outcomes: [CleanOutcome]

    public init(outcomes: [CleanOutcome]) { self.outcomes = outcomes }

    public var removed: [CleanItem] { outcomes.filter { $0.result == .removed }.map(\.item) }
    public var bytesFreed: Int64 { removed.reduce(0) { $0 + $1.size } }
    public var removedCount: Int { removed.count }
    public var notRemovedCount: Int { outcomes.count - removedCount }

    public var totalsByCategory: [CategoryTotal] {
        var totals: [CleanCategory: CategoryTotal] = [:]
        for item in removed {
            var total = totals[item.category] ?? CategoryTotal(category: item.category, bytes: 0, items: 0)
            total.bytes += item.size
            total.items += 1
            totals[item.category] = total
        }
        return totals.values.sorted { $0.bytes > $1.bytes }
    }
}

/// Removes items by moving them to the Trash. Every item is checked by the `DeletionGuard` first.
public struct Cleaner: Sendable {
    public let root: FileSystemRoot
    public let deletionGuard: DeletionGuard

    public init(root: FileSystemRoot, exclusions: ExclusionList = .none, log: RefusalLog = RefusalLog()) {
        self.root = root
        self.deletionGuard = DeletionGuard(root: root, exclusions: exclusions, log: log)
    }

    /// - Parameters:
    ///   - scope: folders the user picked for this operation (large files, duplicates).
    ///   - duplicateGroups: sets of identical files. At least one file of each set always stays.
    ///   - scannedDates: when each duplicate was last changed at scan time, by path. A copy edited since then no longer counts as a copy.
    ///   - runningBundleIDs: asked once, right before removing: files of an app that is open now are left alone.
    ///   - progress: called after each item with the number handled so far.
    public func clean(_ items: [CleanItem], scope: [URL] = [], duplicateGroups: [[URL]] = [],
                      scannedDates: [String: Date] = [:],
                      runningBundleIDs: @Sendable () -> Set<String> = { [] },
                      progress: (@Sendable (_ done: Int, _ total: Int, _ item: CleanItem) -> Void)? = nil) async -> CleanReport {
        let fm = FileManager.default
        var doomed = Set(items.map { $0.url.standardizedFileURL.path })

        // Whatever the interface asked for, one copy of every duplicate group survives.
        var spared = Set<String>()
        for group in duplicateGroups {
            let existing = group.map { $0.standardizedFileURL.path }.filter { fm.fileExists(atPath: $0) }
            // Only a copy that is still what was scanned can stand in for the others.
            let intact = existing.filter { path in
                guard let scanned = scannedDates[path] else { return true }
                guard let current = Self.modificationDate(URL(fileURLWithPath: path)) else { return false }
                return abs(current.timeIntervalSince(scanned)) <= 1
            }
            guard !intact.contains(where: { !doomed.contains($0) }), let keep = intact.first ?? existing.first else { continue }
            doomed.remove(keep)
            spared.insert(keep)
        }

        let running = Set(runningBundleIDs().map { $0.lowercased() })
        // Apps go first: when an app cannot be removed, its files stay with it.
        let items = items.filter { $0.category == .application } + items.filter { $0.category != .application }
        var keptApps = Set<String>()
        var outcomes: [CleanOutcome] = []
        outcomes.reserveCapacity(items.count)
        for (index, item) in items.enumerated() {
            if Task.isCancelled {
                outcomes.append(CleanOutcome(item: item, result: .skipped))
                continue
            }
            let path = item.url.standardizedFileURL.path
            if spared.contains(path) {
                deletionGuard.log.record(path, category: item.category, reason: .lastCopy)
                outcomes.append(CleanOutcome(item: item, result: .refused(.lastCopy)))
            } else if item.category == .appData, let owner = item.ownerBundleID, keptApps.contains(owner) {
                outcomes.append(CleanOutcome(item: item, result: .refused(.appNotRemoved)))
            } else if let owner = item.ownerBundleID, running.contains(owner.lowercased()) {
                deletionGuard.log.record(path, category: item.category, reason: .appIsRunning)
                outcomes.append(CleanOutcome(item: item, result: .refused(.appIsRunning)))
            } else if Self.changedSinceScan(item) {
                deletionGuard.log.record(path, category: item.category, reason: .changedSinceScan)
                outcomes.append(CleanOutcome(item: item, result: .refused(.changedSinceScan)))
            } else if case .refused(let reason) = deletionGuard.evaluate(item.url, category: item.category, scope: scope, deep: true) {
                outcomes.append(CleanOutcome(item: item, result: .refused(reason)))
            } else {
                do {
                    let trashed = try root.moveToTrash(item.url)
                    outcomes.append(CleanOutcome(item: item, result: .removed, trashedURL: trashed,
                                                 trashedFileID: Self.fileID(trashed)))
                } catch {
                    outcomes.append(CleanOutcome(item: item, result: .failed(error.localizedDescription)))
                }
            }
            if item.category == .application, outcomes.last?.result != .removed, let owner = item.ownerBundleID {
                keptApps.insert(owner)
            }
            progress?(index + 1, items.count, item)
            await Task.yield()
        }
        return CleanReport(outcomes: outcomes)
    }

    static func modificationDate(_ url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    /// The file number of an entry, without following a link.
    public static func fileID(_ url: URL) -> UInt64? {
        var info = stat()
        return lstat(url.path, &info) == 0 ? UInt64(info.st_ino) : nil
    }

    /// A personal file that was edited after the scan is not the file the user reviewed, and a
    /// duplicate that was edited is no longer a copy. Either way it stays where it is.
    static func changedSinceScan(_ item: CleanItem) -> Bool {
        guard item.category == .largeFiles || item.category == .duplicates, let scanned = item.modified,
              let current = try? item.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        else { return false }
        return abs(current.timeIntervalSince(scanned)) > 1
    }
}

/// Reads the Trash and empties it. Emptying is the only permanent removal in the whole engine.
public struct TrashManager: Scanner {
    public init() {}

    public func scan(root: FileSystemRoot, progress: @escaping ProgressHandler) async throws -> [CleanItem] {
        let tracker = ProgressTracker(progress)
        var items: [CleanItem] = []
        for location in root.trashLocations {
            let isHome = location.path == root.trash.path
            let volume = isHome ? "" : location.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
            items += try await ScanSupport.measure(DiskMeasure.children(of: location), exclusions: .none, tracker: tracker, includeEmpty: true) { url, size, modified, accessed, isDir in
                CleanItem(url: url, size: size, modified: modified, accessed: accessed, category: .trash,
                          safety: .review, kind: .trashed, group: volume, isDirectory: isDir)
            }
        }
        return items.sorted { $0.size > $1.size }
    }

    /// Deletes the given Trash items for good. Anything that is not inside a Trash folder is refused.
    public func empty(_ items: [CleanItem], root: FileSystemRoot, log: RefusalLog = RefusalLog(),
                      progress: (@Sendable (_ done: Int, _ total: Int, _ item: CleanItem) -> Void)? = nil) async -> CleanReport {
        let deletionGuard = DeletionGuard(root: root, log: log)
        var outcomes: [CleanOutcome] = []
        for (index, item) in items.enumerated() {
            if Task.isCancelled {
                outcomes.append(CleanOutcome(item: item, result: .skipped))
                continue
            }
            if case .refused(let reason) = deletionGuard.evaluate(item.url, category: .trash) {
                outcomes.append(CleanOutcome(item: item, result: .refused(reason)))
            } else {
                do {
                    try FileManager.default.removeItem(at: item.url)
                    outcomes.append(CleanOutcome(item: item, result: .removed))
                } catch {
                    outcomes.append(CleanOutcome(item: item, result: .failed(error.localizedDescription)))
                }
            }
            progress?(index + 1, items.count, item)
            await Task.yield()
        }
        return CleanReport(outcomes: outcomes)
    }
}
