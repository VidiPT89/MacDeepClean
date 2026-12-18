import AppKit
import SwiftUI

extension Color {
    /// A colour that changes with the appearance of the window it is drawn in.
    init(light: UInt32, dark: UInt32, lightAlpha: Double = 1, darkAlpha: Double = 1) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light, alpha: isDark ? darkAlpha : lightAlpha)
        })
    }

    init(hex: UInt32, alpha: Double = 1) {
        self.init(nsColor: NSColor(hex: hex, alpha: alpha))
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: Double = 1) {
        self.init(srgbRed: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, alpha: alpha)
    }
}

/// Every colour, size and timing the interface uses. Views never carry loose values.
enum Tokens {
    enum Palette {
        // Taken from the logo: deep navy, brushed silver, and the cyan-to-blue sweep of the brush.
        static let navy = Color(hex: 0x1E2934)
        static let abyss = Color(hex: 0x0B121A)
        static let silver = Color(hex: 0xC9D1DA)
        static let ice = Color(hex: 0xA2E0EB)
        static let cyan = Color(hex: 0x22C3F5)
        static let blue = Color(hex: 0x2B7DF0)
        static let violet = Color(hex: 0x8E7CF0)

        static let windowBackground = Color(light: 0xF3F6FA, dark: 0x0E151D)
        static let surface = Color(light: 0xFFFFFF, dark: 0x18222D)
        static let surfaceRaised = Color(light: 0xFFFFFF, dark: 0x1F2B38)
        static let surfaceSunken = Color(light: 0xE9EEF4, dark: 0x111922)
        static let stroke = Color(light: 0x0B121A, dark: 0xFFFFFF, lightAlpha: 0.09, darkAlpha: 0.09)
        static let strokeStrong = Color(light: 0x0B121A, dark: 0xFFFFFF, lightAlpha: 0.18, darkAlpha: 0.2)
        static let textPrimary = Color(light: 0x101923, dark: 0xF2F6FA)
        static let textSecondary = Color(light: 0x4A5868, dark: 0xA9B6C4)
        static let textTertiary = Color(light: 0x66768A, dark: 0x8696A8)
        static let onAccent = Color.white

        static let safe = Color(light: 0x0E8F6B, dark: 0x3DDBA8)
        static let review = Color(light: 0xB26A00, dark: 0xF6B84A)
        static let personal = Color(light: 0x6A4CD9, dark: 0xA996FF)
        static let danger = Color(light: 0xC9352B, dark: 0xFF6B5E)

        static let brandGradient = LinearGradient(colors: [blue, cyan, ice], startPoint: .bottomLeading, endPoint: .topTrailing)
        static let silverGradient = LinearGradient(colors: [Color(hex: 0xF4F7FA), Color(hex: 0xAEB9C6)], startPoint: .top, endPoint: .bottom)
    }

    enum Radius {
        static let small: CGFloat = 6
        static let medium: CGFloat = 10
        static let large: CGFloat = 16
        static let xLarge: CGFloat = 24
    }

    enum Spacing {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
        static let xxxl: CGFloat = 48
    }

    enum Size {
        static let windowMin = CGSize(width: 980, height: 640)
        static let windowIdeal = CGSize(width: 1180, height: 760)
        static let sidebar: CGFloat = 232
        static let sidebarIcon: CGFloat = 26
        static let headerIcon: CGFloat = 46
        static let rowIcon: CGFloat = 28
        static let orb: CGFloat = 220
        static let ringLine: CGFloat = 10
        static let checkbox: CGFloat = 16
        static let hairline: CGFloat = 1
        static let badgeHeight: CGFloat = 20
        static let gridCell: CGFloat = 150
        static let thumbnail: CGFloat = 96
        static let settings = CGSize(width: 640, height: 500)
        static let menuPanel: CGFloat = 300
        static let sheet = CGSize(width: 560, height: 520)
        static let splashLogo: CGFloat = 168
        static let sidePanel: CGFloat = 300
        static let gauge: CGFloat = 44
        static let detailMinHeight: CGFloat = 560
        // Columns of the lists.
        static let columnValue: CGFloat = 76
        static let columnSize: CGFloat = 84
        static let columnDate: CGFloat = 92
        static let columnTotal: CGFloat = 110
        static let columnLabel: CGFloat = 150
        static let columnName: CGFloat = 190
        // Widths that keep running text comfortable to read.
        static let text: CGFloat = 440
        static let wideText: CGFloat = 580
        static let searchField: CGFloat = 220
        static let panel: CGFloat = 320
        static let noteHeight: CGFloat = 110
        static let chartHeight: CGFloat = 190
        static let onboarding = CGSize(width: 680, height: 560)
        static let switchTrack = CGSize(width: 42, height: 24)
        static let scanRing: CGFloat = 120
        static let resultRing: CGFloat = 132
        static let illustrationIcon: CGFloat = 64
        static let illustration = CGSize(width: 180, height: 150)
        static let copyCell: CGFloat = 210
        static let diskGauge: CGFloat = 60
        static let monitorChart: CGFloat = 96
        static let monitorCard: CGFloat = 300
    }

