import Foundation

/// Collects progress from several concurrent tasks and reports it as one stream.
final class ProgressTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var items = 0
    private var bytes: Int64 = 0
    private var done = 0
    private var expected = 0
    private let handler: ProgressHandler

    init(_ handler: @escaping ProgressHandler) { self.handler = handler }

    func expect(_ count: Int) {
        lock.lock(); expected += count; lock.unlock()
    }

    func visiting(_ path: String) {
        lock.lock()
        let snapshot = ScanProgress(currentPath: path, itemsFound: items, bytesFound: bytes, fraction: fraction)
        lock.unlock()
        handler(snapshot)
    }

    func found(_ path: String, bytes added: Int64, items count: Int = 1, countsAsStep: Bool = true) {
        lock.lock()
        items += count
        bytes += added
        if countsAsStep { done += 1 }
        let snapshot = ScanProgress(currentPath: path, itemsFound: items, bytesFound: bytes, fraction: fraction)
        lock.unlock()
        handler(snapshot)
    }

    func step() {
        lock.lock(); done += 1; lock.unlock()
    }

    private var fraction: Double? {
        expected > 0 ? min(1, Double(done) / Double(expected)) : nil
    }
}

enum ScanSupport {
    static let concurrency = max(2, min(6, ProcessInfo.processInfo.activeProcessorCount / 2))

    /// Runs `transform` over `input` with a bounded number of tasks at once, keeping the order.
    static func concurrentMap<T: Sendable, R: Sendable>(
        _ input: [T], limit: Int = concurrency, _ transform: @escaping @Sendable (T) async throws -> R
    ) async throws -> [R] {
        guard !input.isEmpty else { return [] }
        return try await withThrowingTaskGroup(of: (Int, R).self) { group in
            var results = [R?](repeating: nil, count: input.count)
            var next = 0
            func addNext() {
                guard next < input.count else { return }
                let index = next
                let value = input[index]
                next += 1
                group.addTask { (index, try await transform(value)) }
            }
            for _ in 0..<min(limit, input.count) { addNext() }
            while let (index, result) = try await group.next() {
                results[index] = result
                addNext()
            }
            return results.compactMap { $0 }
        }
    }

    /// Measures each URL and turns it into an item. Entries that cannot be read are skipped.
    static func measure(
        _ urls: [URL], exclusions: ExclusionList, tracker: ProgressTracker, includeEmpty: Bool = false,
        make: @escaping @Sendable (_ url: URL, _ size: Int64, _ modified: Date?, _ accessed: Date?, _ isDirectory: Bool) -> CleanItem?
    ) async throws -> [CleanItem] {
        let candidates = urls.filter { !exclusions.protects($0) }
        tracker.expect(candidates.count)
        let items: [CleanItem?] = try await concurrentMap(candidates) { url in
            try Task.checkCancellation()
            tracker.visiting(url.path)
            let size = try DiskMeasure.size(of: url, exclusions: exclusions)
            let attributes = DiskMeasure.attributes(of: url)
            guard size > 0 || includeEmpty, let item = make(url, size, attributes.modified, attributes.accessed, attributes.isDirectory) else {
                tracker.step()
                return nil
            }
            tracker.found(url.path, bytes: size)
            return item
        }
        return items.compactMap { $0 }
    }

    static func looksLikeBundleID(_ name: String) -> Bool {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, !name.contains(" ") else { return false }
        return parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        }
    }
}
