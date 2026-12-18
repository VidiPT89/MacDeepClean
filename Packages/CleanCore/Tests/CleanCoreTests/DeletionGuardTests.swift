import Foundation
import Testing
@testable import CleanCore

@Suite struct DeletionGuardTests {
    /// A path each category is allowed to remove, relative to the home folder.
    static let samples: [(CleanCategory, String)] = [
        (.appCaches, "Library/Caches/com.example.App"),
        (.logs, "Library/Logs/App/app.log"),
        (.browserCaches, "Library/Caches/Firefox/Profiles"),
        (.mailDownloads, "Library/Containers/com.apple.mail/Data/Library/Mail Downloads/A1/file.pdf"),
        (.oldInstallers, "Downloads/Installer.dmg"),
        (.deviceBackups, "Library/Application Support/MobileSync/Backup/0000-AAAA"),
        (.xcode, "Library/Developer/Xcode/DerivedData/App-abc"),
        (.devCaches, ".npm/_cacache/content-v2"),
        (.nodeModules, "Developer/site/node_modules"),
        (.largeFiles, "Movies/Film.mov"),
        (.duplicates, "Documents/Copy.pdf"),
        (.appData, "Library/Preferences/com.example.App.plist"),
        (.leftovers, "Library/Application Support/com.gone.App"),
        (.diskMap, "Documents/Old/folder"),
        (.trash, ".Trash/Deleted.txt")
    ]

    static func scope(_ root: FileSystemRoot) -> [URL] {
        [root.home("Movies"), root.home("Documents"), root.home("Desktop"), root.home("Downloads")]
    }

    @Test func eachCategoryMayRemoveItsOwnItems() throws {
        let tree = try TempTree()
        let deletionGuard = DeletionGuard(root: tree.root)
        for (category, path) in Self.samples {
            try tree.write(path)
            let verdict = deletionGuard.evaluate(tree.root.home(path), category: category, scope: Self.scope(tree.root))
            #expect(verdict == .allowed, "\(category) should be able to remove \(path)")
        }
    }

    @Test func categoriesCannotReachEachOthersAreas() throws {
        let tree = try TempTree()
        let deletionGuard = DeletionGuard(root: tree.root)
        // Categories whose areas are meant to overlap with the sample of another one.
        let overlaps: [CleanCategory: Set<CleanCategory>] = [
            .appCaches: [.browserCaches, .appData, .leftovers, .diskMap],
            .logs: [.appData, .leftovers, .diskMap],
            .browserCaches: [.appCaches, .appData, .leftovers, .diskMap],
            .mailDownloads: [.appData, .leftovers, .diskMap],
            .oldInstallers: [.largeFiles, .duplicates, .diskMap],
            .deviceBackups: [.appData, .leftovers, .diskMap],
            .xcode: [.diskMap],
            .devCaches: [.diskMap],
            .nodeModules: [.diskMap],
            .largeFiles: [.duplicates, .diskMap],
            .duplicates: [.largeFiles, .diskMap],
            .appData: [.leftovers, .diskMap],
            .leftovers: [.appData, .diskMap],
            .diskMap: [.largeFiles, .duplicates],
            .trash: [.diskMap]
        ]
        for (owner, path) in Self.samples {
            try tree.write(path)
            for category in CleanCategory.allCases where category != owner && category != .application {
                if overlaps[owner]?.contains(category) == true { continue }
                let verdict = deletionGuard.evaluate(tree.root.home(path), category: category, scope: Self.scope(tree.root))
                #expect(verdict != .allowed, "\(category) must not remove \(path)")
            }
        }
    }