    enum Shadow {
        static let cardColor = Color(light: 0x1E2934, dark: 0x000000, lightAlpha: 0.10, darkAlpha: 0.35)
        static let cardRadius: CGFloat = 14
        static let cardY: CGFloat = 6
        static let hoverRadius: CGFloat = 22
        static let hoverY: CGFloat = 10
        static let glowRadius: CGFloat = 28
    }

    enum Motion {
        static let fast = 0.18
        static let medium = 0.35
        static let slow = 0.7
        static let splash = 2.5
        static let splashFade = 0.55
        static let reducedSplash = 1.0
        static let stagger = 0.06
        static let breath = 3.6

        static let spring = Animation.spring(response: 0.45, dampingFraction: 0.78)
        static let bouncy = Animation.spring(response: 0.5, dampingFraction: 0.62)
        static let snappy = Animation.spring(response: 0.28, dampingFraction: 0.85)
        static let ease = Animation.easeInOut(duration: medium)
        static let quick = Animation.easeOut(duration: fast)
        static let fade = Animation.easeInOut(duration: fast)

        /// The animation to use, or a plain fade when the user asked for less motion.
        static func adaptive(_ animation: Animation, reduceMotion: Bool) -> Animation {
            reduceMotion ? fade : animation
        }
    }

    enum Typography {
        static let hero = Font.system(size: 54, weight: .bold, design: .rounded)
        static let bigNumber = Font.system(size: 34, weight: .bold, design: .rounded)
        static let number = Font.system(size: 20, weight: .semibold, design: .rounded)
        static let smallNumber = Font.system(size: 13, weight: .semibold, design: .rounded)
        static let title = Font.system(size: 26, weight: .bold)
        static let heading = Font.system(size: 17, weight: .semibold)
        static let body = Font.system(size: 13)
        static let bodyStrong = Font.system(size: 13, weight: .semibold)
        static let caption = Font.system(size: 11)
        static let captionStrong = Font.system(size: 11, weight: .semibold)
        static let badge = Font.system(size: 10, weight: .bold)
        static let mono = Font.system(size: 11, design: .monospaced)
        static let symbolLarge = Font.system(size: 44, weight: .semibold)
        static let splashName = Font.system(size: 40, weight: .bold)
        static let splashCredit = Font.system(size: 14, weight: .medium)
        static let splashLink = Font.system(size: 12, weight: .regular, design: .monospaced)
    }

    enum Opacity {
        static let tint = 0.14
        static let tintStrong = 0.24
        static let backgroundWash = 0.20
        static let disabled = 0.45
        static let overlay = 0.55
    }
}

/// The tools shown in the sidebar.
enum AppModule: String, CaseIterable, Identifiable, Hashable {
    case smartScan, systemJunk, developer, trash, largeFiles, duplicates, diskMap, uninstaller, leftovers, startup, history, monitor

    var id: String { rawValue }

    enum Section: CaseIterable {
        case cleaning, files, apps, system
    }

    var section: Section {
        switch self {
        case .smartScan, .systemJunk, .developer, .trash: .cleaning
        case .largeFiles, .duplicates, .diskMap: .files
        case .uninstaller, .leftovers: .apps
        case .startup, .history, .monitor: .system
        }
    }

    var symbol: String {
        switch self {
        case .smartScan: "sparkles"
        case .systemJunk: "internaldrive.fill"
        case .developer: "hammer.fill"
        case .trash: "trash.fill"
        case .largeFiles: "doc.badge.clock.fill"
        case .duplicates: "square.on.square.fill"
        case .diskMap: "chart.pie.fill"
        case .uninstaller: "xmark.app.fill"
        case .leftovers: "puzzlepiece.extension.fill"
        case .startup: "power"
        case .history: "clock.arrow.circlepath"
        case .monitor: "waveform.path.ecg"
        }
    }

    /// Each tool has its own accent, used in the sidebar, the header and the charts.
    var accent: Color {
        switch self {
        case .smartScan: Tokens.Palette.cyan
        case .systemJunk: Color(light: 0x0FA3A3, dark: 0x2ED3D3)
        case .developer: Color(light: 0xC97E00, dark: 0xF5A623)
        case .trash: Color(light: 0x5E7186, dark: 0x9FB1C4)
        case .largeFiles: Color(light: 0x2B6FE0, dark: 0x4C93FF)
        case .duplicates: Color(light: 0x7350E0, dark: 0x9C82FF)
        case .diskMap: Color(light: 0x3F5BD8, dark: 0x6D8CFF)
        case .uninstaller: Color(light: 0xE0513F, dark: 0xFF7A66)
        case .leftovers: Color(light: 0xCC3F86, dark: 0xF272B0)
        case .startup: Color(light: 0x16996B, dark: 0x3DDBA8)
        case .history: Color(light: 0x1C8FB8, dark: 0x45C4EA)
        case .monitor: Color(light: 0x7350E0, dark: 0x9C82FF)
        }
    }
}
