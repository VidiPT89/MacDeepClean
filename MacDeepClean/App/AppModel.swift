import AppKit
import CleanCore
import Observation
import UniformTypeIdentifiers

/// The app's state: which Mac (real or sample) it is looking at, what each tool found, and the cleanup in progress.
@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    let settings = AppSettings.shared
    let monitor = SystemMonitor()
    let refusals = RefusalLog()
    let access = FolderAccess.shared

    private(set) var root: FileSystemRoot = .real
    private(set) var isDemo = false
    private(set) var isPreparingDemo = false
    private(set) var hasFullDiskAccess = false
    var module: AppModule = AppEnvironment.initialModule.flatMap(AppModule.init) ?? .smartScan

    // One store per tool.
    let junk = ScanStore()
    let developer = ScanStore()
    let trash = ScanStore()
    let large = ScanStore()
    let duplicates = ScanStore()
    let leftovers = ScanStore()
    let appFiles = ScanStore()
    let diskMap = DiskMapStore()
    private(set) var duplicateGroups: [DuplicateGroup] = []

    enum SmartPhase { case idle, scanning, done }
    private(set) var smartPhase: SmartPhase = .idle
    @ObservationIgnored private var smartTask: Task<Void, Never>?

    private(set) var apps: [InstalledApp] = []
    private(set) var appSizes: [String: Int64] = [:]
    private(set) var appsLoaded = false
    var selectedApp: InstalledApp?
    @ObservationIgnored private var appsTask: Task<Void, Never>?

    private(set) var startupItems: [StartupItem] = []
    private(set) var history: [HistoryEntry] = []

    var largeFolders: [URL] = []
    var duplicateFolders: [URL] = []

    /// Waiting for the user to confirm.
    var cleanRequest: CleanRequest?
    /// Running, or finished and showing its result.
    var cleanRun: CleanRun?
    var notice: String?

    private init() {}

    // MARK: Start-up

    func start() async {
        monitor.start()
        access.resume()
        refreshAccess()
        if AppEnvironment.startsInDemo {
            await enterDemo()
        } else {
            resetForRoot()
        }
        if AppEnvironment.autoScan { runCurrentModuleScan() }
        Task { [weak self] in
            // Notice when Full Disk Access is granted, and watch the disk for the optional alert.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self else { return }
                self.refreshAccess()
                Reminders.checkDisk(usedFraction: self.monitor.diskUsedFraction, settings: self.settings)
            }
        }
    }

    func refreshAccess() {
        let granted = FullDiskAccess.isGranted
        if granted != hasFullDiskAccess { hasFullDiskAccess = granted }
    }

    /// In the sandbox the app sees the home folder only once the user has handed it over.
    var needsHomeAccess: Bool { FolderAccess.isSandboxed && !isDemo && !access.has(.home) }

    func grantHomeAccess() {
        guard access.request(.home) else { return }
        refreshAccess()
        resetForRoot()
    }

    /// Switching agents off means talking to launchd, which the sandbox does not allow.
    var canToggleStartupItems: Bool { !FolderAccess.isSandboxed || isDemo }

    /// Tools that see less without Full Disk Access.
    func isLimited(_ module: AppModule) -> Bool {
        guard !isDemo, !hasFullDiskAccess else { return false }
        return [.smartScan, .systemJunk, .trash, .leftovers, .uninstaller, .diskMap].contains(module)
    }

    var exclusions: ExclusionList { settings.exclusionList }

    private var runningBundleIDs: Set<String> {
        // In demo mode one sample app is "open", to show how its cache is held back.
        if isDemo { return ["io.lumen.Player"] }
        return Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    private var storage: URL {
        isDemo ? AppEnvironment.demoBase.appendingPathComponent("Storage") : AppEnvironment.storage
    }

    private var historyStore: HistoryStore { HistoryStore(file: storage.appendingPathComponent("history.json")) }

    private var startupManager: StartupManager {
        StartupManager(root: root, storage: storage.appendingPathComponent("DisabledAgents"),
                       controller: isDemo ? InertLaunchController() : SystemLaunchController())
    }

    private func resetForRoot() {
        smartTask?.cancel()
        appsTask?.cancel()
        for store in [junk, developer, trash, large, duplicates, leftovers, appFiles] { store.reset() }
        diskMap.reset()
        duplicateGroups = []
        smartPhase = .idle
        apps = []
        appSizes = [:]
        appsLoaded = false
        selectedApp = nil
        largeFolders = LargeFilesScanner.defaultFolders(for: root)
        duplicateFolders = ["Documents", "Desktop", "Downloads"].map { root.home($0) }
        history = historyStore.load()
        startupItems = startupManager.items()
        // The list of apps on screen belongs to the Mac that was just left.
        if module == .uninstaller { loadApps(force: true) }
    }

    // MARK: Demo mode

    func enterDemo() async {
        guard !isDemo, !isPreparingDemo else { return }
        isPreparingDemo = true
        let base = AppEnvironment.demoBase
        let built = await Task.detached(priority: .userInitiated) { () -> FileSystemRoot? in
            try? FileManager.default.removeItem(at: base)
            return try? DemoFixture.create(at: base)
        }.value
        isPreparingDemo = false
        guard let built else {
            notice = L("The sample files could not be created.")
            return
        }
        root = built
        isDemo = true
        seedDemoHistory()
        resetForRoot()
    }

    func exitDemo() {
        guard isDemo else { return }
        isDemo = false
        root = .real
        resetForRoot()
        Task.detached { try? FileManager.default.removeItem(at: AppEnvironment.demoBase) }
    }

    /// Past cleanups for the sample Mac, so the history has something to show.
    private func seedDemoHistory() {
        guard !AppEnvironment.isTesting else { return }
        let calendar = Calendar.current
        let samples: [(monthsAgo: Int, megabytes: Int64, items: Int)] = [(5, 2100, 34), (4, 3400, 51), (3, 1250, 22),
                                                                         (2, 4800, 63), (1, 2900, 40)]
        let entries = samples.map { sample in
            let date = calendar.date(byAdding: .month, value: -sample.monthsAgo, to: Date()) ?? Date()
            let bytes = sample.megabytes * 1_000_000
            return HistoryEntry(date: date, bytesFreed: bytes, itemCount: sample.items, categories: [
                CategoryTotal(category: .appCaches, bytes: bytes * 5 / 10, items: sample.items / 2),
                CategoryTotal(category: .xcode, bytes: bytes * 3 / 10, items: sample.items / 4),
                CategoryTotal(category: .logs, bytes: bytes * 2 / 10, items: sample.items / 4)
            ])
        }
        try? historyStore.save(entries)
    }

    // MARK: Scans

    private func junkScanner(onlySmartCategories: Bool) -> SystemJunkScanner {
        var categories: Set<CleanCategory> = [.appCaches, .logs, .browserCaches, .mailDownloads, .oldInstallers, .deviceBackups]
        if onlySmartCategories { categories.formIntersection(settings.smartCategories) }
        return SystemJunkScanner(exclusions: exclusions, runningBundleIDs: runningBundleIDs,
                                 installerAgeDays: settings.installerAgeDays, categories: categories)
    }

    private func developerScanner(onlySmartCategories: Bool) -> DeveloperScanner {
        var categories: Set<CleanCategory> = [.xcode, .devCaches, .nodeModules]
        if onlySmartCategories { categories.formIntersection(settings.smartCategories) }
        return DeveloperScanner(exclusions: exclusions, runningBundleIDs: runningBundleIDs,
                                nodeModulesAgeDays: settings.projectAgeDays, categories: categories)
    }

    @discardableResult
    func scanJunk(smart: Bool = false) -> Task<Void, Never> {
        let (scanner, root) = (junkScanner(onlySmartCategories: smart), root)
        return junk.start { try await scanner.scan(root: root, progress: $0) }
    }

    @discardableResult
    func scanDeveloper(smart: Bool = false) -> Task<Void, Never> {
        let (scanner, root) = (developerScanner(onlySmartCategories: smart), root)
        return developer.start { try await scanner.scan(root: root, progress: $0) }
    }

    @discardableResult
    func scanTrash() -> Task<Void, Never> {
        let root = root
        return trash.start(select: { _ in true }) { try await TrashManager().scan(root: root, progress: $0) }
    }

    func scanLarge() {
        let scanner = LargeFilesScanner(folders: largeFolders, minimumSize: 50_000_000, exclusions: exclusions)
        let root = root
        large.start { try await scanner.scan(root: root, progress: $0) }
    }

    func scanDuplicates() {
        let finder = DuplicateFinder(folders: duplicateFolders, minimumSize: 4096, exclusions: exclusions)
        let root = root
        final class Box: @unchecked Sendable { var groups: [DuplicateGroup] = [] }
        let box = Box()
        let task = duplicates.start(select: { _ in false }) { progress in
            box.groups = try await finder.findGroups(root: root, progress: progress)
            return box.groups.flatMap(\.files)
        }
        Task { [weak self] in
            await task.value
            guard let self, self.duplicates.hasResults, !task.isCancelled else { return }
            self.duplicateGroups = box.groups
        }
    }

    func scanLeftovers() {
        let (scanner, root) = (LeftoversScanner(exclusions: exclusions), root)
        leftovers.start { try await scanner.scan(root: root, progress: $0) }
    }

    func scanDiskMap() {
        diskMap.scan(root.home, exclusions: exclusions)
    }

    // MARK: Smart Scan

    func runSmartScan() {
        guard smartPhase != .scanning, !needsHomeAccess else { return }
        smartPhase = .scanning
        let tasks = [scanJunk(smart: true), scanDeveloper(smart: true), scanTrash()]
        smartTask = Task { [weak self] in
            for task in tasks { await task.value }
            guard let self, !Task.isCancelled else { return }
            self.smartPhase = .done
            Haptics.success()
        }
    }

    func stopSmartScan() {
        smartTask?.cancel()
        for store in [junk, developer, trash] { store.cancel() }
        smartPhase = (junk.hasResults || developer.hasResults) ? .done : .idle
    }

    /// Never shows a full circle while something is still being measured.
    var smartFraction: Double {
        let fraction = (junk.fraction + developer.fraction + trash.fraction) / 3
        return smartPhase == .scanning ? min(fraction, 0.99) : fraction
    }
    var smartBytesFound: Int64 { junk.progress.bytesFound + developer.progress.bytesFound }
    /// Only the categories Smart Scan is set to cover, whatever else the two tools have found since.
    var smartItems: [CleanItem] { (junk.items + developer.items).filter { settings.smartCategories.contains($0.category) } }
    var smartSelected: [CleanItem] {
        (junk.selectedItems + developer.selectedItems).filter { settings.smartCategories.contains($0.category) }
    }
    var smartCurrentPath: String {
        [junk, developer, trash].first { $0.isScanning && !$0.progress.currentPath.isEmpty }?.progress.currentPath ?? ""
    }
    /// What Smart Scan found that is safe to remove.
    var recoverableBytes: Int64 { smartItems.filter { $0.safety == .safe }.reduce(0) { $0 + $1.size } }

    // MARK: Menu commands

    var isAnythingScanning: Bool {
        smartPhase == .scanning || [junk, developer, trash, large, duplicates, leftovers].contains { $0.isScanning }
            || diskMap.phase == .scanning
    }

    func runCurrentModuleScan() {
        guard !needsHomeAccess || module == .monitor || module == .history else { return }
        switch module {
        case .smartScan: runSmartScan()
        case .systemJunk: scanJunk()
        case .developer: scanDeveloper()
        case .trash: scanTrash()
        case .largeFiles: scanLarge()
        case .duplicates: scanDuplicates()
        case .diskMap: scanDiskMap()
        case .uninstaller: loadApps(force: true)
        case .leftovers: scanLeftovers()
        case .startup: refreshStartupItems()
        case .history: history = historyStore.load()
        case .monitor: monitor.sample()
        }
    }

    func stopScanning() {
        if smartPhase == .scanning { stopSmartScan() }
        for store in [junk, developer, trash, large, duplicates, leftovers] { store.cancel() }
        diskMap.cancel()
    }

    /// Asks to clean what is ticked in the tool on screen.
    func requestCleanOfCurrentSelection() {
        switch module {
        case .smartScan: requestClean(smartSelected, module: .smartScan)
        case .systemJunk: requestClean(junk.selectedItems, module: .systemJunk)
        case .developer: requestClean(developer.selectedItems, module: .developer)
        case .trash: requestClean(trash.selectedItems, module: .trash, permanent: true)
        case .largeFiles: requestClean(large.selectedItems, module: .largeFiles, scope: largeFolders)
        case .duplicates: requestClean(duplicates.selectedItems, module: .duplicates, scope: duplicateFolders,
                                       groups: duplicateGroups.map { $0.files.map(\.url) })
        case .leftovers: requestClean(leftovers.selectedItems, module: .leftovers)
        case .uninstaller: requestUninstall()
        case .diskMap, .startup, .history, .monitor: break
        }
    }

    // MARK: Apps

    func loadApps(force: Bool = false) {
        guard force || !appsLoaded else { return }
        appsTask?.cancel()
        let root = root
        appsTask = Task { [weak self] in
            let found = await Task.detached { AppInventory.installedApps(root: root) }.value
            guard let self, !Task.isCancelled else { return }
            self.apps = found
            self.appsLoaded = true
            // Sizes arrive as each bundle is measured.
            await withTaskGroup(of: (String, Int64).self) { group in
                var pending = found.makeIterator()
                func addNext() {
                    guard let app = pending.next() else { return }
                    group.addTask { (app.id, (try? DiskMeasure.size(of: app.url)) ?? 0) }
                }
                for _ in 0..<4 { addNext() }
                for await (id, size) in group {
                    if Task.isCancelled { break }
                    self.appSizes[id] = size
                    addNext()
                }
            }
        }
    }

    func select(app: InstalledApp?) {
        selectedApp = app
        appFiles.reset()
        guard let app, !app.isProtected else { return }
        let (root, exclusions) = (root, exclusions)
        appFiles.start(select: { $0.category == .application || $0.preselected }) { progress in
            let bundle = try await AppInventory.bundleItem(for: app)
            return [bundle] + (try await AppInventory.relatedItems(for: app, root: root, exclusions: exclusions, progress: progress))
        }
    }

    /// Opens a dropped app in the uninstaller.
    func openInUninstaller(_ url: URL) {
        guard let app = AppInventory.app(at: url) else { return }
        // Only an installed app can be uninstalled: one sitting in Downloads or on a disk image shares its files with the installed copy.
        guard app.isProtected || DeletionGuard(root: root, exclusions: exclusions).evaluate(app.url, category: .application).isAllowed else {
            notice = L("%@ is not in the Applications folder, so there is nothing to uninstall. To remove it, move it to the Trash in Finder.", app.name)
            return
        }
        module = .uninstaller
        if !apps.contains(where: { $0.id == app.id }) { loadApps() }
        select(app: app)
    }

    func isRunning(_ app: InstalledApp) -> Bool {
        !isDemo && !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty
    }

    func requestUninstall() {
        guard let app = selectedApp, !app.isProtected else { return }
        if isRunning(app) {
            notice = L("Quit %@ before uninstalling it.", app.name)
            return
        }
        // Moving an app out of /Applications needs that folder handed over too.
        if FolderAccess.isSandboxed, !isDemo, app.url.path.hasPrefix("/Applications/"), !access.request(.applications) { return }
        requestClean(appFiles.selectedItems, module: .uninstaller)
    }

    // MARK: Startup items

    func refreshStartupItems() {
        startupItems = startupManager.items()
    }

    func setStartupItem(_ item: StartupItem, enabled: Bool) {
        do {
            if enabled { try startupManager.enable(item) } else { try startupManager.disable(item) }
            Haptics.tap()
        } catch {
            notice = L("This item could not be changed.")
        }
        refreshStartupItems()
    }

    // MARK: Cleaning

    func requestClean(_ items: [CleanItem], module: AppModule, scope: [URL] = [], groups: [[URL]] = [], permanent: Bool = false) {
        guard !items.isEmpty, cleanRun == nil else { return }
        cleanRequest = CleanRequest(items: items, module: module, scope: scope, duplicateGroups: groups, isPermanent: permanent)
    }

    /// The user confirmed: do it. Everything goes through the engine's deletion guard.
    func confirmClean() {
        guard let request = cleanRequest else { return }
        cleanRequest = nil
        let run = CleanRun(request: request, diskTotal: monitor.diskTotal, diskUsedBefore: monitor.diskUsed)
        cleanRun = run
        let (root, exclusions, refusals) = (root, exclusions, refusals)
        let demo = isDemo
        let scannedDates = Dictionary(duplicateGroups.flatMap(\.files).compactMap { file in
            file.modified.map { (file.url.standardizedFileURL.path, $0) }
        }, uniquingKeysWith: { first, _ in first })
        let counter = ProgressRelay()
        Task { [weak self] in
            let poll = Task {
                while !Task.isCancelled {
                    run.done = counter.latest.itemsFound
                    try? await Task.sleep(for: .milliseconds(60))
                }
            }
            let report: CleanReport
            if request.isPermanent {
                report = await TrashManager().empty(request.items, root: root, log: refusals) { done, _, item in
                    counter.update(ScanProgress(currentPath: item.url.path, itemsFound: done))
                }
            } else {
                report = await Cleaner(root: root, exclusions: exclusions, log: refusals)
                    .clean(request.items, scope: request.scope, duplicateGroups: request.duplicateGroups,
                           scannedDates: scannedDates, runningBundleIDs: {
                               // Asked again now: an app may have been opened since the scan.
                               demo ? ["io.lumen.Player"] : Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
                           }) { done, _, item in
                        counter.update(ScanProgress(currentPath: item.url.path, itemsFound: done))
                    }
            }
            poll.cancel()
            // Give the sweep animation time to be seen even when there is little to remove.
            try? await Task.sleep(for: .milliseconds(900))
            guard let self else { return }
            run.done = run.total
            run.report = report
            self.finish(report, request: request)
        }
    }

    private func finish(_ report: CleanReport, request: CleanRequest) {
        let removed = Set(report.removed.map(\.id))
        for store in [junk, developer, trash, large, duplicates, leftovers, appFiles] {
            store.remove { removed.contains($0.id) }
        }
        duplicateGroups = duplicateGroups.compactMap { group in
            var group = group
            group.files.removeAll { removed.contains($0.id) }
            return group.files.count > 1 ? group : nil
        }
        duplicates.remove { item in !duplicateGroups.contains { $0.files.contains { $0.id == item.id } } }

        if report.removed.contains(where: { $0.category == .application }) {
            selectedApp = nil
            appFiles.reset()
            loadApps(force: true)
            refreshStartupItems()
        }
        if !request.isPermanent, report.removedCount > 0 {
            if let entries = try? historyStore.append(HistoryEntry(report: report)) { history = entries }
            scanTrash()
        }
        if request.module == .diskMap { diskMap.rescan(exclusions: exclusions) }
        monitor.readDisk()
        if report.removedCount > 0 {
            SoundPlayer.shared.playChime()
            Haptics.success()
        }
    }

    func dismissCleanResult() {
        cleanRun = nil
    }

    // MARK: Disk map

    /// Whether the deletion guard would let this item go. Protected places can only be shown in Finder.
    func canRemoveFromMap(_ url: URL) -> Bool {
        DeletionGuard(root: root, exclusions: exclusions).evaluate(url, category: .diskMap).isAllowed
    }

    func requestRemovalFromMap(_ node: DiskNode) {
        let item = CleanItem(url: node.url, size: node.size, category: .diskMap, safety: .personal, kind: .other,
                             group: "", isDirectory: node.isDirectory)
        requestClean([item], module: .diskMap)
    }

    func openTrash() {
        NSWorkspace.shared.open(root.trash)
    }

    // MARK: Exclusions and data

    func exclude(_ url: URL) {
        settings.addExclusion(url)
        let list = exclusions
        for store in [junk, developer, large, duplicates, leftovers, appFiles] {
            store.remove { list.protects($0.url) }
        }
    }

    // MARK: Putting back and exporting

    /// Taking things out of the Trash needs the same access as looking into it.
    var canRestore: Bool { isDemo || hasFullDiskAccess }

    func restoreProblem(_ item: TrashedItem) -> RestoreError? {
        Restorer(root: root).problem(with: item)
    }

    /// Moves items from the Trash back to where they were. Nothing that exists is ever replaced.
    func restore(_ items: [TrashedItem], from entry: HistoryEntry) {
        let restorer = Restorer(root: root)
        var entry = entry
        var failures: [RestoreError] = []
        for item in items {
            do {
                try restorer.restore(item)
                entry.markRestored(item)
            } catch {
                failures.append(error as? RestoreError ?? .failed)
            }
        }
        if failures.count < items.count {
            if let entries = try? historyStore.replace(entry) { history = entries }
            scanTrash()
            monitor.readDisk()
            Haptics.success()
        }
        if failures.count == 1, let failure = failures.first {
            notice = failure.message
        } else if failures.count > 1 {
            notice = L("%lld items could not be put back. They are still in the Trash, unless it was emptied.", failures.count)
        }
    }

    func exportHistory(_ format: HistoryExport.Format, includePaths: Bool) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "MacDeepClean-history.\(format.rawValue)"
        panel.allowedContentTypes = [format == .csv ? .commaSeparatedText : .json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try HistoryExport.data(history, format: format, includePaths: includePaths).write(to: url, options: .atomic)
        } catch {
            notice = L("The history could not be saved there.")
        }
    }

    func clearHistory() {
        try? historyStore.clear()
        history = []
    }

    /// Privacy › Erase: the history is deleted and every setting goes back to its default.
    func eraseAllData() {
        clearHistory()
        settings.reset()
        Reminders.reschedule(settings)
    }
}