    @Test func protectedLocationsAreAlwaysRefused() throws {
        let tree = try TempTree()
        let root = tree.root
        let deletionGuard = DeletionGuard(root: root)
        let protected: [URL] = [
            root.home, root.library, root.home.deletingLastPathComponent(), tree.base,
            root.home("Documents"), root.home("Desktop"), root.home("Downloads"), root.home("Pictures"),
            root.home("Music"), root.home("Movies"),
            root.library("Keychains"), root.library("Keychains/login.keychain-db"),
            root.library("Mail/V10/MailData/Envelope Index"), root.library("Messages/chat.db"),
            root.library("Mobile Documents/com~apple~CloudDocs/Notes.txt"),
            root.home(".ssh/id_ed25519"), root.home(".gnupg/pubring.kbx"),
            root.home("Pictures/Photos Library.photoslibrary"),
            root.home("Pictures/Photos Library.photoslibrary/originals/0/photo.heic"),
            root.home("Music/Music/Music Library.musiclibrary/Library.musicdb"),
            root.home("Movies/TV/TV Library.tvlibrary"),
            root.library("Application Support/1Password/data.sqlite"),
            root.library("Group Containers/2BUA8C4S2C.com.agilebits/Library/vault.db"),
            root.library("Application Support/Bitwarden/data.json"),
            root.library("Caches/com.bitwarden.desktop"),
            root.library("Containers/com.apple.Passwords/Data"),
            root.library("Caches"), root.library("Application Support"), root.library("Preferences"),
            root.systemLibrary.appendingPathComponent("LaunchDaemons/com.example.plist"),
            tree.base.appendingPathComponent("System/Library/CoreServices/Finder.app"),
            root.applicationDirs[0].appendingPathComponent("Example.app/Contents/Resources/big.car"),
            URL(fileURLWithPath: "/System/Library/CoreServices"), URL(fileURLWithPath: "/usr/bin/ssh"),
            URL(fileURLWithPath: "/bin/ls"), URL(fileURLWithPath: "/sbin/mount"), URL(fileURLWithPath: "/etc/hosts"),
            URL(fileURLWithPath: "/private/var/db"), URL(fileURLWithPath: "/Library/Preferences"),
            URL(fileURLWithPath: "/Applications/Safari.app")
        ]
        let scope = Self.scope(root) + [root.home, root.home("Pictures"), root.home("Music")]
        for url in protected {
            for category in CleanCategory.allCases {
                let verdict = deletionGuard.evaluate(url, category: category, scope: scope)
                #expect(verdict != .allowed, "\(url.path) must be refused for \(category)")
            }
        }
    }

    @Test func realSystemAndHomeAreRefusedOnTheRealRoot() {
        // Only decisions are taken here: nothing is read from or written to the real home folder.
        let deletionGuard = DeletionGuard(root: .real)
        let home = FileSystemRoot.real.home
        let paths = [
            "/System/Library/Frameworks", "/usr/lib/dyld", "/bin/zsh", "/sbin/ping", "/private/etc/hosts",
            "/var/log/system.log", "/Library/Application Support", "/Applications/Utilities",
            home.path, home.path + "/Library", home.path + "/Library/Keychains/login.keychain-db",
            home.path + "/Library/Mail/V10", home.path + "/Library/Messages/chat.db",
            home.path + "/Library/Mobile Documents/com~apple~CloudDocs", home.path + "/.ssh/known_hosts",
            home.path + "/Documents", home.path + "/Pictures/Photos Library.photoslibrary"
        ]
        for path in paths {
            for category in CleanCategory.allCases {
                let verdict = deletionGuard.evaluate(URL(fileURLWithPath: path), category: category, scope: [home])
                #expect(verdict != .allowed, "\(path) must be refused for \(category)")
            }
        }
    }

    @Test func symbolicLinksCannotEscape() throws {
        let tree = try TempTree()
        let outside = try TempTree()
        let fm = FileManager.default
        let deletionGuard = DeletionGuard(root: tree.root)
        let victim = try outside.write("Documents/Important.txt")

        // A link, inside the caches, to a file outside the root.
        let link = tree.root.library("Caches/link-to-outside")
        try fm.createSymbolicLink(at: link, withDestinationURL: victim)
        #expect(deletionGuard.evaluate(link, category: .appCaches) == .refused(.symbolicLinkEscape))

        // A link to a personal folder of the same root.
        let personal = tree.root.library("Caches/link-to-documents")
        try fm.createSymbolicLink(at: personal, withDestinationURL: tree.root.home("Documents"))
        #expect(deletionGuard.evaluate(personal, category: .appCaches) == .refused(.symbolicLinkEscape))

        // A linked folder on the way: the file really lives outside.
        let folderLink = tree.root.library("Caches/linked-folder")
        try fm.createSymbolicLink(at: folderLink, withDestinationURL: victim.deletingLastPathComponent())
        let through = folderLink.appendingPathComponent("Important.txt")
        #expect(deletionGuard.evaluate(through, category: .appCaches) != .allowed)

        // A link that stays inside the allowed area is fine.
        let target = try tree.write("Library/Caches/com.example.App/data.bin")
        let inner = tree.root.library("Caches/inner-link")
        try fm.createSymbolicLink(at: inner, withDestinationURL: target)
        #expect(deletionGuard.evaluate(inner, category: .appCaches) == .allowed)
        #expect(fm.fileExists(atPath: victim.path))
    }

