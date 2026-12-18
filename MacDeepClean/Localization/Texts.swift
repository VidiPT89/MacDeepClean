import CleanCore
import SwiftUI

// The words for the engine's categories and levels, in the language chosen in Settings.

extension AppModule {
    /// The name in the sidebar, where there is less room.
    @MainActor var shortTitle: String {
        switch self {
        case .largeFiles: L("Large Files")
        case .monitor: L("Monitor")
        default: title
        }
    }

    @MainActor var title: String {
        switch self {
        case .smartScan: L("Smart Scan")
        case .systemJunk: L("System Junk")
        case .developer: L("Developer")
        case .trash: L("Trash")
        case .largeFiles: L("Large & Old Files")
        case .duplicates: L("Duplicates")
        case .diskMap: L("Disk Map")
        case .uninstaller: L("Uninstaller")
        case .leftovers: L("Leftovers")
        case .startup: L("Startup Items")
        case .history: L("History")
        case .monitor: L("System Monitor")
        }
    }

    @MainActor var subtitle: String {
        switch self {
        case .smartScan: L("One scan of everything that is safe to clean.")
        case .systemJunk: L("Caches, logs and other files macOS and your apps can rebuild.")
        case .developer: L("Build products, package caches and forgotten node_modules.")
        case .trash: L("What is in the Trash, on this Mac and on external drives.")
        case .largeFiles: L("Big files you may have forgotten. You choose what goes.")
        case .duplicates: L("Exact copies of the same file. One copy always stays.")
        case .diskMap: L("See what takes up space, folder by folder.")
        case .uninstaller: L("Remove an app together with the files it leaves behind.")
        case .leftovers: L("Files from apps that are no longer installed.")
        case .startup: L("What starts by itself when you log in.")
        case .history: L("Every cleanup and the space it recovered.")
        case .monitor: L("Processor, memory, disk and battery, as macOS reports them.")
        }
    }
}

extension AppModule.Section {
    @MainActor var title: String {
        switch self {
        case .cleaning: L("Cleaning")
        case .files: L("Files")
        case .apps: L("Apps")
        case .system: L("System")
        }
    }
}

extension CleanCategory {
    @MainActor var title: String {
        switch self {
        case .appCaches: L("App caches")
        case .logs: L("Logs and crash reports")
        case .browserCaches: L("Browser caches")
        case .mailDownloads: L("Mail downloads")
        case .oldInstallers: L("Old installers")
        case .deviceBackups: L("iPhone and iPad backups")
        case .xcode: L("Xcode")
        case .devCaches: L("Package manager caches")
        case .nodeModules: L("Old node_modules")
        case .largeFiles: L("Large files")
        case .duplicates: L("Duplicates")
        case .application: L("Application")
        case .appData: L("App files")
        case .leftovers: L("Leftovers")
        case .diskMap: L("Files and folders")
        case .trash: L("Trash")
        }
    }

    /// What it is, and what happens when it is removed.
    @MainActor var explanation: String {
        switch self {
        case .appCaches: L("Temporary data apps keep to open faster. They rebuild it when needed.")
        case .logs: L("Records of what apps did and of past crashes. Only useful to diagnose a problem.")
        case .browserCaches: L("Copies of pages and images. History, cookies, passwords and open tabs are not touched.")
        case .mailDownloads: L("Attachments you opened in Mail. The originals stay in your messages.")
        case .oldInstallers: L("Disk images, packages and archives sitting in Downloads for a while. Check before removing.")
        case .deviceBackups: L("Local backups made by Finder. Removing one means that device can no longer be restored from it.")
        case .xcode: L("Build products and caches Xcode recreates the next time you build.")
        case .devCaches: L("Downloaded packages kept by Homebrew, npm and others. They download again on demand.")
        case .nodeModules: L("Dependencies of projects you have not touched lately. Run the install command to get them back.")
        case .largeFiles: L("Your own files. Nothing here is selected for you.")
        case .duplicates: L("Identical copies. On APFS, cloned copies may not free space when removed.")
        case .application: L("The app itself.")
        case .appData: L("Settings, caches and support files the app created.")
        case .leftovers: L("Files whose app is no longer installed. Check each one before removing.")
        case .diskMap: L("Items you picked on the disk map.")
        case .trash: L("Emptying the Trash is permanent and cannot be undone.")
        }
    }

    var symbol: String {
        switch self {
        case .appCaches: "square.stack.3d.up.fill"
        case .logs: "doc.text.fill"
        case .browserCaches: "globe"
        case .mailDownloads: "envelope.fill"
        case .oldInstallers: "shippingbox.fill"
        case .deviceBackups: "iphone"
        case .xcode: "hammer.fill"
        case .devCaches: "cube.box.fill"
        case .nodeModules: "folder.fill.badge.gearshape"
        case .largeFiles: "doc.fill"
        case .duplicates: "square.on.square.fill"
        case .application: "app.fill"
        case .appData: "folder.fill"
        case .leftovers: "puzzlepiece.extension.fill"
        case .diskMap: "chart.pie.fill"
        case .trash: "trash.fill"
        }
    }

