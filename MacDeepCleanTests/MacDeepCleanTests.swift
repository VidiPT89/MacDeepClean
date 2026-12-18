import AppKit
import XCTest
@testable import MacDeepClean

/// Hosted by the app, which starts on sample files with throwaway storage when it runs tests.
@MainActor
final class MacDeepCleanTests: XCTestCase {
    override func tearDown() async throws {
        LanguageManager.shared.language = .english
        AppSettings.shared.appearance = .system
    }

    func testTestsRunOnSampleFiles() {
        XCTAssertTrue(AppEnvironment.isTesting)
        XCTAssertTrue(AppEnvironment.startsInDemo)
        XCTAssertNotEqual(AppEnvironment.defaults, UserDefaults.standard)
    }

    func testLanguageAppliesAtOnce() {
        let manager = LanguageManager.shared
        manager.language = .portuguese
        XCTAssertEqual(L("Scan"), "Analisar")
        XCTAssertEqual(AppModule.smartScan.title, "Análise Inteligente")
        XCTAssertEqual(L("%lld items", 3), "3 itens")
        manager.language = .english
        XCTAssertEqual(L("Scan"), "Scan")
        XCTAssertEqual(AppModule.smartScan.title, "Smart Scan")
    }

    func testEveryToolAndCategoryIsNamedInBothLanguages() {
        for language in AppLanguage.allCases {
            LanguageManager.shared.language = language
            for module in AppModule.allCases {
                XCTAssertFalse(module.title.isEmpty)
                XCTAssertFalse(module.subtitle.isEmpty)
            }
        }
        LanguageManager.shared.language = .portuguese
        let portuguese = AppModule.allCases.map(\.title)
        LanguageManager.shared.language = .english
        let english = AppModule.allCases.map(\.title)
        for (index, module) in AppModule.allCases.enumerated() {
            XCTAssertNotEqual(portuguese[index], english[index], "\(module) is not translated")
        }
    }

    func testSizesFollowTheChosenLanguage() {
        LanguageManager.shared.language = .portuguese
        XCTAssertTrue(Fmt.bytes(1_500_000_000).contains("1,5"))
        LanguageManager.shared.language = .english
        XCTAssertTrue(Fmt.bytes(1_500_000_000).contains("1.5"))
    }

    func testAppearanceIsAppliedAndRemembered() {
        let settings = AppSettings.shared
        settings.appearance = .dark
        XCTAssertEqual(NSApp.appearance?.name, .darkAqua)
        XCTAssertEqual(AppEnvironment.defaults.string(forKey: "appearance"), "dark")
        settings.appearance = .light
        XCTAssertEqual(NSApp.appearance?.name, .aqua)
        settings.appearance = .system
        XCTAssertNil(NSApp.appearance)
    }

    func testCreditsAreExact() {
        XCTAssertEqual(SplashView.author, "Developed by David Arsénio Martins")
        XCTAssertEqual(SplashView.website, "https://ividi.dev/")
        XCTAssertEqual(SplashView.github, "https://github.com/VidiPT89/")
    }

    func testPathsAreShownFromTheHomeFolder() {
        let home = AppModel.shared.root.home
        XCTAssertEqual(Fmt.path(home), "~")
        XCTAssertEqual(Fmt.path(home.appendingPathComponent("Downloads/file.zip")), "~/Downloads/file.zip")
    }
}
