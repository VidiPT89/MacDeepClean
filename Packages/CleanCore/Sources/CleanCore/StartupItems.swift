import Foundation

public struct StartupItem: Identifiable, Sendable, Hashable {
    public enum Scope: String, Sendable, Codable {
        /// Belongs to the user: can be switched off and back on.
        case userAgent
        /// Installed for every user: read-only.
        case globalAgent
        /// Runs as the system: read-only.
        case globalDaemon
    }

    public var id: String { label + "|" + scope.rawValue + (isDisabled ? "|off" : "") }
    public let plist: URL
    public let label: String
    public let program: String?
    public let programExists: Bool
    public let scope: Scope
    /// The app the item belongs to, when it can be told.
    public let owner: String?
    public let isDisabled: Bool
}

/// Talks to launchd. Replaced by a recorder in tests and in demo mode.
public protocol LaunchController: Sendable {
    func unload(plist: URL)
    func load(plist: URL)
}

public struct SystemLaunchController: LaunchController {
    public init() {}

    private func launchctl(_ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }

    public func unload(plist: URL) { launchctl(["bootout", "gui/\(getuid())", plist.path]) }
    public func load(plist: URL) { launchctl(["bootstrap", "gui/\(getuid())", plist.path]) }
}

public struct InertLaunchController: LaunchController {
    public init() {}
    public func unload(plist: URL) {}
    public func load(plist: URL) {}
}

public enum StartupError: Error, Sendable {
    case notUserItem
    case nameTaken
}

/// Lists launch agents and daemons, and switches the user's own off and on again without losing them.
public struct StartupManager: Sendable {
    public let root: FileSystemRoot
    /// Where switched-off agents are kept until they are switched back on.
    public let storage: URL
    public let controller: any LaunchController

    public init(root: FileSystemRoot, storage: URL, controller: any LaunchController) {
        self.root = root
        self.storage = storage
        self.controller = controller
    }

    var userAgents: URL { root.library("LaunchAgents") }

    public func items() -> [StartupItem] {
        let sources: [(URL, StartupItem.Scope, Bool)] = [
            (userAgents, .userAgent, false),
            (storage, .userAgent, true),
            (root.systemLibrary.appendingPathComponent("LaunchAgents"), .globalAgent, false),
            (root.systemLibrary.appendingPathComponent("LaunchDaemons"), .globalDaemon, false)
        ]
        return sources.flatMap { folder, scope, disabled in
            DiskMeasure.children(of: folder).filter { $0.pathExtension == "plist" }
                .compactMap { Self.item(at: $0, scope: scope, isDisabled: disabled) }
        }
    }

    static func item(at plist: URL, scope: StartupItem.Scope, isDisabled: Bool) -> StartupItem? {
        guard let data = try? Data(contentsOf: plist),
              let content = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        let label = (content["Label"] as? String) ?? plist.deletingPathExtension().lastPathComponent
        let program = (content["Program"] as? String) ?? (content["ProgramArguments"] as? [String])?.first
        let exists = program.map { !$0.hasPrefix("/") || FileManager.default.fileExists(atPath: $0) } ?? false

        var owner: String?
        if let program, let range = program.range(of: ".app/") {
            owner = URL(fileURLWithPath: String(program[..<range.lowerBound])).lastPathComponent
        } else if let associated = (content["AssociatedBundleIdentifiers"] as? [String])?.first
                    ?? (content["AssociatedBundleIdentifiers"] as? String) {
            owner = LeftoversScanner.probableOwner(associated)
        }
        return StartupItem(plist: plist, label: label, program: program, programExists: exists, scope: scope,
                           owner: owner, isDisabled: isDisabled)
    }

    /// Stops the agent and puts its file aside. Nothing is deleted.
    @discardableResult
    public func disable(_ item: StartupItem) throws -> StartupItem {
        guard item.scope == .userAgent, !item.isDisabled,
              item.plist.deletingLastPathComponent().canonical.path == userAgents.canonical.path else {
            throw StartupError.notUserItem
        }
        let fm = FileManager.default
        try fm.createDirectory(at: storage, withIntermediateDirectories: true)
        let destination = storage.appendingPathComponent(item.plist.lastPathComponent)
        // An older switched-off copy with the same name gives way to this one. It goes to the Trash, not away.
        if fm.fileExists(atPath: destination.path) { try root.moveToTrash(destination) }
        controller.unload(plist: item.plist)
        try fm.moveItem(at: item.plist, to: destination)
        return StartupItem(plist: destination, label: item.label, program: item.program,
                           programExists: item.programExists, scope: .userAgent, owner: item.owner, isDisabled: true)
    }

    /// Puts the agent's file back where it was and starts it again.
    @discardableResult
    public func enable(_ item: StartupItem) throws -> StartupItem {
        guard item.isDisabled, item.plist.deletingLastPathComponent().canonical.path == storage.canonical.path else {
            throw StartupError.notUserItem
        }
        let fm = FileManager.default
        try fm.createDirectory(at: userAgents, withIntermediateDirectories: true)
        let destination = userAgents.appendingPathComponent(item.plist.lastPathComponent)
        if fm.fileExists(atPath: destination.path) {
            // Its app has put a new copy in place meanwhile: that one is in charge, and the old one goes to the Trash.
            try root.moveToTrash(item.plist)
        } else {
            try fm.moveItem(at: item.plist, to: destination)
            controller.load(plist: destination)
        }
        return StartupItem(plist: destination, label: item.label, program: item.program,
                           programExists: item.programExists, scope: .userAgent, owner: item.owner, isDisabled: false)
    }
}
