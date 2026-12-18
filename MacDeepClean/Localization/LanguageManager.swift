import Foundation
import Observation

enum AppLanguage: String, CaseIterable, Identifiable {
    case english = "en"
    case portuguese = "pt-PT"

    var id: String { rawValue }
    var locale: Locale { Locale(identifier: rawValue) }

    /// Always written in its own language, so it can be found whatever the current one is.
    var displayName: String {
        switch self {
        case .english: "English"
        case .portuguese: "Português (PT-PT)"
        }
    }

    static var systemDefault: AppLanguage {
        Locale.preferredLanguages.first?.lowercased().hasPrefix("pt") == true ? .portuguese : .english
    }
}

/// Holds the language the user chose and applies it to the whole app at once, without a restart
/// and independently of the system language.
@MainActor @Observable
final class LanguageManager {
    static let shared = LanguageManager()
    private static let key = "language"

    var language: AppLanguage {
        didSet {
            guard language != oldValue else { return }
            bundle = Self.bundle(for: language)
            AppEnvironment.defaults.set(language.rawValue, forKey: Self.key)
            // System-provided menus and panels follow this on the next launch.
            if !AppEnvironment.isTesting {
                UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages")
            }
        }
    }

    private(set) var bundle: Bundle

    private init() {
        let stored = AppEnvironment.forcedLanguage ?? AppEnvironment.defaults.string(forKey: Self.key)
        let initial = stored.flatMap(AppLanguage.init(rawValue:)) ?? (AppEnvironment.isTesting ? .english : .systemDefault)
        language = initial
        bundle = Self.bundle(for: initial)
    }

    private static func bundle(for language: AppLanguage) -> Bundle {
        guard let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"),
              let bundle = Bundle(path: path) else { return .main }
        return bundle
    }

    var locale: Locale { language.locale }

    func text(_ key: String) -> String {
        bundle.localizedString(forKey: key, value: key, table: nil)
    }
}

/// The text for `key` in the language chosen in Settings. Views that call it are redrawn when the language changes.
@MainActor
func L(_ key: String, _ arguments: CVarArg...) -> String {
    let manager = LanguageManager.shared
    let format = manager.text(key)
    guard !arguments.isEmpty else { return format }
    return String(format: format, locale: manager.locale, arguments: arguments)
}

/// Numbers, sizes and dates written the way the chosen language expects.
@MainActor
enum Fmt {
    static var locale: Locale { LanguageManager.shared.locale }

    /// A path as people write it: the home folder becomes "~". With sample data, the temporary
    /// folder the samples live in is left out too.
    static func path(_ path: String) -> String {
        let root = AppModel.shared.root
        let home = root.home.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        if let base = root.sandboxBase?.path, path.hasPrefix(base + "/") { return String(path.dropFirst(base.count)) }
        return path
    }

    static func path(_ url: URL) -> String { path(url.path) }

    static func bytes(_ value: Int64) -> String {
        value.formatted(.byteCount(style: .file).locale(locale))
    }

    static func items(_ count: Int) -> String {
        count == 1 ? L("1 item") : L("%lld items", count)
    }

    static func files(_ count: Int) -> String {
        count == 1 ? L("1 file") : L("%lld files", count)
    }

    static func date(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
    }

    static func dateTime(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
    }

    static func month(_ date: Date) -> String {
        date.formatted(Date.FormatStyle().month(.abbreviated).year(.twoDigits).locale(locale))
    }

    static func relative(_ date: Date?) -> String {
        guard let date else { return L("Never") }
        let style = Date.RelativeFormatStyle(presentation: .named, unitsStyle: .wide, locale: locale)
        return date.formatted(style)
    }

    /// "3 days, 4 hours": how long something has been going on.
    static func duration(since date: Date) -> String {
        let formatter = DateComponentsFormatter()
        var calendar = Calendar.current
        calendar.locale = locale
        formatter.calendar = calendar
        formatter.unitsStyle = .full
        formatter.maximumUnitCount = 2
        formatter.allowedUnits = [.day, .hour, .minute]
        return formatter.string(from: max(60, Date().timeIntervalSince(date))) ?? "—"
    }

    static func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }
}
