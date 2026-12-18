import AppKit
import AVFoundation
import CleanCore
import UserNotifications

/// Full Disk Access lets the app read the Library folders macOS protects (Mail, Safari, the Trash).
enum FullDiskAccess {
    static var isGranted: Bool {
        let probe = FileSystemRoot.real.home.appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db")
        if let handle = try? FileHandle(forReadingFrom: probe) {
            try? handle.close()
            return true
        }
        return false
    }

    static func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}

enum SystemLinks {
    static let website = URL(string: "https://ividi.dev/")!
    static let github = URL(string: "https://github.com/VidiPT89/")!
    static let privacy = URL(string: "https://github.com/VidiPT89/MacDeepClean/blob/main/PRIVACY.md")!

    static func openLoginItems() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openStorageSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.Storage") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openActivityMonitor() {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"),
                                           configuration: NSWorkspace.OpenConfiguration())
    }

    static func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

@MainActor
enum Haptics {
    static func tap() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    static func success() {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }
}

/// A short chime, synthesised on the spot, for the end of a cleanup.
@MainActor
final class SoundPlayer {
    static let shared = SoundPlayer()
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var isReady = false

    func playChime() {
        guard AppSettings.shared.soundsEnabled, !AppEnvironment.isTesting else { return }
        let sampleRate = 44_100.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sampleRate * 0.9)),
              let samples = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = buffer.frameCapacity
        // Two soft notes a fifth apart, the second a little later, both fading out.
        let notes: [(frequency: Double, start: Double)] = [(880, 0), (1318.5, 0.12)]
        for frame in 0..<Int(buffer.frameLength) {
            let time = Double(frame) / sampleRate
            var value = 0.0
            for note in notes where time >= note.start {
                let local = time - note.start
                let envelope = min(1, local / 0.01) * exp(-local * 6)
                value += sin(2 * .pi * note.frequency * local) * envelope
            }
            samples[frame] = Float(value * 0.12)
        }
        if !isReady {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            isReady = true
        }
        do {
            if !engine.isRunning { try engine.start() }
            player.scheduleBuffer(buffer, at: nil, options: .interrupts)
            player.play()
        } catch {
            // No output device: the chime is optional, so stay silent.
        }
    }
}

/// Optional local notifications. The app only suggests a scan; it never cleans on its own.
@MainActor
enum Reminders {
    private static let scanIdentifier = "dev.ividi.MacDeepClean.reminder.scan"
    private static let diskIdentifier = "dev.ividi.MacDeepClean.reminder.disk"
    private static var lastDiskAlert: Date?

    static func reschedule(_ settings: AppSettings) {
        guard !AppEnvironment.isTesting else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [scanIdentifier])
        guard settings.reminderFrequency != .off else { return }
        var when = DateComponents()
        when.hour = 11
        if settings.reminderFrequency == .weekly { when.weekday = 2 } else { when.day = 1 }
        post(identifier: scanIdentifier, title: L("Time for a quick scan?"),
             body: L("Open MacDeepClean to see how much space you can recover."), repeating: when)
    }

    /// Warns once a day at most when the disk is fuller than the limit the user chose.
    static func checkDisk(usedFraction: Double, settings: AppSettings) {
        guard !AppEnvironment.isTesting, settings.diskAlertEnabled,
              usedFraction * 100 >= Double(settings.diskAlertThreshold) else { return }
        if let last = lastDiskAlert, Date().timeIntervalSince(last) < 86_400 { return }
        lastDiskAlert = Date()
        post(identifier: diskIdentifier, title: L("Your disk is nearly full"),
             body: L("The disk is %@ full. Open MacDeepClean to see what can be removed.", Fmt.percent(usedFraction)),
             repeating: nil)
    }

    /// Asks for permission the first time, then delivers now or on the given schedule.
    nonisolated private static func post(identifier: String, title: String, body: String, repeating: DateComponents?) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            let trigger = repeating.map { UNCalendarNotificationTrigger(dateMatching: $0, repeats: true) }
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        }
    }
}

/// Passes scan progress from background tasks to the interface, which reads it a few times a second.
nonisolated final class ProgressRelay: @unchecked Sendable {
    private let lock = NSLock()
    private var value = ScanProgress()

    var latest: ScanProgress {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    func update(_ progress: ScanProgress) {
        lock.lock()
        // Tasks report out of order: keep the counters from going backwards.
        if progress.itemsFound >= value.itemsFound {
            value = progress
        } else {
            value.currentPath = progress.currentPath
        }
        lock.unlock()
    }

    func reset() {
        lock.lock(); value = ScanProgress(); lock.unlock()
    }
}
