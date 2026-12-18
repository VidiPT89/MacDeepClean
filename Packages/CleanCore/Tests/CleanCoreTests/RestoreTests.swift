import Foundation
import Testing
@testable import CleanCore

@Suite struct RestoreTests {
    private func cache(_ url: URL) -> CleanItem {
        CleanItem(url: url, size: 4096, category: .appCaches, safety: .safe, kind: .appCache, group: "x")
    }

    /// Cleans one cache file and returns the history entry that remembers it.
    private func cleaned(_ tree: TempTree, _ path: String = "Library/Caches/com.example.One/Cache.db") async throws -> HistoryEntry {
        let report = await Cleaner(root: tree.root).clean([cache(try tree.write(path))])
        #expect(report.removedCount == 1)
        return HistoryEntry(report: report)
    }

    @Test func aCleanedItemGoesBackToWhereItWas() async throws {
        let tree = try TempTree()
        var entry = try await cleaned(tree)
        let item = try #require(entry.items?.first)
        #expect(item.originalPath == tree.root.home("Library/Caches/com.example.One/Cache.db").path)
        #expect(!tree.exists("Library/Caches/com.example.One/Cache.db"))

        try Restorer(root: tree.root).restore(item)

        #expect(tree.exists("Library/Caches/com.example.One/Cache.db"))
        #expect(!FileManager.default.fileExists(atPath: item.trashedPath))
        entry.markRestored(item)
        #expect(entry.itemCount == 0 && entry.bytesFreed == 0 && entry.categories.isEmpty && entry.items == [])
    }

