import Foundation
import Testing
@testable import CleanCore

@Suite struct ScannerTests {
    private func names(_ items: [CleanItem], _ category: CleanCategory) -> Set<String> {
        Set(items.filter { $0.category == category }.map(\.name))
    }

    // MARK: System junk

    @Test func systemJunkFindsWhatItShouldAndNothingMore() async throws {
        let tree = try TempTree.demo()
        let items = try await SystemJunkScanner().scan(root: tree.root, progress: noProgress)

        #expect(names(items, .appCaches) == ["dev.northwind.Sketchboard", "io.lumen.Player", "com.harbor.Notes",
                                             "org.quill.Writer", "com.brightmail.Client", "com.tessera.Maps"])
        #expect(Set(items.filter { $0.category == .browserCaches }.map(\.group)) == ["Safari", "Google Chrome", "Firefox", "Arc"])
        #expect(names(items, .logs).isSuperset(of: ["Sketchboard", "Lumen Player", "Tessera Maps"]))
        #expect(items.filter { $0.kind == .crashReport }.count == 4)
        #expect(names(items, .mailDownloads) == ["7A1C", "9F02", "B311"])
        // The recent installer stays out.
        #expect(names(items, .oldInstallers) == ["Sketchboard-4.2.dmg", "LumenPlayer-2.8.pkg", "font-collection.zip"])

        let backups = items.filter { $0.category == .deviceBackups }
        #expect(backups.count == 1)
        #expect(backups.first?.group == "iPhone")
        #expect(backups.first?.detail == "iPhone 15 Pro")

        // Only regenerable items are ticked by default.
        for item in items {
            let expected = item.category != .oldInstallers && item.category != .deviceBackups
            #expect(item.preselected == expected, "\(item.name)")
            #expect(item.size > 0)
            #expect(DeletionGuard(root: tree.root).evaluate(item.url, category: item.category) == .allowed)
        }
        // Nothing that belongs to the developer module or to personal folders.
        #expect(!items.contains { $0.url.path.contains("Homebrew") || $0.url.path.contains("/Documents/") })
    }

    @Test func cachesOfRunningAppsAreNotSelected() async throws {
        let tree = try TempTree.demo()
        let scanner = SystemJunkScanner(runningBundleIDs: ["io.lumen.Player", "com.apple.Safari"])
        let items = try await scanner.scan(root: tree.root, progress: noProgress)
        let lumen = try #require(items.first { $0.name == "io.lumen.Player" })
        #expect(lumen.ownerIsRunning && !lumen.preselected)
        #expect(items.filter { $0.group == "Safari" }.allSatisfy { $0.ownerIsRunning && !$0.preselected })
        #expect(items.first { $0.name == "com.harbor.Notes" }?.preselected == true)
    }

    // MARK: Developer

    @Test func developerFindsBuildProductsCachesAndStaleNodeModules() async throws {
        let tree = try TempTree.demo()
        let items = try await DeveloperScanner().scan(root: tree.root, progress: noProgress)

        let xcode = items.filter { $0.category == .xcode }
        #expect(Set(xcode.filter { $0.kind == .derivedData }.map(\.name)) ==
                ["Sketchboard-bqzkhvnmtrwpxe", "WeatherBoard-fhqplmzzxkwtab", "ModuleCache.noindex"])
        let support = xcode.filter { $0.kind == .deviceSupport }
        #expect(support.count == 3)
        // The newest device support folder is kept unless the user ticks it.
        #expect(Set(support.filter { !$0.preselected }.map(\.name)) == ["18.2 (22C152) arm64e"])
        let archives = xcode.filter { $0.kind == .xcodeArchive }
        #expect(archives.count == 1 && archives.allSatisfy { $0.safety == .review && !$0.preselected })

        #expect(Set(items.filter { $0.category == .devCaches }.map(\.group)) ==
                ["Homebrew", "npm", "Yarn", "pnpm", "pip", "CocoaPods", "Swift Package Manager", "Gradle", "Carthage"])

        let modules = items.filter { $0.category == .nodeModules }
        #expect(Set(modules.compactMap(\.detail)) == ["old-landing-page", "blog-2023"])
        #expect(modules.allSatisfy { $0.safety == .review && !$0.preselected && $0.name == "node_modules" })

        for item in items {
            #expect(DeletionGuard(root: tree.root).evaluate(item.url, category: item.category) == .allowed)
        }
    }

    // MARK: Sizes

    @Test func hardLinksAreCountedOnce() throws {
        let tree = try TempTree()
        let original = try tree.write("Library/Caches/com.example.App/data.bin", bytes: 1 << 20)
        try FileManager.default.linkItem(at: original, to: tree.root.library("Caches/com.example.App/link.bin"))
        try FileManager.default.linkItem(at: original, to: tree.root.library("Caches/com.example.App/sub-link.bin"))

        let single = try DiskMeasure.size(of: original)
        let folder = try DiskMeasure.size(of: tree.root.library("Caches/com.example.App"))
        #expect(single >= 1 << 20)
        #expect(folder < single * 2)
    }

    @Test func packagesAreTreatedAsOneItem() async throws {
        let tree = try TempTree()
        try tree.write("Movies/Project.fcpbundle/Media/clip-a.mov", bytes: 300_000)
        try tree.write("Movies/Project.fcpbundle/Media/clip-b.mov", bytes: 300_000)
        try tree.write("Movies/Project.fcpbundle/Media/same.bin", bytes: 50_000, content: 7)
        try tree.write("Movies/Other.fcpbundle/same.bin", bytes: 50_000, content: 7)
        try tree.write("Movies/Loose.mov", bytes: 300_000)

        let folders = [tree.root.home("Movies")]
        let large = try await LargeFilesScanner(folders: folders, minimumSize: 200_000).scan(root: tree.root, progress: noProgress)
        #expect(Set(large.map(\.name)) == ["Project.fcpbundle", "Loose.mov"])
        #expect(try #require(large.first { $0.name == "Project.fcpbundle" }).size >= 650_000)

        // Identical files inside packages are never reported as duplicates.
        let groups = try await DuplicateFinder(folders: folders).findGroups(root: tree.root, progress: noProgress)
        #expect(groups.isEmpty)
    }

    // MARK: Large files

    @Test func largeFilesAreNeverPreselected() async throws {
        let tree = try TempTree.demo()
        let scanner = LargeFilesScanner(folders: LargeFilesScanner.defaultFolders(for: tree.root), minimumSize: 100_000)
        let items = try await scanner.scan(root: tree.root, progress: noProgress)
        #expect(Set(items.map(\.name)).isSuperset(of: ["Lisbon trip 2024.mov", "Screen recording.mov",
                                                       "ubuntu-24.04-desktop-arm64.iso", "Archive 2022.zip"]))
        #expect(!items.contains { $0.name == "Notes.txt" || $0.name == "Budget.xlsx" })
        #expect(items.allSatisfy { $0.safety == .personal && !$0.preselected })
        #expect(items.map(\.size) == items.map(\.size).sorted(by: >))
        #expect(items.first { $0.name == "Lisbon trip 2024.mov" }?.fileKind == .video)
        #expect(items.first { $0.name == "ubuntu-24.04-desktop-arm64.iso" }?.fileKind == .diskImage)
    }

    // MARK: Duplicates

    @Test func duplicatesAreGroupedByContent() async throws {
        let tree = try TempTree.demo()
        let folders = ["Documents", "Desktop", "Downloads", "Movies"].map { tree.root.home($0) }
        let groups = try await DuplicateFinder(folders: folders).findGroups(root: tree.root, progress: noProgress)

        let shapes = Set(groups.map { Set($0.files.map(\.name)) })
        #expect(shapes == [
            ["IMG_2041.jpg", "IMG_2041 copy.jpg"],
            ["Annual report.pdf", "Annual report (1).pdf"],
            ["Birthday clip.mov"],
            ["Demo track.wav"]
        ])
        #expect(groups.first { $0.files.contains { $0.name == "IMG_2041 copy.jpg" } }?.files.count == 3)
        #expect(groups.allSatisfy { $0.files.allSatisfy { !$0.preselected && $0.safety == .personal } })
        // Oldest copy first.
        let photo = try #require(groups.first { $0.files.count == 3 })
        #expect(photo.files.first?.url.path.hasSuffix("Documents/Photos/IMG_2041.jpg") == true)
        #expect(photo.reclaimable == photo.size * 2)
    }

    @Test func emptyFilesAndHardLinksAreNotDuplicates() async throws {
        let tree = try TempTree()
        try tree.write("Documents/empty-a.txt", bytes: 0)
        try tree.write("Documents/empty-b.txt", bytes: 0)
        let original = try tree.write("Documents/original.bin", bytes: 200_000, content: 3)
        try FileManager.default.linkItem(at: original, to: tree.root.home("Documents/hard-link.bin"))
        // Same size, same start and end, different middle: only the full hash tells them apart.
        var data = Data(repeating: 9, count: 400_000)
        try tree.write("Documents/almost-a.bin", bytes: 8)
        try data.write(to: tree.root.home("Documents/almost-a.bin"))
        data[200_000] = 1
        try data.write(to: tree.root.home("Documents/almost-b.bin"))

        let finder = DuplicateFinder(folders: [tree.root.home("Documents")])
        #expect(try await finder.findGroups(root: tree.root, progress: noProgress).isEmpty)

        try tree.write("Documents/real-copy.bin", bytes: 200_000, content: 3)
        let groups = try await finder.findGroups(root: tree.root, progress: noProgress)
        #expect(groups.count == 1)
        #expect(groups.first?.files.count == 2)
    }

    @Test func oneCopyOfEachDuplicateAlwaysStays() async throws {
        let tree = try TempTree.demo()
        let folders = ["Documents", "Desktop", "Downloads", "Movies"].map { tree.root.home($0) }
        let groups = try await DuplicateFinder(folders: folders).findGroups(root: tree.root, progress: noProgress)
        let everything = groups.flatMap(\.files)

        // The interface asks to remove every copy of every group.
        let report = await Cleaner(root: tree.root).clean(everything, scope: folders,
                                                           duplicateGroups: groups.map { $0.files.map(\.url) })
        #expect(report.removedCount == everything.count - groups.count)
        #expect(report.outcomes.filter { $0.result == .refused(.lastCopy) }.count == groups.count)
        for group in groups {
            let survivors = group.files.filter { FileManager.default.fileExists(atPath: $0.url.path) }
            #expect(survivors.count == 1)
        }
    }

    // MARK: Apps

    @Test func uninstallerMatchesFilesByBundleIdentifier() async throws {
        let tree = try TempTree.demo()
        let apps = AppInventory.installedApps(root: tree.root)
        #expect(Set(apps.map(\.name)) == ["Sketchboard", "Lumen Player", "Harbor Notes", "Quill Writer",
                                          "Tessera Maps", "Safari", "Brightmail"])
        #expect(apps.filter(\.isProtected).map(\.bundleID) == ["com.apple.Safari"])

        let sketchboard = try #require(apps.first { $0.bundleID == "dev.northwind.Sketchboard" })
        #expect(sketchboard.version == "4.2")
        let related = try await AppInventory.relatedItems(for: sketchboard, root: tree.root)
        #expect(Set(related.map { "\($0.group)/\($0.name)" }) == [
            "Application Support/dev.northwind.Sketchboard", "Caches/dev.northwind.Sketchboard",
            "Preferences/dev.northwind.Sketchboard.plist",
            "Saved Application State/dev.northwind.Sketchboard.savedState",
            "HTTPStorages/dev.northwind.Sketchboard", "LaunchAgents/dev.northwind.Sketchboard.updater.plist",
            "Logs/Sketchboard"
        ])
        // Found by name only: left for the user to decide.
        #expect(related.first { $0.name == "Sketchboard" }?.preselected == false)
        // Close to the identifier, but not exactly it: also left for the user.
        let loose: Set<String> = ["Sketchboard", "dev.northwind.Sketchboard.updater.plist"]
        #expect(related.first { $0.name == "dev.northwind.Sketchboard.updater.plist" }?.preselected == false)
        #expect(related.filter { !loose.contains($0.name) }.allSatisfy { $0.preselected })

        let bundle = try await AppInventory.bundleItem(for: sketchboard)
        let report = await Cleaner(root: tree.root).clean([bundle] + related)
        #expect(report.notRemovedCount == 0)
        #expect(!FileManager.default.fileExists(atPath: sketchboard.url.path))
        #expect(AppInventory.installedApps(root: tree.root).count == apps.count - 1)

        // A system app cannot be removed even if asked.
        let safari = try #require(apps.first { $0.bundleID == "com.apple.Safari" })
        let refused = await Cleaner(root: tree.root).clean([try await AppInventory.bundleItem(for: safari)])
        #expect(refused.outcomes.first?.result == .refused(.protectedApplication))
        #expect(FileManager.default.fileExists(atPath: safari.url.path))
    }

    @Test func leftoversIgnoreInstalledAppsAndApple() async throws {
        let tree = try TempTree.demo()
        try tree.write("Library/Preferences/com.apple.dock.plist")
        try tree.write("Library/Preferences/com.tessera.Maps.helper.plist")
        try tree.write("Library/Application Support/Plain Folder/data.db")

        let items = try await LeftoversScanner().scan(root: tree.root, progress: noProgress)
        #expect(Set(items.map(\.name)) == ["com.oldstudio.PixelForge", "com.oldstudio.PixelForge.plist",
                                           "net.driftwood.Timer", "com.zephyr.chat-desktop",
                                           "com.zephyr.chat-desktop.savedState"])
        #expect(items.allSatisfy { $0.safety == .review && !$0.preselected })
        #expect(items.first { $0.name == "net.driftwood.Timer" }?.group == "Timer")
        #expect(items.first { $0.name == "com.zephyr.chat-desktop" }?.group == "Chat Desktop")
        #expect(!items.contains { $0.name.hasPrefix("com.apple.") })
    }

    // MARK: Startup items

    @Test func disablingAndEnablingAStartupItemLeavesEverythingAsItWas() throws {
        let tree = try TempTree.demo()
        let storage = tree.base.appendingPathComponent("Storage/DisabledAgents")
        let manager = StartupManager(root: tree.root, storage: storage, controller: InertLaunchController())

        let before = manager.items()
        #expect(before.count == 5)
        #expect(Set(before.filter { $0.scope == .userAgent }.map(\.label)) ==
                ["dev.northwind.Sketchboard.updater", "io.lumen.Player.agent", "com.oldstudio.PixelForge.helper"])
        #expect(before.first { $0.label == "com.oldstudio.PixelForge.helper" }?.programExists == false)
        #expect(before.first { $0.label == "dev.northwind.Sketchboard.updater" }?.programExists == true)
        #expect(before.first { $0.label == "io.lumen.Player.agent" }?.owner == "Lumen Player")

        let agent = try #require(before.first { $0.label == "io.lumen.Player.agent" })
        let original = try Data(contentsOf: agent.plist)
        let snapshot = tree.snapshot()

        let disabled = try manager.disable(agent)
        #expect(disabled.isDisabled)
        #expect(!FileManager.default.fileExists(atPath: agent.plist.path))
        #expect(manager.items().first { $0.label == agent.label }?.isDisabled == true)
        #expect(manager.items().count == 5)

        let enabled = try manager.enable(disabled)
        #expect(enabled.plist == agent.plist)
        #expect(try Data(contentsOf: agent.plist) == original)
        #expect(manager.items().map(\.id).sorted() == before.map(\.id).sorted())
        #expect(tree.snapshot().subtracting(["Storage", "Storage/DisabledAgents"]) == snapshot)

        // System-wide items are read-only.
        let daemon = try #require(before.first { $0.scope == .globalDaemon })
        #expect(throws: StartupError.self) { try manager.disable(daemon) }
        #expect(FileManager.default.fileExists(atPath: daemon.plist.path))
    }

    // MARK: Disk map

    @Test func diskMapAddsUpAndGroupsSmallItems() async throws {
        let tree = try TempTree()
        for index in 0..<12 { try tree.write("Documents/Many/file-\(index).bin", bytes: 10_000 * (index + 1)) }
        try tree.write("Documents/Big/huge.bin", bytes: 900_000)
        try tree.write("Documents/Thing.app/Contents/MacOS/Thing", bytes: 100_000)
        try tree.write("Documents/Skipped/secret.bin", bytes: 500_000)

        let scanner = DiskMapScanner(exclusions: ExclusionList([tree.root.home("Documents/Skipped").path]), maxChildren: 5)
        let map = try await scanner.scan(tree.root.home("Documents"))

        #expect(map.children.map(\.name) == ["Big", "Many", "Thing.app"])
        #expect(map.size >= map.children.reduce(0) { $0 + $1.size })
        let many = try #require(map.children.first { $0.name == "Many" })
        #expect(many.children.count == 6)
        #expect(many.children.last?.isRemainder == true)
        #expect(many.children.reduce(0) { $0 + $1.size } <= many.size)
        #expect(many.itemCount == 12)
        let app = try #require(map.children.first { $0.name == "Thing.app" })
        #expect(app.isPackage && app.children.isEmpty && app.size >= 100_000)
        #expect(try DiskMeasure.size(of: tree.root.home("Documents/Big")) == map.children[0].size)
    }

    // MARK: Exclusions

    @Test func exclusionsAreRespectedByEveryScanner() async throws {
        let tree = try TempTree.demo()
        let root = tree.root
        let excluded = [
            root.library("Caches/io.lumen.Player"), root.library("Caches/Firefox"), root.home("Downloads/Sketchboard-4.2.dmg"),
            root.library("Developer/Xcode/DerivedData"), root.home(".npm"), root.home("Developer/blog-2023"),
            root.home("Movies"), root.home("Documents/Photos"), root.library("Containers/net.driftwood.Timer"),
            root.library("Application Support/dev.northwind.Sketchboard")
        ]
        let exclusions = ExclusionList(excluded.map(\.path))
        let folders = ["Documents", "Desktop", "Downloads", "Movies"].map { root.home($0) }

        var items = try await SystemJunkScanner(exclusions: exclusions).scan(root: root, progress: noProgress)
        items += try await DeveloperScanner(exclusions: exclusions).scan(root: root, progress: noProgress)
        items += try await LargeFilesScanner(folders: folders, minimumSize: 1000, exclusions: exclusions).scan(root: root, progress: noProgress)
        items += try await DuplicateFinder(folders: folders, exclusions: exclusions).scan(root: root, progress: noProgress)
        items += try await LeftoversScanner(exclusions: exclusions).scan(root: root, progress: noProgress)
        let app = try #require(AppInventory.installedApps(root: root).first { $0.name == "Sketchboard" })
        items += try await AppInventory.relatedItems(for: app, root: root, exclusions: exclusions)

        #expect(items.count > 40)
        for item in items {
            #expect(!exclusions.contains(item.url), "\(item.url.path) is excluded")
        }
        // The photo group lost its excluded copy but the other two are still a pair.
        #expect(items.filter { $0.category == .duplicates && $0.name.hasPrefix("IMG_2041") }.count == 2)
        #expect(!items.contains { $0.category == .duplicates && $0.name == "Birthday clip.mov" })
    }

    // MARK: Cancelling

    @Test func cancellingAScanLeavesNothingBehind() async throws {
        let tree = try TempTree()
        for folder in 0..<40 {
            for file in 0..<60 {
                try tree.write("Library/Caches/com.example.App\(folder)/blob-\(file).bin", bytes: 512)
            }
        }
        let snapshot = tree.snapshot()
        let root = tree.root

        final class Box: @unchecked Sendable { var task: Task<[CleanItem], Error>? }
        let box = Box()
        let task = Task { () throws -> [CleanItem] in
            try await Task.sleep(for: .milliseconds(50))
            return try await SystemJunkScanner().scan(root: root) { _ in box.task?.cancel() }
        }
        box.task = task
        await #expect(throws: CancellationError.self) { try await task.value }

        #expect(tree.snapshot() == snapshot)
        let complete = try await SystemJunkScanner().scan(root: root, progress: noProgress)
        #expect(complete.count == 40)
        #expect(complete.allSatisfy { $0.size >= 60 * 512 })
    }

    @Test func progressReportsWhatWasFound() async throws {
        let tree = try TempTree.demo()
        final class Collector: @unchecked Sendable {
            let lock = NSLock()
            var last = ScanProgress()
            var calls = 0
        }
        let collector = Collector()
        let items = try await SystemJunkScanner().scan(root: tree.root) { progress in
            collector.lock.lock()
            if progress.itemsFound >= collector.last.itemsFound { collector.last = progress }
            collector.calls += 1
            collector.lock.unlock()
        }
        #expect(collector.calls >= items.count)
        #expect(collector.last.itemsFound == items.count)
        #expect(collector.last.bytesFound == items.reduce(0) { $0 + $1.size })
    }
}
