import Foundation
import Testing
@testable import CleanCore

/// Cases where the wrong thing could have been removed.
@Suite struct SafetyTests {
    private func installApp(_ tree: TempTree, name: String, id: String, in folder: URL? = nil) throws -> InstalledApp {
        let bundle = (folder ?? tree.root.applicationDirs[0]).appendingPathComponent("\(name).app")
        let info: [String: Any] = ["CFBundleIdentifier": id, "CFBundleName": name, "CFBundleShortVersionString": "1.0"]
        try FileManager.default.createDirectory(at: bundle.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: bundle.appendingPathComponent("Contents/Info.plist"))
        return try #require(AppInventory.app(at: bundle))
    }

    @Test func uninstallingAnAppLeavesItsSiblingAlone() async throws {
        let tree = try TempTree()
        let notes = try installApp(tree, name: "Notes", id: "com.acme.Notes")
        _ = try installApp(tree, name: "Notes Beta", id: "com.acme.Notes.beta")
        try tree.write("Library/Preferences/com.acme.Notes.plist")
        try tree.write("Library/Preferences/com.acme.Notes.beta.plist")
        try tree.write("Library/Caches/com.acme.Notes.beta/data.bin")
        try tree.write("Library/Caches/com.acme.Notes.beta.helper/data.bin")
        try tree.write("Library/Caches/com.acme.Notes.helper/data.bin")

        let related = try await AppInventory.relatedItems(for: notes, root: tree.root)
        #expect(Set(related.map(\.name)) == ["com.acme.Notes.plist", "com.acme.Notes.helper"])
        #expect(related.filter(\.preselected).map(\.name) == ["com.acme.Notes.plist"])
    }

    @Test func anAppThatCannotBeRemovedKeepsItsFiles() async throws {
        let tree = try TempTree()
        // An app sitting in Downloads is not an installed app.
        let app = try installApp(tree, name: "Loose", id: "com.acme.Loose", in: tree.root.home("Downloads"))
        try tree.write("Library/Preferences/com.acme.Loose.plist")
        let bundle = try await AppInventory.bundleItem(for: app)
        let related = try await AppInventory.relatedItems(for: app, root: tree.root)
        #expect(related.count == 1)

        let report = await Cleaner(root: tree.root).clean(related + [bundle])
        #expect(report.removedCount == 0)
        #expect(report.outcomes.map(\.result) == [.refused(.outsideAllowedArea), .refused(.appNotRemoved)])
        #expect(tree.exists("Library/Preferences/com.acme.Loose.plist"))

        // Without the app in the list, clearing only its files is a choice the user can make.
        let reset = await Cleaner(root: tree.root).clean(related)
        #expect(reset.removedCount == 1)
    }

    @Test func filesOfAnAppOpenedAfterTheScanAreLeftAlone() async throws {
        let tree = try TempTree()
        let url = try tree.write("Library/Caches/com.acme.Notes/data.bin").deletingLastPathComponent()
        let item = CleanItem(url: url, size: 4096, category: .appCaches, safety: .safe, kind: .appCache, group: "x",
                             isDirectory: true, ownerBundleID: "com.acme.Notes")
        let report = await Cleaner(root: tree.root).clean([item], runningBundleIDs: { ["com.acme.notes"] })
        #expect(report.outcomes.first?.result == .refused(.appIsRunning))
        #expect(tree.exists("Library/Caches/com.acme.Notes/data.bin"))
    }