    @Test func theFolderIsCreatedAgainWhenItIsGone() async throws {
        let tree = try TempTree()
        let entry = try await cleaned(tree)
        try FileManager.default.removeItem(at: tree.root.home("Library/Caches/com.example.One"))
        try Restorer(root: tree.root).restore(try #require(entry.items?.first))
        #expect(tree.exists("Library/Caches/com.example.One/Cache.db"))
    }

    @Test func nothingIsOverwritten() async throws {
        let tree = try TempTree()
        let entry = try await cleaned(tree)
        let item = try #require(entry.items?.first)
        let newer = try tree.write("Library/Caches/com.example.One/Cache.db", bytes: 16, content: 7)

        let restorer = Restorer(root: tree.root)
        #expect(restorer.problem(with: item) == .placeTaken)
        #expect(throws: RestoreError.placeTaken) { try restorer.restore(item) }
        #expect(try Data(contentsOf: newer) == Data(repeating: 7, count: 16))
        #expect(FileManager.default.fileExists(atPath: item.trashedPath))
    }

    @Test func anItemThatLeftTheTrashCannotBePutBack() async throws {
        let tree = try TempTree()
        let entry = try await cleaned(tree)
        let item = try #require(entry.items?.first)
        try FileManager.default.removeItem(atPath: item.trashedPath)
        #expect(throws: RestoreError.noLongerInTrash) { try Restorer(root: tree.root).restore(item) }
    }

    @Test func onlyTheTrashIsASourceAndOnlyCleanablePlacesAreADestination() throws {
        let tree = try TempTree()
        let restorer = Restorer(root: tree.root)
        let document = try tree.write("Documents/Notes.txt")
        let trashed = try tree.write(".Trash/Old.bin")

        // A record that points at a file outside the Trash must not move it.
        let forged = TrashedItem(originalPath: tree.root.home("Desktop/Notes.txt").path, trashedPath: document.path,
                                 size: 1, category: .appCaches)
        #expect(throws: RestoreError.notAllowed) { try restorer.restore(forged) }
        #expect(tree.exists("Documents/Notes.txt") && !tree.exists("Desktop/Notes.txt"))

        // Nor may the Trash be emptied into a place outside the tree, or climbed out of with "..".
        for destination in ["/tmp/Old.bin", tree.base.appendingPathComponent("Library/Old.bin").path,
                            tree.root.home("../../../Old.bin").path, tree.root.home(".Trash/Copy.bin").path] {
            let item = TrashedItem(originalPath: destination, trashedPath: trashed.path, size: 1, category: .appCaches)
            #expect(throws: RestoreError.notAllowed) { try restorer.restore(item) }
        }
        let climbing = TrashedItem(originalPath: tree.root.home("Desktop/Old.bin").path,
                                   trashedPath: tree.root.home(".Trash/../Documents/Notes.txt").path, size: 1, category: .appCaches)
        #expect(throws: RestoreError.notAllowed) { try restorer.restore(climbing) }
        #expect(tree.exists(".Trash/Old.bin") && tree.exists("Documents/Notes.txt"))
    }

    @Test func theHistoryKeepsWhatCanBePutBackAndReadsOlderFiles() async throws {
        let tree = try TempTree()
        let store = HistoryStore(file: tree.base.appendingPathComponent("Storage/history.json"))
        var first = try await cleaned(tree)
        let second = try await cleaned(tree, "Library/Caches/com.example.Two/Cache.db")
        try store.append(first)
        try store.append(second)
        #expect(store.load().compactMap(\.items).joined().count == 2)

        first.markRestored(try #require(first.items?.first))
        #expect(try store.replace(first).map(\.id) == [second.id])

        // An entry written before items were remembered still loads.
        let old = #"{"version":2,"entries":[{"id":"\#(UUID().uuidString)","date":"2026-01-02T03:04:05Z","bytesFreed":5,"itemCount":1,"categories":[]}]}"#
        try Data(old.utf8).write(to: store.file)
        #expect(store.load().first?.items == nil && store.load().first?.bytesFreed == 5)
    }

    @Test func aFileEditedAfterTheScanStaysWhereItIs() async throws {
        let tree = try TempTree()
        let url = try tree.write("Documents/Report.bin", bytes: 8192, content: 1, ageDays: 30)
        let twin = try tree.write("Documents/Report copy.bin", bytes: 8192, content: 1, ageDays: 30)
        let finder = DuplicateFinder(folders: [tree.root.home("Documents")], minimumSize: 1024)
        let groups = try await finder.findGroups(root: tree.root, progress: noProgress)
        let files = try #require(groups.first?.files)
        #expect(files.count == 2)

        // The user keeps working on one of the copies after the scan.
        try Data(repeating: 2, count: 9000).write(to: twin)
        let doomed = try #require(files.first { $0.url.path == twin.path })
        let log = RefusalLog()
        let report = await Cleaner(root: tree.root, log: log)
            .clean([doomed], scope: [tree.root.home("Documents")], duplicateGroups: [files.map(\.url)])

        #expect(report.outcomes.first?.result == .refused(.changedSinceScan))
        #expect(log.entries.map(\.reason) == [.changedSinceScan])
        #expect(tree.exists("Documents/Report copy.bin") && FileManager.default.fileExists(atPath: url.path))
    }

    @Test func exportLeavesPathsOutUnlessAskedAndEscapesThem() async throws {
        let tree = try TempTree()
        let entry = try await cleaned(tree, "Library/Caches/=cmd, \"x\".db")
        let path = try #require(entry.items?.first?.originalPath)

        let plain = String(decoding: try HistoryExport.data([entry], format: .csv, includePaths: false), as: UTF8.self)
        #expect(plain.hasPrefix("date,type,category,items,bytes\r\n"))
        #expect(!plain.contains("Library") && plain.contains(",category,appCaches,1,4096"))

        let full = String(decoding: try HistoryExport.data([entry], format: .csv, includePaths: true), as: UTF8.self)
        #expect(full.contains("file,appCaches,1,4096,\"" + path.replacingOccurrences(of: "\"", with: "\"\"") + "\""))
        #expect(HistoryExport.field("=SUM(A1)") == "'=SUM(A1)" && HistoryExport.field("a,b") == "\"a,b\"")

        let json = try HistoryExport.data([entry], format: .json, includePaths: false)
        #expect(!String(decoding: json, as: UTF8.self).contains("Library"))
        let withPaths = try JSONSerialization.jsonObject(with: HistoryExport.data([entry], format: .json, includePaths: true))
        let files = ((withPaths as? [[String: Any]])?.first?["files"] as? [[String: Any]]) ?? []
        #expect(files.first?["path"] as? String == path)
    }
}
