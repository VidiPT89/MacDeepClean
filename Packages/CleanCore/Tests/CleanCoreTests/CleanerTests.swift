import Foundation
import Testing
@testable import CleanCore

@Suite struct CleanerTests {
    @Test func cleaningMovesItemsToTheTrashAndReportsEachOne() async throws {
        let tree = try TempTree.demo()
        let root = tree.root
        let items = try await SystemJunkScanner().scan(root: root, progress: noProgress)
        let selected = items.filter(\.preselected)
        let intruder = CleanItem(url: root.home("Documents/Notes.txt"), size: 10, category: .appCaches, safety: .safe,
                                 kind: .appCache, group: "x")
        let log = RefusalLog()

        let report = await Cleaner(root: root, log: log).clean(selected + [intruder])

        #expect(report.removedCount == selected.count)
        #expect(report.bytesFreed == selected.reduce(0) { $0 + $1.size })
        #expect(report.outcomes.last?.result == .refused(.outsideAllowedArea))
        #expect(log.entries.map(\.path) == [intruder.url.path])
        #expect(tree.exists("Documents/Notes.txt"))
        for item in selected {
            #expect(!FileManager.default.fileExists(atPath: item.url.path))
        }
        // Nothing was deleted: it is all in the (simulated) Trash, and the folders themselves stay.
        let trashed = try FileManager.default.contentsOfDirectory(atPath: root.trash.path)
        #expect(trashed.count >= selected.count)
        #expect(tree.exists("Library/Caches") && tree.exists("Library/Logs"))
        #expect(Set(report.totalsByCategory.map(\.category)) == [.appCaches, .logs, .browserCaches, .mailDownloads])
        #expect(report.totalsByCategory.reduce(0) { $0 + $1.items } == selected.count)

        let after = try await SystemJunkScanner().scan(root: root, progress: noProgress)
        #expect(after.allSatisfy { !$0.preselected })
    }

    @Test func itemsWithTheSameNameDoNotCollideInTheTrash() async throws {
        let tree = try TempTree()
        let first = try tree.write("Library/Caches/com.example.One/Cache.db")
        let second = try tree.write("Library/Caches/com.example.Two/Cache.db")
        let items = [first, second].map {
            CleanItem(url: $0, size: 4096, category: .appCaches, safety: .safe, kind: .appCache, group: "x")
        }
        let report = await Cleaner(root: tree.root).clean(items)
        #expect(report.removedCount == 2)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: tree.root.trash.path)) == ["Cache.db", "Cache 2.db"])
    }

    @Test func excludedItemsAreNotRemoved() async throws {
        let tree = try TempTree()
        let kept = try tree.write("Library/Caches/com.example.Keep/data.bin")
        let item = CleanItem(url: kept.deletingLastPathComponent(), size: 4096, category: .appCaches, safety: .safe,
                             kind: .appCache, group: "x", isDirectory: true)
        let report = await Cleaner(root: tree.root, exclusions: ExclusionList([kept.path])).clean([item])
        // A folder that holds an excluded file stays where it is.
        #expect(report.outcomes.first?.result == .refused(.excluded))
        #expect(tree.exists("Library/Caches/com.example.Keep/data.bin"))

        let direct = CleanItem(url: try tree.write("Library/Caches/com.example.Other/data.bin"), size: 4096,
                               category: .appCaches, safety: .safe, kind: .appCache, group: "x")
        let refused = await Cleaner(root: tree.root, exclusions: ExclusionList([direct.url.path])).clean([direct])
        #expect(refused.outcomes.first?.result == .refused(.excluded))
        #expect(FileManager.default.fileExists(atPath: direct.url.path))
    }

