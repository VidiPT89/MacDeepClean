import CleanCore
import Foundation
import Observation

/// The state of one scan: what was found, what is ticked, and how far it has got.
@MainActor @Observable
final class ScanStore {
    enum Phase { case idle, scanning, done }

    private(set) var phase: Phase = .idle
    private(set) var items: [CleanItem] = []
    var selection: Set<String> = []
    private(set) var progress = ScanProgress()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let relay = ProgressRelay()

    var isScanning: Bool { phase == .scanning }
    var hasResults: Bool { phase == .done }
    var totalBytes: Int64 { items.reduce(0) { $0 + $1.size } }
    var selectedItems: [CleanItem] { items.filter { selection.contains($0.id) } }
    var selectedBytes: Int64 { selectedItems.reduce(0) { $0 + $1.size } }
    /// 0...1 while scanning, 1 when finished.
    var fraction: Double {
        switch phase {
        case .idle: 0
        case .scanning: progress.fraction ?? 0
        case .done: 1
        }
    }

    /// Starts a scan, replacing any that is running. The work happens off the main thread.
    @discardableResult
    func start(select: @escaping (CleanItem) -> Bool = { $0.preselected },
               _ work: @escaping @Sendable (@escaping ProgressHandler) async throws -> [CleanItem]) -> Task<Void, Never> {
        task?.cancel()
        relay.reset()
        progress = ScanProgress()
        phase = .scanning
        let relay = relay
        let previous = items
        let newTask = Task { [weak self] in
            let poll = Task { [weak self] in
                while !Task.isCancelled {
                    self?.progress = relay.latest
                    try? await Task.sleep(for: .milliseconds(70))
                }
            }
            defer { poll.cancel() }
            do {
                let found = try await work { relay.update($0) }
                guard let self, !Task.isCancelled else { return }
                self.items = found
                self.selection = Set(found.filter(select).map(\.id))
                self.progress = ScanProgress(itemsFound: found.count, bytesFound: found.reduce(0) { $0 + $1.size }, fraction: 1)
                self.phase = .done
            } catch {
                guard let self, !Task.isCancelled else { return }
                // Stopped or failed: go back to what was on screen before.
                self.items = previous
                self.phase = previous.isEmpty ? .idle : .done
            }
        }
        task = newTask
        return newTask
    }

    func cancel() {
        guard phase == .scanning else { return }
        task?.cancel()
        task = nil
        phase = items.isEmpty ? .idle : .done
    }

    func reset() {
        task?.cancel()
        task = nil
        items = []
        selection = []
        progress = ScanProgress()
        phase = .idle
    }

    /// Drops items that no longer exist (cleaned or excluded).
    func remove(_ shouldRemove: (CleanItem) -> Bool) {
        let gone = Set(items.filter(shouldRemove).map(\.id))
        guard !gone.isEmpty else { return }
        items.removeAll { gone.contains($0.id) }
        selection.subtract(gone)
    }

    func setSelected(_ ids: some Sequence<String>, _ selected: Bool) {
        if selected { selection.formUnion(ids) } else { selection.subtract(ids) }
    }
}

/// What the user is about to remove, shown for confirmation before anything happens.
struct CleanRequest: Identifiable {
    let id = UUID()
    var items: [CleanItem]
    var module: AppModule
    /// Folders the user picked for this operation.
    var scope: [URL] = []
    var duplicateGroups: [[URL]] = []
    /// Only emptying the Trash is permanent.
    var isPermanent = false

    var totalBytes: Int64 { items.reduce(0) { $0 + $1.size } }
}

/// A cleanup in progress, then its result.
@MainActor @Observable
final class CleanRun: Identifiable {
    let id = UUID()
    let request: CleanRequest
    let diskTotal: Int64
    let diskUsedBefore: Int64
    var done = 0
    var report: CleanReport?

    init(request: CleanRequest, diskTotal: Int64, diskUsedBefore: Int64) {
        self.request = request
        self.diskTotal = diskTotal
        self.diskUsedBefore = diskUsedBefore
    }

    var total: Int { request.items.count }
    var fraction: Double { total > 0 ? Double(done) / Double(total) : 1 }
    var isFinished: Bool { report != nil }
}

/// The disk map: the measured tree and where in it the user is looking.
@MainActor @Observable
final class DiskMapStore {
    enum Phase { case idle, scanning, done }

    private(set) var phase: Phase = .idle
    /// From the scanned folder down to the one on screen.
    private(set) var path: [DiskNode] = []
    private(set) var progress = ScanProgress()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let relay = ProgressRelay()

    var current: DiskNode? { path.last }

    func scan(_ folder: URL, exclusions: ExclusionList, appendingTo base: [DiskNode] = []) {
        task?.cancel()
        relay.reset()
        phase = .scanning
        let relay = relay
        task = Task { [weak self] in
            let poll = Task { [weak self] in
                while !Task.isCancelled {
                    self?.progress = relay.latest
                    try? await Task.sleep(for: .milliseconds(90))
                }
            }
            defer { poll.cancel() }
            let node = try? await DiskMapScanner(exclusions: exclusions).scan(folder) { relay.update($0) }
            guard let self, !Task.isCancelled else { return }
            if let node {
                self.path = base + [node]
                self.phase = .done
            } else {
                self.phase = self.path.isEmpty ? .idle : .done
            }
        }
    }

    func cancel() {
        task?.cancel()
        phase = path.isEmpty ? .idle : .done
    }

    func reset() {
        task?.cancel()
        path = []
        phase = .idle
    }

    /// Goes into a folder. Folders below the depth kept in memory are measured again on the way in.
    func open(_ node: DiskNode, exclusions: ExclusionList) {
        guard node.isDirectory, !node.isRemainder, !node.isPackage else { return }
        if node.children.isEmpty, node.isTruncated {
            scan(node.url, exclusions: exclusions, appendingTo: path)
        } else if !node.children.isEmpty {
            path.append(node)
        }
    }

    func goBack(to index: Int) {
        guard index >= 0, index < path.count - 1 else { return }
        path = Array(path[...index])
    }

    func rescan(exclusions: ExclusionList) {
        guard let first = path.first else { return }
        scan(first.url, exclusions: exclusions)
    }
}
