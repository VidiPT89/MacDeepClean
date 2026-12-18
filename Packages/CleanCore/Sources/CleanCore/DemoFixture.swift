import Foundation

/// Builds a pretend Mac inside a temporary folder: sample caches, projects, apps and personal
/// files, so the app can be explored (and tested) without touching anything real.
public struct DemoFixture {
    public enum Scale: Sendable {
        /// Realistic sizes when the disk can clone files at no cost, small ones otherwise.
        case automatic
        /// Every size divided by the given number. Used by tests.
        case reduced(Int)
    }

    private let base: URL
    private let root: FileSystemRoot
    private let divisor: Int
    private let now: Date
    private var seed: URL?
    private var seedSize = 0
    private var serial = 0
    private let fm = FileManager.default

    @discardableResult
    public static func create(at base: URL, scale: Scale = .automatic, now: Date = Date()) throws -> FileSystemRoot {
        var fixture = try DemoFixture(base: base, scale: scale, now: now)
        try fixture.build()
        return fixture.root
    }

    private init(base: URL, scale: Scale, now: Date) throws {
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        self.base = base.resolvingSymlinksInPath().standardizedFileURL
        self.root = .simulated(base: base)
        self.now = now
        switch scale {
        case .reduced(let value):
            divisor = max(1, value)
        case .automatic:
            let values = try? self.base.resourceValues(forKeys: [.volumeSupportsFileCloningKey,
                                                                 .volumeAvailableCapacityForImportantUsageKey])
            let roomy = (values?.volumeAvailableCapacityForImportantUsage ?? 0) > 4_000_000_000
            divisor = (values?.volumeSupportsFileCloning == true && roomy) ? 1 : 400
        }
    }

    // MARK: Writing files

    private mutating func makeSeed() throws {
        guard divisor == 1 else { return }
        let url = base.appendingPathComponent(".seed")
        let megabytes = 512
        var block = Data(count: 1 << 20)
        block.withUnsafeMutableBytes { buffer in
            var state: UInt64 = 0x9E37_79B9_7F4A_7C15
            for index in stride(from: 0, to: buffer.count, by: 8) {
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                buffer.storeBytes(of: state, toByteOffset: index, as: UInt64.self)
            }
        }
        fm.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        for _ in 0..<megabytes { try handle.write(contentsOf: block) }
        try handle.close()
        seed = url
        seedSize = megabytes << 20
    }

    /// Creates a file of roughly `megabytes`. Files given the same `content` are identical;
    /// every other file is unique.
    private mutating func file(_ url: URL, _ megabytes: Double, age days: Int? = nil, content: String? = nil) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        serial += 1
        let bytes = max(96, Int(megabytes * 1_000_000) / divisor)
        var tag = Data((content ?? "unique-\(serial)-\(url.lastPathComponent)").utf8)
        tag.append(Data(repeating: 0x2E, count: max(0, 96 - tag.count)))