    @Test func trashIsListedAndEmptiedOnlyInsideTrashFolders() async throws {
        let tree = try TempTree.demo()
        let root = tree.root
        let manager = TrashManager()
        let items = try await manager.scan(root: root, progress: noProgress)
        #expect(Set(items.map(\.name)) == ["Old draft.docx", "installer-backup.dmg", "Screenshots", "Old movie.mp4"])
        #expect(items.first { $0.name == "Old movie.mp4" }?.group == "Backup Drive")
        #expect(items.first { $0.name == "Screenshots" }?.group == "")

        let outsider = CleanItem(url: root.home("Documents/Notes.txt"), size: 1, category: .trash, safety: .review,
                                 kind: .trashed, group: "")
        let report = await manager.empty(items + [outsider], root: root)
        #expect(report.removedCount == items.count)
        #expect(report.outcomes.last?.result == .refused(.outsideAllowedArea))
        #expect(tree.exists("Documents/Notes.txt"))
        #expect(try await manager.scan(root: root, progress: noProgress).isEmpty)
        #expect(tree.exists(".Trash"))
    }

    @Test func demoFixtureStaysInsideItsFolder() throws {
        let tree = try TempTree.demo()
        #expect(tree.root.isSimulated)
        #expect(tree.root.home.path.hasPrefix(tree.base.path + "/"))
        #expect(tree.snapshot().count > 150)
        #expect(!FileManager.default.fileExists(atPath: tree.base.appendingPathComponent(".seed").path))
        for location in tree.root.trashLocations + tree.root.applicationDirs + [tree.root.systemLibrary, tree.root.volumes] {
            #expect(location.path.hasPrefix(tree.base.path + "/"))
        }
    }
}

@Suite struct HistoryTests {
    private func store() -> (HistoryStore, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("CleanCoreHistory-\(UUID().uuidString)")
        return (HistoryStore(file: folder.appendingPathComponent("history.json")), folder)
    }

    @Test func entriesAreSavedAndReadBackNewestFirst() throws {
        let (store, folder) = store()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(store.load().isEmpty)

        let old = HistoryEntry(date: Date(timeIntervalSince1970: 1_700_000_000), bytesFreed: 1_000, itemCount: 2,
                               categories: [CategoryTotal(category: .logs, bytes: 1_000, items: 2)])
        let recent = HistoryEntry(date: Date(timeIntervalSince1970: 1_760_000_000), bytesFreed: 5_000, itemCount: 7,
                                  categories: [CategoryTotal(category: .appCaches, bytes: 4_000, items: 5),
                                               CategoryTotal(category: .xcode, bytes: 1_000, items: 2)])
        try store.append(old)
        try store.append(recent)

        let loaded = store.load()
        #expect(loaded == [recent, old])
        #expect(HistoryStore.monthlyTotals(loaded).map(\.bytes) == [1_000, 5_000])

        try store.clear()
        #expect(store.load().isEmpty)
    }

    @Test func olderFilesAreMigrated() throws {
        let (store, folder) = store()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let legacy = """
        [{"date":"2025-03-01T10:00:00Z","bytes":2048,"items":3},{"date":"2025-05-20T08:30:00Z","bytes":4096,"items":1}]
        """
        try Data(legacy.utf8).write(to: store.file)

        let loaded = store.load()
        #expect(loaded.map(\.bytesFreed) == [4096, 2048])
        #expect(loaded.map(\.itemCount) == [1, 3])
        #expect(loaded.allSatisfy { $0.categories.isEmpty })

        // The file is now in the current format and keeps the same entries.
        let text = try String(contentsOf: store.file, encoding: .utf8)
        #expect(text.contains("\"version\" : \(HistoryStore.currentVersion)"))
        #expect(store.load() == loaded)
    }

    @Test func aReportBecomesAHistoryEntry() async throws {
        let tree = try TempTree.demo()
        let items = try await DeveloperScanner().scan(root: tree.root, progress: noProgress).filter(\.preselected)
        let report = await Cleaner(root: tree.root).clean(items)
        let entry = HistoryEntry(report: report)
        #expect(entry.bytesFreed == report.bytesFreed && entry.itemCount == items.count)
        #expect(Set(entry.categories.map(\.category)) == [.xcode, .devCaches])
        #expect(entry.categories.reduce(0) { $0 + $1.bytes } == entry.bytesFreed)
    }
}