    @Test func dotDotIsNormalisedBeforeDeciding() throws {
        let tree = try TempTree()
        let deletionGuard = DeletionGuard(root: tree.root)
        try tree.write("Library/Caches/com.example.App/data.bin")
        try tree.write("Library/Keychains/login.keychain-db")

        let sneaky = URL(fileURLWithPath: tree.root.library.path + "/Caches/com.example.App/../../Keychains/login.keychain-db")
        #expect(deletionGuard.evaluate(sneaky, category: .appCaches) != .allowed)

        let toHome = URL(fileURLWithPath: tree.root.library.path + "/Caches/../..")
        #expect(deletionGuard.evaluate(toHome, category: .appCaches) != .allowed)

        let harmless = URL(fileURLWithPath: tree.root.library.path + "/Caches/other/../com.example.App")
        #expect(deletionGuard.evaluate(harmless, category: .appCaches) == .allowed)
    }

    @Test func applicationsNeedToBeRemovableBundles() throws {
        let tree = try TempTree.demo()
        let root = tree.root
        let deletionGuard = DeletionGuard(root: root)
        let apps = root.applicationDirs[0]

        #expect(deletionGuard.evaluate(apps.appendingPathComponent("Sketchboard.app"), category: .application) == .allowed)
        #expect(deletionGuard.evaluate(root.applicationDirs[1].appendingPathComponent("Brightmail.app"), category: .application) == .allowed)
        #expect(deletionGuard.evaluate(apps.appendingPathComponent("Safari.app"), category: .application) == .refused(.protectedApplication))
        #expect(deletionGuard.evaluate(apps, category: .application) != .allowed)
        #expect(deletionGuard.evaluate(apps.appendingPathComponent("Sketchboard.app/Contents/MacOS/Sketchboard"), category: .application) != .allowed)
        #expect(deletionGuard.evaluate(apps.appendingPathComponent("Sketchboard.app/Contents/Helpers/Helper.app"), category: .application) != .allowed)
        #expect(deletionGuard.evaluate(root.home("Documents/Fake.app"), category: .application) != .allowed)
        // Other categories never reach into the applications folder.
        #expect(deletionGuard.evaluate(apps.appendingPathComponent("Sketchboard.app"), category: .diskMap) != .allowed)
    }

    @Test func personalFilesNeedAFolderTheUserPicked() throws {
        let tree = try TempTree()
        let deletionGuard = DeletionGuard(root: tree.root)
        let film = try tree.write("Movies/Film.mov")
        #expect(deletionGuard.evaluate(film, category: .largeFiles, scope: []) != .allowed)
        #expect(deletionGuard.evaluate(film, category: .largeFiles, scope: [tree.root.home("Documents")]) != .allowed)
        #expect(deletionGuard.evaluate(film, category: .largeFiles, scope: [tree.root.home("Movies")]) == .allowed)

        let inside = try tree.write("Movies/Project.fcpbundle/Media/clip.mov")
        #expect(deletionGuard.evaluate(inside, category: .duplicates, scope: [tree.root.home("Movies")]) != .allowed)
        let library = try tree.write("Library/Application Support/App/big.db")
        #expect(deletionGuard.evaluate(library, category: .largeFiles, scope: [tree.root.home]) != .allowed)
    }

    @Test func exclusionsAndRefusalsAreRecorded() throws {
        let tree = try TempTree()
        let kept = try tree.write("Library/Caches/com.example.Keep/data.bin")
        let log = RefusalLog()
        let deletionGuard = DeletionGuard(root: tree.root, exclusions: ExclusionList([kept.deletingLastPathComponent().path]), log: log)

        #expect(deletionGuard.evaluate(kept, category: .appCaches) == .refused(.excluded))
        #expect(deletionGuard.evaluate(kept.deletingLastPathComponent(), category: .appCaches) == .refused(.excluded))
        #expect(deletionGuard.evaluate(tree.root.library("Keychains/login.keychain-db"), category: .diskMap) == .refused(.protectedLocation))
        #expect(log.entries.count == 3)
        #expect(log.entries.last?.reason == .protectedLocation)
        #expect(log.entries.first?.path == kept.path)
    }
}