        if let seed, bytes > 256 * 1024, bytes <= seedSize, clonefile(seed.path, url.path, 0) == 0 {
            let handle = try FileHandle(forWritingTo: url)
            try handle.truncate(atOffset: UInt64(bytes))
            try handle.seek(toOffset: 0)
            try handle.write(contentsOf: tag)
            try handle.close()
        } else {
            var data = Data(capacity: bytes)
            while data.count < bytes { data.append(tag) }
            try data.prefix(bytes).write(to: url)
        }
        if let days { Self.setAge(url, days: days, now: now) }
    }

    static func setAge(_ url: URL, days: Int, now: Date) {
        let stamp = now.addingTimeInterval(-Double(days) * 86_400).timeIntervalSince1970
        var times = [timeval(tv_sec: Int(stamp), tv_usec: 0), timeval(tv_sec: Int(stamp), tv_usec: 0)]
        utimes(url.path, &times)
    }

    private mutating func home(_ path: String, _ megabytes: Double, age days: Int? = nil, content: String? = nil) throws {
        try file(root.home(path), megabytes, age: days, content: content)
    }

    private mutating func library(_ path: String, _ megabytes: Double, age days: Int? = nil) throws {
        try file(root.library(path), megabytes, age: days)
    }

    private func plist(_ url: URL, _ content: [String: Any]) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: content, format: .xml, options: 0).write(to: url)
    }

    private mutating func app(_ name: String, id: String, version: String, megabytes: Double, in dir: URL? = nil) throws {
        let bundle = (dir ?? root.applicationDirs[0]).appendingPathComponent("\(name).app")
        try plist(bundle.appendingPathComponent("Contents/Info.plist"), [
            "CFBundleIdentifier": id, "CFBundleName": name, "CFBundleShortVersionString": version,
            "CFBundleExecutable": name, "CFBundlePackageType": "APPL"
        ])
        try file(bundle.appendingPathComponent("Contents/MacOS/\(name)"), megabytes * 0.3)
        try file(bundle.appendingPathComponent("Contents/Resources/Assets.car"), megabytes * 0.7)
    }

    private func agent(_ folder: URL, label: String, program: String) throws {
        try plist(folder.appendingPathComponent("\(label).plist"),
                  ["Label": label, "ProgramArguments": [program], "RunAtLoad": true])
    }

    // MARK: Contents

    private mutating func build() throws {
        try makeSeed()
        for folder in ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Library/Caches",
                       "Library/Preferences", ".Trash"] {
            try fm.createDirectory(at: root.home(folder), withIntermediateDirectories: true)
        }
        try systemJunk()
        try developer()
        try personalFiles()
        try applications()
        try startupItems()
        try trash()
        if let seed { try? fm.removeItem(at: seed) }
    }

    private mutating func systemJunk() throws {
        try library("Caches/dev.northwind.Sketchboard/fsCachedData/canvas-tiles.cache", 290)
        try library("Caches/dev.northwind.Sketchboard/fsCachedData/thumbnails.cache", 130)
        try library("Caches/io.lumen.Player/artwork.db", 190)
        try library("Caches/io.lumen.Player/streams/segment-cache.bin", 120)
        try library("Caches/com.harbor.Notes/Cache.db", 96)
        try library("Caches/org.quill.Writer/fonts.cache", 58)
        try library("Caches/com.brightmail.Client/attachments.cache", 187)
        try library("Caches/com.tessera.Maps/tiles/region-eu.pack", 240)

        try library("Logs/Sketchboard/sketchboard.log", 12, age: 12)
        try library("Logs/Lumen Player/player.log", 7, age: 40)
        try library("Logs/Tessera Maps/sync.log", 3, age: 5)
        for (index, name) in ["Sketchboard", "Lumen Player", "Quill Writer", "Sketchboard"].enumerated() {
            try library("Logs/DiagnosticReports/\(name)-2026-0\(index + 3)-1\(index).ips", 0.4, age: 30 * (index + 1))
        }

        try library("Caches/com.apple.Safari/WebKitCache/Version 17/Blobs/blob-store", 380)
        try library("Caches/Google/Chrome/Default/Cache/Cache_Data/data_1", 400)
        try library("Caches/Google/Chrome/Default/Code Cache/js/index", 220)
        try library("Caches/Firefox/Profiles/demo.default-release/cache2/entries.bin", 210)
        try library("Caches/Arc/User Data/Default/Cache/data_0", 150)

        let mail = "Containers/com.apple.mail/Data/Library/Mail Downloads"
        try library("\(mail)/7A1C/Invoice March.pdf", 4, age: 60)
        try library("\(mail)/9F02/Holiday photos.zip", 48, age: 120)
        try library("\(mail)/B311/Floor plan.pdf", 9, age: 15)

        try home("Downloads/Sketchboard-4.2.dmg", 310, age: 90)
        try home("Downloads/LumenPlayer-2.8.pkg", 120, age: 200)
        try home("Downloads/font-collection.zip", 45, age: 45)
        try home("Downloads/Tessera-Maps-latest.dmg", 80, age: 3)

        let backup = root.library("Application Support/MobileSync/Backup/00008110-000A1D2E3C4B801E")
        try plist(backup.appendingPathComponent("Info.plist"), [
            "Device Name": "iPhone", "Product Name": "iPhone 15 Pro",
            "Last Backup Date": now.addingTimeInterval(-210 * 86_400)
        ])
        try file(backup.appendingPathComponent("Manifest.db"), 300, age: 210)
        try file(backup.appendingPathComponent("3d/3d0d7e5fb2ce288813306e4d4636395e047a3d28"), 500, age: 210)
        try file(backup.appendingPathComponent("a4/a49bfab36504be1bf563c1d1813b05efd6076717"), 480, age: 210)
        try file(backup.appendingPathComponent("f1/f1c4a8b1e9f0c52ad0a1a0b6bfa3d5f1c2e7b9aa"), 420, age: 210)
    }

    private mutating func developer() throws {
        let xcode = "Developer/Xcode"
        try library("\(xcode)/DerivedData/Sketchboard-bqzkhvnmtrwpxe/Build/Products/Debug/Sketchboard.o", 480, age: 20)
        try library("\(xcode)/DerivedData/Sketchboard-bqzkhvnmtrwpxe/Index.noindex/DataStore/index.db", 300, age: 20)
        try library("\(xcode)/DerivedData/WeatherBoard-fhqplmzzxkwtab/Build/Intermediates.noindex/build.db", 350, age: 150)
        try library("\(xcode)/DerivedData/ModuleCache.noindex/modules.pcm", 260, age: 8)
        try library("Developer/CoreSimulator/Caches/dyld/24A335/dyld_sim_shared_cache", 420, age: 70)
        try library("\(xcode)/iOS DeviceSupport/17.4 (21E219) arm64e/Symbols/System/dyld_shared_cache", 450, age: 300)
        try library("\(xcode)/iOS DeviceSupport/18.1 (22B83) arm64e/Symbols/System/dyld_shared_cache", 480, age: 120)
        try library("\(xcode)/iOS DeviceSupport/18.2 (22C152) arm64e/Symbols/System/dyld_shared_cache", 490, age: 14)
        try library("\(xcode)/UserData/Previews/Simulator Devices/preview-cache.bin", 130, age: 33)
        try library("\(xcode)/Archives/2026-03-02/Sketchboard 02-03-2026.xcarchive/Products/Sketchboard.bin", 220, age: 280)
        try library("Caches/com.apple.dt.Xcode/Downloads/documentation.cache", 75, age: 50)

        try library("Caches/Homebrew/downloads/node-22.11.0.bottle.tar.gz", 190, age: 60)
        try library("Caches/Homebrew/downloads/python-3.13.1.bottle.tar.gz", 150, age: 44)
        try home(".npm/_cacache/content-v2/sha512/packed-content.bin", 410, age: 25)
        try home(".npm/_cacache/index-v5/index.bin", 22, age: 25)
        try library("Caches/Yarn/v6/packages.bin", 180, age: 130)
        try library("pnpm/store/v3/files/store.bin", 160, age: 95)
        try library("Caches/pip/http-v2/wheels.bin", 150, age: 77)
        try library("Caches/CocoaPods/Pods/Release/pods.bin", 90, age: 240)
        try library("Caches/org.swift.swiftpm/repositories/checkouts.bin", 200, age: 18)
        try home(".gradle/caches/modules-2/files-2.1/artifacts.bin", 330, age: 160)
        try library("Caches/org.carthage.CarthageKit/dependencies/frameworks.bin", 64, age: 500)

        try home("Developer/old-landing-page/package.json", 0.002, age: 210)
        try home("Developer/old-landing-page/index.html", 0.02, age: 210)
        try home("Developer/old-landing-page/node_modules/.package-lock.json", 0.3, age: 210)
        try home("Developer/old-landing-page/node_modules/webpack/lib/bundle.js", 280, age: 210)
        try home("Developer/blog-2023/package.json", 0.002, age: 420)
        try home("Developer/blog-2023/node_modules/next/dist/compiled.js", 190, age: 420)
        try home("Developer/current-app/package.json", 0.002, age: 2)
        try home("Developer/current-app/node_modules/react/index.js", 240, age: 2)
    }

    private mutating func personalFiles() throws {
        try home("Movies/Lisbon trip 2024.mov", 500, age: 400)
        try home("Movies/Screen recording.mov", 430, age: 30)
        try home("Movies/Tutorial part 1.mp4", 120, age: 190)
        try home("Downloads/ubuntu-24.04-desktop-arm64.iso", 490, age: 300)
        try home("Downloads/survey-dataset.csv", 140, age: 75)
        try home("Documents/Archive 2022.zip", 260, age: 700)
        try home("Documents/Scans/Contract signed.pdf", 55, age: 380)
        try home("Desktop/Quarterly review.pptx", 75, age: 100)
        try home("Documents/Notes.txt", 0.004, age: 6)
        try home("Documents/Budget.xlsx", 0.4, age: 20)
        try home("Pictures/Wallpapers/coast.heic", 14, age: 90)

        try home("Documents/Photos/IMG_2041.jpg", 6, age: 500, content: "photo-2041")
        try home("Desktop/IMG_2041 copy.jpg", 6, age: 210, content: "photo-2041")
        try home("Downloads/IMG_2041.jpg", 6, age: 30, content: "photo-2041")
        try home("Documents/Annual report.pdf", 18, age: 300, content: "annual-report")
        try home("Downloads/Annual report (1).pdf", 18, age: 280, content: "annual-report")
        try home("Movies/Birthday clip.mov", 85, age: 150, content: "birthday-clip")
        try home("Desktop/Birthday clip.mov", 85, age: 140, content: "birthday-clip")
        try home("Documents/Music/Demo track.wav", 42, age: 600, content: "demo-track")
        try home("Downloads/Demo track.wav", 42, age: 20, content: "demo-track")
    }

    private mutating func applications() throws {
        try app("Sketchboard", id: "dev.northwind.Sketchboard", version: "4.2", megabytes: 310)
        try app("Lumen Player", id: "io.lumen.Player", version: "2.8.1", megabytes: 180)
        try app("Harbor Notes", id: "com.harbor.Notes", version: "1.4", megabytes: 64)
        try app("Quill Writer", id: "org.quill.Writer", version: "3.0.2", megabytes: 120)
        try app("Tessera Maps", id: "com.tessera.Maps", version: "7.1", megabytes: 240)
        try app("Safari", id: "com.apple.Safari", version: "18.2", megabytes: 20)
        try app("Brightmail", id: "com.brightmail.Client", version: "5.5", megabytes: 96, in: root.applicationDirs[1])

        try library("Application Support/dev.northwind.Sketchboard/Library.sketchdb", 140)
        try library("Preferences/dev.northwind.Sketchboard.plist", 0.004)
        try library("Saved Application State/dev.northwind.Sketchboard.savedState/windows.plist", 2)
        try library("HTTPStorages/dev.northwind.Sketchboard/httpstorages.sqlite", 1)
        try library("Application Support/Lumen Player/Library.db", 60)
        try library("Preferences/io.lumen.Player.plist", 0.004)
        try library("Containers/com.harbor.Notes/Data/Library/notes-index.db", 35)
        try library("Preferences/org.quill.Writer.plist", 0.004)
        try library("Application Support/com.tessera.Maps/offline/portugal.map", 210)
        try library("Preferences/com.apple.finder.plist", 0.01)

        // What two removed apps left behind.
        try library("Application Support/com.oldstudio.PixelForge/Brushes/brush-library.pack", 210, age: 400)
        try library("Preferences/com.oldstudio.PixelForge.plist", 0.004, age: 400)
        try library("Containers/net.driftwood.Timer/Data/Library/timers.db", 22, age: 250)
        try library("Application Support/com.zephyr.chat-desktop/media-cache.bin", 95, age: 330)
        try library("Saved Application State/com.zephyr.chat-desktop.savedState/windows.plist", 3, age: 330)
    }

    private mutating func startupItems() throws {
        let apps = root.applicationDirs[0].path
        let updater = "\(apps)/Sketchboard.app/Contents/MacOS/Updater"
        try file(URL(fileURLWithPath: updater), 2)
        let agents = root.library("LaunchAgents")
        try agent(agents, label: "dev.northwind.Sketchboard.updater", program: updater)
        try agent(agents, label: "io.lumen.Player.agent", program: "\(apps)/Lumen Player.app/Contents/MacOS/Lumen Player")
        try agent(agents, label: "com.oldstudio.PixelForge.helper",
                  program: "\(apps)/PixelForge.app/Contents/MacOS/PixelForge Helper")
        try agent(root.systemLibrary.appendingPathComponent("LaunchAgents"), label: "com.tessera.Maps.sync",
                  program: "\(apps)/Tessera Maps.app/Contents/MacOS/Tessera Maps")
        try agent(root.systemLibrary.appendingPathComponent("LaunchDaemons"), label: "com.harbor.Notes.daemon",
                  program: "\(apps)/Harbor Notes.app/Contents/MacOS/Harbor Notes")
    }

    private mutating func trash() throws {
        try home(".Trash/Old draft.docx", 12, age: 9)
        try home(".Trash/installer-backup.dmg", 150, age: 21)
        try home(".Trash/Screenshots/Screenshot 1.png", 11, age: 4)
        try home(".Trash/Screenshots/Screenshot 2.png", 9, age: 4)
        try file(root.volumes.appendingPathComponent("Backup Drive/.Trashes/501/Old movie.mp4"), 320, age: 50)
    }
}