    @Test func librariesPasswordManagersAndOtherPeopleAreProtectedEverywhere() throws {
        let tree = try TempTree()
        let root = tree.root
        let volume = root.volumes.appendingPathComponent("Photos")
        let library = volume.appendingPathComponent("Photos Library.photoslibrary")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        let movie = try tree.write(at: volume.appendingPathComponent("Clip.mov"))
        let vault = try tree.write(at: volume.appendingPathComponent("1Password export/data.bin"))
        let other = try tree.write(at: tree.base.appendingPathComponent("Users/ana/Movies/Clip.mov"))
        let shared = try tree.write(at: tree.base.appendingPathComponent("Users/Shared/Clip.mov"))
        let deletionGuard = DeletionGuard(root: root)
        let scope = [volume, tree.base.appendingPathComponent("Users")]

        #expect(deletionGuard.evaluate(movie, category: .largeFiles, scope: scope) == .allowed)
        #expect(deletionGuard.evaluate(shared, category: .largeFiles, scope: scope) == .allowed)
        #expect(deletionGuard.evaluate(library, category: .largeFiles, scope: scope) == .refused(.protectedLocation))
        #expect(deletionGuard.evaluate(vault, category: .duplicates, scope: scope) == .refused(.protectedLocation))
        #expect(deletionGuard.evaluate(other, category: .largeFiles, scope: scope) == .refused(.protectedLocation))
    }

    @Test func aFolderHoldingAProtectedItemStaysWhenRemovedFromTheMap() async throws {
        let tree = try TempTree()
        try tree.folder("Pictures/Old Libraries/Trip.photoslibrary")
        try tree.write("Pictures/Old Libraries/readme.txt")
        try tree.write("Pictures/Scans/page.png")
        func item(_ path: String) -> CleanItem {
            CleanItem(url: tree.root.home(path), size: 1, category: .diskMap, safety: .personal, kind: .other, group: "",
                      isDirectory: true)
        }
        let report = await Cleaner(root: tree.root).clean([item("Pictures/Old Libraries"), item("Pictures/Scans")])
        #expect(report.outcomes.map(\.result) == [.refused(.containsProtectedItem), .removed])
        #expect(tree.exists("Pictures/Old Libraries/Trip.photoslibrary") && !tree.exists("Pictures/Scans"))
    }

    @Test func aDuplicateIsOnlyRemovedWhileAnUntouchedCopyRemains() async throws {
        let tree = try TempTree()
        for name in ["A", "B", "C"] { try tree.write("Documents/\(name).bin", bytes: 8192, content: 5, ageDays: 20) }
        let folder = tree.root.home("Documents")
        let groups = try await DuplicateFinder(folders: [folder], minimumSize: 1024).findGroups(root: tree.root, progress: noProgress)
        let files = try #require(groups.first?.files)
        #expect(files.count == 3)
        let dates = Dictionary(uniqueKeysWithValues: files.compactMap { file in file.modified.map { (file.url.path, $0) } })

        // The user ticks A and B, then rewrites C before confirming: C is no longer a copy of them.
        try Data(repeating: 9, count: 100).write(to: tree.root.home("Documents/C.bin"))
        let doomed = files.filter { $0.name != "C.bin" }
        let report = await Cleaner(root: tree.root).clean(doomed, scope: [folder], duplicateGroups: [files.map(\.url)],
                                                          scannedDates: dates)
        #expect(report.removedCount == 1)
        #expect(report.outcomes.filter { $0.result == .refused(.lastCopy) }.count == 1)
        #expect([tree.exists("Documents/A.bin"), tree.exists("Documents/B.bin")].filter { $0 }.count == 1)
    }

    @Test func aNestedFolderDoesNotListLargeFilesTwice() async throws {
        let tree = try TempTree()
        try tree.write("Documents/Videos/film.mov", bytes: 200_000)
        let scanner = LargeFilesScanner(folders: [tree.root.home("Documents"), tree.root.home("Documents/Videos")], minimumSize: 100_000)
        #expect(try await scanner.scan(root: tree.root, progress: noProgress).map(\.name) == ["film.mov"])
    }

