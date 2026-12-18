import AppKit
import CleanCore
import Observation

/// Inside the App Sandbox the app only reaches the folders the user handed it. This keeps those
/// permissions between launches. Outside the sandbox there is nothing to ask for.
@MainActor @Observable
final class FolderAccess {
    static let shared = FolderAccess()
    static let isSandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil

    enum Folder: String, CaseIterable {
        case home, applications

        var url: URL {
            switch self {
            case .home: FileSystemRoot.real.home
            case .applications: URL(fileURLWithPath: "/Applications")
            }
        }

        fileprivate var key: String { "access." + rawValue }
    }

    private(set) var granted: Set<Folder> = []
    @ObservationIgnored private var open: [Folder: URL] = [:]

    private init() {}

    func has(_ folder: Folder) -> Bool {
        !Self.isSandboxed || granted.contains(folder)
    }

    /// Picks up the permissions given in earlier launches.
    func resume() {
        guard Self.isSandboxed else { return }
        for folder in Folder.allCases where open[folder] == nil {
            guard let data = UserDefaults.standard.data(forKey: folder.key) else { continue }
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil,
                                     bookmarkDataIsStale: &stale),
                  url.standardizedFileURL.path == folder.url.path, url.startAccessingSecurityScopedResource() else {
                UserDefaults.standard.removeObject(forKey: folder.key)
                continue
            }
            if stale, let fresh = try? url.bookmarkData(options: .withSecurityScope) {
                UserDefaults.standard.set(fresh, forKey: folder.key)
            }
            open[folder] = url
            granted.insert(folder)
        }
    }

    /// Shows the system's folder panel, already on the right folder. Returns whether that folder was chosen.
    @discardableResult
    func request(_ folder: Folder) -> Bool {
        guard Self.isSandboxed else { return true }
        if granted.contains(folder) { return true }
        let panel = NSOpenPanel()
        panel.directoryURL = folder.url
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = L("Allow")
        panel.message = folder == .home
            ? L("Choose your home folder so MacDeepClean can look for what takes up space. Nothing is removed without your confirmation.")
            : L("Choose the Applications folder so MacDeepClean can move the app you picked to the Trash.")
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        guard url.standardizedFileURL.path == folder.url.path else {
            AppModel.shared.notice = folder == .home
                ? L("That is not your home folder. Choose the folder with your name, the one that holds Documents and Downloads.")
                : L("That is not the Applications folder.")
            return false
        }
        guard let data = try? url.bookmarkData(options: .withSecurityScope), url.startAccessingSecurityScopedResource() else {
            return false
        }
        UserDefaults.standard.set(data, forKey: folder.key)
        open[folder] = url
        granted.insert(folder)
        return true
    }
}
