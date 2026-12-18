import AppKit
import SwiftUI

@main
struct MacDeepCleanApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel.shared
    @State private var language = LanguageManager.shared

    var body: some Scene {
        Window("MacDeepClean", id: WindowID.main) {
            RootView()
                .environment(model)
                .environment(language)
                .environment(\.locale, language.locale)
                .frame(minWidth: Tokens.Size.windowMin.width, minHeight: Tokens.Size.windowMin.height)
        }
        .defaultSize(width: Tokens.Size.windowIdeal.width, height: Tokens.Size.windowIdeal.height)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands { AppCommands(model: model, language: language) }

        Settings {
            SettingsView()
                .environment(model)
                .environment(language)
                .environment(\.locale, language.locale)
        }

        MenuBarExtra(isInserted: Binding(get: { model.settings.showMenuBarIcon && !AppEnvironment.isTesting },
                                         set: { model.settings.showMenuBarIcon = $0 })) {
            MenuBarPanel()
                .environment(model)
                .environment(language)
                .environment(\.locale, language.locale)
        } label: {
            MenuBarLabel(usedFraction: model.monitor.diskUsedFraction)
        }
        .menuBarExtraStyle(.window)
    }
}

enum WindowID {
    static let main = "main"
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var terminationSignal: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        AppSettings.shared.applyAppearance()
        Reminders.reschedule(AppSettings.shared)
        Task.detached(priority: .utility) { AppEnvironment.removeStaleTemporaryFiles() }
        // A polite request to stop still goes through the normal quit, so temporary files are removed.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        terminationSignal = source
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // With the menu bar companion on, the app keeps running there.
        !AppSettings.shared.showMenuBarIcon || AppEnvironment.isTesting
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppEnvironment.removeTemporaryFiles()
    }
}

/// Which Settings tab to show when Settings is opened from somewhere specific.
@MainActor @Observable
final class SettingsRouter {
    static let shared = SettingsRouter()
    var tab: SettingsTab = .general
}

struct AppCommands: Commands {
    let model: AppModel
    let language: LanguageManager
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openURL) private var openURL

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(L("About MacDeepClean")) {
                SettingsRouter.shared.tab = .about
                openSettings()
            }
        }
        CommandGroup(replacing: .newItem) {}

        CommandMenu(L("Scan")) {
            Button(L("Scan")) { model.runCurrentModuleScan() }
                .keyboardShortcut("r", modifiers: .command)
            Button(L("Stop")) { model.stopScanning() }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(!model.isAnythingScanning)
            Divider()
            Button(L("Clean Selection…")) { model.requestCleanOfCurrentSelection() }
                .keyboardShortcut(.delete, modifiers: .command)
        }

        CommandMenu(L("Go")) {
            ForEach(Array(AppModule.allCases.enumerated()), id: \.element) { index, module in
                if index < 9 {
                    Button(module.title) { model.module = module }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                } else {
                    Button(module.title) { model.module = module }
                }
            }
        }

        CommandGroup(replacing: .help) {
            Button(L("MacDeepClean Website")) { openURL(SystemLinks.website) }
            Button(L("MacDeepClean on GitHub")) { openURL(SystemLinks.github) }
            Button(L("Privacy Policy")) { openURL(SystemLinks.privacy) }
        }
    }
}
