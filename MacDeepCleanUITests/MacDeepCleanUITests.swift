import XCTest

/// Every test runs with `-uiTesting`: sample files in a temporary folder, empty storage,
/// English, and no opening presentation. Nothing on the real disk is read or removed.
@MainActor
final class MacDeepCleanUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
    }

    override func tearDown() async throws {
        app.terminate()
    }

    // MARK: Helpers

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @discardableResult
    private func waitFor(_ identifier: String, timeout: TimeInterval = 60, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let found = element(identifier)
        if !found.waitForExistence(timeout: timeout) {
            // Say what was on screen instead, which is what one needs to know to fix it.
            let texts = app.staticTexts.allElementsBoundByIndex.prefix(40).map { ($0.value as? String) ?? $0.label }
            XCTFail("\(identifier) did not appear. On screen: \(texts.joined(separator: " | "))", file: file, line: line)
        }
        return found
    }

    /// Clicks `identifier` and checks that it had the expected effect; a click that lands while
    /// the interface is still moving is repeated.
    private func click(_ identifier: String, until what: String, file: StaticString = #filePath, line: UInt = #line,
                       _ condition: () -> Bool) {
        for _ in 0..<4 {
            waitFor(identifier, timeout: 30, file: file, line: line).click()
            let deadline = Date().addingTimeInterval(4)
            while Date() < deadline {
                if condition() { return }
                RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            }
        }
        XCTFail("Clicking \(identifier) never got to: \(what)", file: file, line: line)
    }

    private func open(_ module: String, titled title: String) {
        click("sidebar.\(module)", until: "\(title) is open") { text(of: "moduleTitle") == title }
    }

    private func text(of identifier: String) -> String {
        let found = waitFor(identifier)
        return (found.value as? String).flatMap { $0.isEmpty ? nil : $0 } ?? found.label
    }

    /// Waits until `condition` holds, looking again a few times a second.
    private func waitUntil(timeout: TimeInterval = 20, _ what: String, file: StaticString = #filePath, line: UInt = #line,
                           _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        XCTFail("Timed out waiting until \(what)", file: file, line: line)
    }

    private func runSmartScan() {
        click("scanOrb", until: "the scan starts") { !element("scanOrb").exists }
        waitFor("recoverableBytes", timeout: 120)
    }

    /// Confirms the list that is on screen and waits for the result.
    private func confirmAndFinish() {
        waitFor("confirmList", timeout: 10)
        XCTAssertFalse(text(of: "confirmTotal").isEmpty)
        waitFor("confirmClean").click()
        waitFor("cleanedBytes", timeout: 120)
        waitFor("cleanDone", timeout: 30).click()
    }

    // MARK: Scenarios

    func testSmartScanCleansAndRecordsHistory() {
        app.launch()
        XCTAssertTrue(waitFor("demoBadge", timeout: 20).exists)
        runSmartScan()

        waitFor("cleanButton").click()
        waitFor("confirmList", timeout: 10)
        waitFor("confirmClean").click()
        waitFor("cleanedBytes", timeout: 120)
        // Items go to the Trash first, so the result offers to open it.
        XCTAssertTrue(waitFor("openTrash", timeout: 30).exists)
        waitFor("cleanDone").click()

        open("history", titled: "History")
        XCTAssertTrue(waitFor("historyEntry", timeout: 20).exists)
        XCTAssertFalse(text(of: "historyTotal").isEmpty)

        // What went to the Trash can be put back; with everything back, the cleanup leaves the history.
        click("historyEntry", until: "the cleanup shows its items") { element("putAllBack").exists }
        XCTAssertTrue(element("putBack").exists)
        click("putAllBack", until: "everything is back in place") { element("emptyStateAction").exists }
    }

    func testSystemMonitorShowsLiveReadings() {
        app.launch()
        open("monitor", titled: "System Monitor")
        XCTAssertTrue(app.staticTexts["This Mac"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Open Activity Monitor"].exists)
    }

    func testReviewDetailsAndUntickAnItem() {
        app.launch()
        runSmartScan()
        waitFor("reviewDetails").click()
        waitFor("itemList", timeout: 20)

        let before = text(of: "selectedBytes")
        click("check.com.tessera.Maps", until: "the selected total changes") { text(of: "selectedBytes") != before }
    }

    func testDuplicatesKeepOneCopy() {
        app.launch()
        open("duplicates", titled: "Duplicates")
        click("emptyStateAction", until: "the scan starts") { !element("emptyStateAction").exists }
        XCTAssertTrue(waitFor("groupCount", timeout: 120).exists)
        XCTAssertTrue(element("duplicateGroup").exists)

        // Nothing is ticked for you: these are personal files.
        XCTAssertFalse(element("cleanButton").isEnabled)
        click("duplicateCheck", until: "one copy is ticked") { element("cleanButton").isEnabled }
        element("cleanButton").click()
        confirmAndFinish()
    }

    func testUninstallAnApp() {
        app.launch()
        open("uninstaller", titled: "Uninstaller")
        click("app.Sketchboard", until: "the app is selected") { element("selectedAppName").exists }
        waitFor("cleanButton", timeout: 60).click()
        confirmAndFinish()
        // The app is gone from the list once it is in the Trash.
        waitUntil("the app leaves the list") { !element("app.Sketchboard").exists }
    }

    func testLanguageAndAppearanceInSettings() {
        app.launch()
        waitFor("sidebar.smartScan", timeout: 20)
        app.typeKey(",", modifierFlags: .command)

        let language = waitFor("languagePicker", timeout: 20)
        language.radioButtons["Português (PT-PT)"].click()
        // The main window changes at once, without a restart.
        XCTAssertTrue(app.staticTexts["Análise Inteligente"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Idioma"].waitForExistence(timeout: 10))

        let appearance = waitFor("appearancePicker")
        appearance.radioButtons["Claro"].click()
        appearance.radioButtons["Escuro"].click()
        appearance.radioButtons["Sistema"].click()

        element("languagePicker").radioButtons["English"].click()
        XCTAssertTrue(app.staticTexts["Smart Scan"].waitForExistence(timeout: 10))
    }

    func testExcludedItemLeavesTheList() {
        app.launch()
        open("systemJunk", titled: "System Junk")
        click("emptyStateAction", until: "the scan starts") { !element("emptyStateAction").exists }
        let row = waitFor("row.com.tessera.Maps", timeout: 120)
        let exclude = app.menuItems["Add to Exclusions"]
        for _ in 0..<4 where !exclude.exists {
            row.rightClick()
            _ = exclude.waitForExistence(timeout: 4)
        }
        exclude.click()
        waitUntil("the excluded item leaves the list") { !element("row.com.tessera.Maps").exists }

        app.typeKey(",", modifierFlags: .command)
        app.toolbars.buttons["Exclusions"].click()
        XCTAssertTrue(waitFor("exclusionRow", timeout: 20).exists)
    }

    func testOpeningPresentationShowsTheCredits() {
        app.launchArguments = ["-uiTesting", "-showSplash", "-holdSplash"]
        app.launch()
        XCTAssertEqual(text(of: "splashAuthor"), "Developed by David Arsénio Martins")
        XCTAssertEqual(text(of: "splashWebsite"), "https://ividi.dev/")
        XCTAssertEqual(text(of: "splashGitHub"), "https://github.com/VidiPT89/")
        // A click skips it and gives way to the app.
        click("splash", until: "the app is shown") { !element("splashAuthor").exists && element("scanOrb").isHittable }
    }
}