    var accent: Color {
        switch self {
        case .appCaches: AppModule.systemJunk.accent
        case .logs: Color(light: 0x2F7FB8, dark: 0x5BB6F0)
        case .browserCaches: Color(light: 0x2B6FE0, dark: 0x4C93FF)
        case .mailDownloads: Color(light: 0x1C8FB8, dark: 0x45C4EA)
        case .oldInstallers: Color(light: 0xB26A00, dark: 0xF6B84A)
        case .deviceBackups: Color(light: 0x7350E0, dark: 0x9C82FF)
        case .xcode: Color(light: 0x2B6FE0, dark: 0x57A0FF)
        case .devCaches: AppModule.developer.accent
        case .nodeModules: Color(light: 0x3F8F3F, dark: 0x7ED07E)
        default: module.appModule.accent
        }
    }
}

extension CleanModule {
    var appModule: AppModule {
        switch self {
        case .systemJunk: .systemJunk
        case .developer: .developer
        case .largeFiles: .largeFiles
        case .duplicates: .duplicates
        case .uninstaller: .uninstaller
        case .leftovers: .leftovers
        case .startup: .startup
        case .diskMap: .diskMap
        case .trash: .trash
        }
    }
}

extension SafetyLevel {
    @MainActor var title: String {
        switch self {
        case .safe: L("Safe")
        case .review: L("Review")
        case .personal: L("Personal")
        }
    }

    @MainActor var explanation: String {
        switch self {
        case .safe: L("Rebuilt automatically when needed.")
        case .review: L("Probably not needed, but look before removing.")
        case .personal: L("Your own file. Never selected for you.")
        }
    }

    var symbol: String {
        switch self {
        case .safe: "checkmark.shield.fill"
        case .review: "eye.fill"
        case .personal: "person.fill"
        }
    }

    var color: Color {
        switch self {
        case .safe: Tokens.Palette.safe
        case .review: Tokens.Palette.review
        case .personal: Tokens.Palette.personal
        }
    }
}

extension FileKind {
    @MainActor var title: String {
        switch self {
        case .video: L("Videos")
        case .image: L("Images")
        case .archive: L("Compressed")
        case .diskImage: L("Disk images")
        case .document: L("Documents")
        case .other: L("Other")
        }
    }

    var symbol: String {
        switch self {
        case .video: "film"
        case .image: "photo"
        case .archive: "doc.zipper"
        case .diskImage: "opticaldisc"
        case .document: "doc.richtext"
        case .other: "doc"
        }
    }
}

extension Refusal {
    @MainActor var title: String {
        switch self {
        case .protectedLocation: L("Protected location")
        case .outsideAllowedArea: L("Outside the area this tool may clean")
        case .symbolicLinkEscape: L("Link to somewhere else")
        case .excluded: L("On your exclusion list")
        case .notAnApplication: L("Not an application")
        case .protectedApplication: L("Part of macOS")
        case .lastCopy: L("Last copy kept")
        case .changedSinceScan: L("Changed since the scan")
        case .appIsRunning: L("Its app is open")
        case .containsProtectedItem: L("Holds a protected item")
        case .appNotRemoved: L("Kept with its app")
        }
    }
}

extension RestoreError {
    @MainActor var title: String {
        switch self {
        case .noLongerInTrash: L("No longer in the Trash")
        case .placeTaken: L("Its place is taken")
        case .notAllowed, .failed: L("Cannot be put back")
        }
    }

    @MainActor var message: String {
        switch self {
        case .noLongerInTrash: L("This item is no longer in the Trash, so it cannot be put back.")
        case .placeTaken: L("Something else now sits where this item used to be. Nothing was replaced; the item is still in the Trash.")
        case .notAllowed, .failed: L("This item could not be put back. It is still in the Trash.")
        }
    }
}

extension CleanItem {
    /// The name to show: for caches named after a bundle identifier, the app's name when it is installed.
    @MainActor var displayName: String {
        switch kind {
        case .appCache, .leftover, .appSupportFile:
            if category == .leftovers { return name }
            if let owner = ownerBundleID, name == owner, let appName = AppIcons.name(forBundleID: owner) { return appName }
            return name
        case .deviceBackup:
            return group
        case .nodeModules:
            return detail ?? name
        default:
            return name
        }
    }

    @MainActor var secondaryText: String? {
        switch kind {
        case .browserCache, .packageCache, .derivedData, .deviceSupport, .simulatorCache, .previewCache, .xcodeArchive:
            return group
        case .deviceBackup:
            return [detail, modified.map { L("Backed up %@", Fmt.date($0)) }].compactMap { $0 }.joined(separator: " · ")
        case .nodeModules:
            return L("Project not changed since %@", Fmt.date(modified))
        case .leftover:
            return L("Seems to belong to: %@", group)
        case .appSupportFile:
            return group
        case .trashed:
            return group.isEmpty ? nil : L("On %@", group)
        case .personalFile, .duplicate:
            return Fmt.path(url.deletingLastPathComponent())
        default:
            return nil
        }
    }
}
