import Foundation

/// A folder or file in the disk map, with the space it takes including everything inside it.
public struct DiskNode: Identifiable, Sendable {
    public var id: String { url.path + (isRemainder ? "#rest" : "") }
    public let url: URL
    public let name: String
    public var size: Int64
    public let isDirectory: Bool
    public let isPackage: Bool
    /// Stands for all the small items of a folder that are not listed one by one.
    public let isRemainder: Bool
    /// Number of files and folders inside.
    public var itemCount: Int
    /// Largest first. Empty for files, packages and folders below the depth the map keeps.
    public var children: [DiskNode]
    /// The folder has contents that were measured but not kept; scan it again to see them.
    public var isTruncated: Bool
}

public struct DiskMapScanner: Sendable {
    public var exclusions: ExclusionList
    public var maxChildren: Int
    public var maxDepth: Int

    public init(exclusions: ExclusionList = .none, maxChildren: Int = 48, maxDepth: Int = 6) {
        self.exclusions = exclusions
        self.maxChildren = maxChildren
        self.maxDepth = maxDepth
    }

    private struct Builder {
        var node: DiskNode
        let level: Int
        let insidePackage: Bool
    }

    public func scan(_ folder: URL, progress: @escaping ProgressHandler = { _ in }) async throws -> DiskNode {
        let tracker = ProgressTracker(progress)
        var stack: [Builder] = []
        var counter = SizeCounter()
        var finished: DiskNode?
        var pendingItems = 0
        var pendingBytes: Int64 = 0

        func close() {
            guard var builder = stack.popLast() else { return }
            var node = builder.node
            node.children.sort { $0.size > $1.size }
            if builder.insidePackage || node.isPackage || builder.level >= maxDepth {
                node.isTruncated = !node.children.isEmpty
                node.children = []
            } else if node.children.count > maxChildren {
                let rest = node.children[maxChildren...]
                node.children = Array(node.children[..<maxChildren])
                node.children.append(DiskNode(url: node.url, name: "", size: rest.reduce(0) { $0 + $1.size },
                                              isDirectory: false, isPackage: false, isRemainder: true,
                                              itemCount: rest.reduce(0) { $0 + max(1, $1.itemCount) }, children: [],
                                              isTruncated: false))
            }
            builder.node = node
            if stack.isEmpty {
                finished = node
            } else {
                stack[stack.count - 1].node.size += node.size
                stack[stack.count - 1].node.itemCount += node.itemCount + 1
                stack[stack.count - 1].node.children.append(node)
            }
        }

        try FileWalker.walk(folder.canonical) { entry in
            while let last = stack.last, last.level >= entry.level { close() }
            if entry.level > 0, exclusions.contains(path: entry.path) { return .skipContents }

            let size = counter.add(entry)
            pendingItems += 1
            pendingBytes += size
            if pendingItems >= 64 {
                tracker.found(entry.path, bytes: pendingBytes, items: pendingItems, countsAsStep: false)
                pendingItems = 0
                pendingBytes = 0
            }
            if entry.isDirectory {
                let isPackage = Packages.isPackage(path: entry.path)
                let parentInPackage = stack.last.map { $0.insidePackage || $0.node.isPackage } ?? false
                stack.append(Builder(node: DiskNode(url: entry.url, name: entry.name, size: size, isDirectory: true,
                                                    isPackage: isPackage, isRemainder: false, itemCount: 0,
                                                    children: [], isTruncated: false),
                                     level: entry.level, insidePackage: parentInPackage))
                return .proceed
            }
            guard !stack.isEmpty else {
                finished = DiskNode(url: entry.url, name: entry.name, size: size, isDirectory: false, isPackage: false,
                                    isRemainder: false, itemCount: 0, children: [], isTruncated: false)
                return .proceed
            }
            let top = stack.count - 1
            stack[top].node.size += size
            stack[top].node.itemCount += 1
            if !stack[top].insidePackage, !stack[top].node.isPackage, stack[top].level < maxDepth {
                stack[top].node.children.append(
                    DiskNode(url: entry.url, name: entry.name, size: size, isDirectory: false, isPackage: false,
                             isRemainder: false, itemCount: 0, children: [], isTruncated: false))
            }
            return .proceed
        }
        while !stack.isEmpty { close() }
        guard let finished else { throw CocoaError(.fileNoSuchFile) }
        return finished
    }
}
