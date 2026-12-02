import XCTest

/// #796: the accessibility audit (performAccessibilityAudit) on a side tab bar while its lens is held: the bar expanded,
/// every tab's name shown under its icon. A synthesized press holds the test until the finger lifts, so the audit can't
/// run during one; the Debug build's `-vory-test-bar-held` stands the bar as held on the selected tab instead.
///
/// On Chats, light and dark, in the demo. Every issue is printed; the test fails only on an issue whose element lies on
/// the bar (its tabs and its voice and compose circles), as TabBarAudit774UITests judges the bar at rest. A Dynamic Type
/// issue on a tab's title text is printed as excluded, for the same reason as there (a fixed 10 pt label, the large
/// content viewer in its place). Where the bar runs along the bottom (a phone, an iPad) there's nothing held to read, and
/// the test skips.
///
/// HERMES_E2E_BUNDLE names the demo copy to drive, as the other demo tests take it.
@MainActor
final class TabHeldAudit796UITests: XCTestCase {
    private var app: XCUIApplication!

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func pause(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    private var tabs: XCUIElementQuery { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tab.'")) }

    private var barFrames: [CGRect] {
        tabs.allElementsBoundByIndex.map(\.frame) + ["chats.voice", "chats.new"].map { any($0) }.filter(\.exists).map(\.frame)
    }

    private func audit(_ name: String) throws -> [String] {
        let bar = barFrames, tabFrames = tabs.allElementsBoundByIndex.map(\.frame)
        // The held bar's frames against the circles: down a strip they lift with the capsule, which meets neither circle.
        print("HELD796 \(name) bar controls \(bar.count); tabs \(tabFrames); voice \(any("chats.voice").frame); new \(any("chats.new").frame)")
        var flagged: [String] = []
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "held796-\(name)"; shot.lifetime = .keepAlways; add(shot)
        try app.performAccessibilityAudit { issue in
            let el = issue.element
            let line = "\(issue.auditType) '\(issue.compactDescription)' id '\(el?.identifier ?? "")' label '\(el?.label ?? "")' frame \(el.map { "\($0.frame)" } ?? "-")"
            guard let e = el, bar.contains(where: { $0.insetBy(dx: -2, dy: -2).contains(e.frame) }) else {
                print("HELD796 \(name) \(line)")
                return true
            }
            if issue.auditType == .dynamicType, e.elementType == .staticText, tabFrames.contains(where: { $0.insetBy(dx: -2, dy: -2).contains(e.frame) }) {
                print("HELD796 \(name) excluded (a tab's title text, Dynamic Type) \(line)")
            } else {
                print("HELD796 \(name) ON THE BAR \(line)")
                flagged.append(line)
            }
            return true
        }
        print("HELD796 \(name) done, \(flagged.count) on the bar")
        return flagged
    }

    func testTheSideBarHeld() throws {
        guard let bundle = ProcessInfo.processInfo.environment["HERMES_E2E_BUNDLE"], !bundle.isEmpty else { throw XCTSkip("HERMES_E2E_BUNDLE not set") }
        for look in ["light", "dark"] {
            app = XCUIApplication(bundleIdentifier: bundle)
            app.launchArguments = ["-vory-demo", "-companionPromptShown", "YES", "-launchTab", "chats", "-restore.openChat", "none",
                                   "-colorSchemePreference", look, "-vory-test-bar-held"]
            app.launch()
            let chats = any("tab.chats"), settings = any("tab.settings")
            XCTAssertTrue(chats.waitForExistence(timeout: 30), "no Chats tab")
            XCTAssertTrue(settings.waitForExistence(timeout: 5), "no Settings tab")
            pause(1.5)
            guard abs(chats.frame.midX - settings.frame.midX) < 2 else {
                app.terminate()
                throw XCTSkip("the bar runs along the bottom: nothing held to read")
            }
            let flagged = try audit("chats-\(look)")
            XCTAssertTrue(flagged.isEmpty, "audit issues on the held side bar, Chats \(look): \(flagged)")
            app.terminate()
        }
    }
}
