import XCTest

/// A launch while the saved gateways can't be read (a phone still locked after a restart): the app waits on its own
/// screen, "Waiting for Unlock", and that screen passes the accessibility audit in light and dark. The demo copy's own
/// switch, `-vory-demo-keychain-locked`, makes every saved-gateway read answer as a locked phone does; no gateway is
/// needed. Every issue is printed; the test fails only on one lying on the screen's own title, words or lock. Skips
/// unless the demo copy's bundle is given.
@MainActor
final class LockedLaunch01UITests: XCTestCase {
    private var app: XCUIApplication!

    private func pause(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    func testTheLockedLaunchWaitsOnAScreenThatPassesTheAudit() throws {
        guard let bundle = ProcessInfo.processInfo.environment["HERMES_E2E_BUNDLE"], bundle.hasSuffix(".demo") else {
            throw XCTSkip("HERMES_E2E_BUNDLE (the demo copy) not set")
        }
        continueAfterFailure = true
        for look in ["light", "dark"] {
            app = XCUIApplication(bundleIdentifier: bundle)
            app.launchArguments = ["-vory-demo-keychain-locked", "-companionPromptShown", "YES", "-colorSchemePreference", look]
            app.launch()
            let title = app.staticTexts["Waiting for Unlock"].firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 30), "\(look): the app didn't wait for the unlock")
            pause(1)
            let words = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Vory reads your saved gateways once'")).firstMatch
            XCTAssertTrue(words.exists, "\(look): the waiting screen's words are missing")
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "locked-launch-\(look)"; shot.lifetime = .keepAlways; add(shot)
            let screen = [title, words].filter(\.exists).map(\.frame).reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -16, dy: -60)
            var flagged: [String] = []
            try app.performAccessibilityAudit { issue in
                let el = issue.element
                let line = "\(issue.auditType) '\(issue.compactDescription)' id '\(el?.identifier ?? "")' label '\(el?.label ?? "")' frame \(el.map { "\($0.frame)" } ?? "-")"
                print("AUDIT01 \(look) \(line)")
                if let f = el?.frame, screen.intersects(f) { flagged.append(line) }
                return true
            }
            print("AUDIT01 \(look) done, \(flagged.count) on the waiting screen")
            XCTAssertTrue(flagged.isEmpty, "\(look): the audit flags the waiting screen: \(flagged)")
            app.terminate()
        }
    }
}