    @Test func theTrashListsAndEmptiesEmptyFoldersAndLinks() async throws {
        let tree = try TempTree()
        let fm = FileManager.default
        let outside = try tree.write("Documents/Keep.txt")
        try tree.folder(".Trash/Empty folder")
        try Data().write(to: tree.root.home(".Trash/empty.txt"))
        try fm.createSymbolicLink(at: tree.root.home(".Trash/link"), withDestinationURL: outside)

        let items = try await TrashManager().scan(root: tree.root, progress: noProgress)
        #expect(Set(items.map(\.name)) == ["Empty folder", "empty.txt", "link"])
        let report = await TrashManager().empty(items, root: tree.root)
        #expect(report.removedCount == 3)
        #expect(try fm.contentsOfDirectory(atPath: tree.root.trash.path).isEmpty)
        // The link went; what it pointed to did not.
        #expect(fm.fileExists(atPath: outside.path))
    }

    @Test func putBackDoesNotMistakeANewItemForTheOldOne() async throws {
        let tree = try TempTree()
        let item = CleanItem(url: try tree.write("Library/Caches/com.acme.Notes/Setup.dmg"), size: 4096, category: .appCaches,
                             safety: .safe, kind: .appCache, group: "x")
        let entry = HistoryEntry(report: await Cleaner(root: tree.root).clean([item]))
        let trashed = try #require(entry.items?.first)
        #expect(trashed.fileID != nil)

        // The Trash is emptied, and later an unrelated file with the same name lands there.
        try FileManager.default.removeItem(atPath: trashed.trashedPath)
        try tree.write(at: URL(fileURLWithPath: trashed.trashedPath), bytes: 64)
        let restorer = Restorer(root: tree.root)
        #expect(restorer.problem(with: trashed) == .noLongerInTrash)
        #expect(throws: RestoreError.noLongerInTrash) { try restorer.restore(trashed) }
        #expect(!tree.exists("Library/Caches/com.acme.Notes/Setup.dmg"))
    }

    @Test func anAgentItsAppPutBackCanStillBeSwitched() throws {
        let tree = try TempTree()
        let storage = tree.base.appendingPathComponent("Storage/DisabledAgents")
        let manager = StartupManager(root: tree.root, storage: storage, controller: InertLaunchController())
        let plist = tree.root.library("LaunchAgents/com.acme.updater.plist")
        func install() throws {
            try FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: ["Label": "com.acme.updater"], format: .xml, options: 0).write(to: plist)
        }
        try install()
        try manager.disable(try #require(manager.items().first))
        // The app notices its agent is gone and writes it again.
        try install()
        let both = manager.items()
        #expect(both.count == 2 && Set(both.map(\.id)).count == 2)

        let off = both.filter(\.isDisabled)
        try manager.enable(try #require(off.first))
        #expect(manager.items().map(\.isDisabled) == [false])
        try manager.disable(try #require(manager.items().first))
        try install()
        let on = manager.items().filter { !$0.isDisabled }
        try manager.disable(try #require(on.first))
        #expect(manager.items().map(\.isDisabled) == [true])
    }

    @Test func oneUnreadableEntryDoesNotCostTheWholeHistory() throws {
        let tree = try TempTree()
        let folder = tree.base.appendingPathComponent("Storage")
        let store = HistoryStore(file: folder.appendingPathComponent("history.json"))
        try store.append(HistoryEntry(bytesFreed: 10, itemCount: 1, categories: [CategoryTotal(category: .logs, bytes: 10, items: 1)]))
        var text = String(decoding: try Data(contentsOf: store.file), as: UTF8.self)
        let alien = #"{"id":"\#(UUID().uuidString)","date":"2026-01-02T03:04:05Z","bytesFreed":5,"itemCount":1,"categories":[{"category":"fromTheFuture","bytes":5,"items":1}]},"#
        text = text.replacingOccurrences(of: "\"entries\" : [", with: "\"entries\" : [" + alien)
        try Data(text.utf8).write(to: store.file)

        #expect(store.load().map(\.bytesFreed) == [10])
        let copies = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("history.unreadable-") }
        #expect(copies.count == 1)

        // A file that cannot be read at all is kept aside too, before anything is written over it.
        try Data("not json".utf8).write(to: store.file)
        #expect(store.load().isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.hasPrefix("history.unreadable-") })
    }
}
