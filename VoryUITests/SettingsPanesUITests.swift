import XCTest

/// Every Settings row one level down, on the in-app demo: each pane opened from its row, a still of it, its name logged
/// ("PANE <row> <title>"), and Back. A row the demo doesn't list (the Board without its plugin) is logged as absent. Taps
/// and drags only. Skips unless the demo's bundle is given.
@MainActor
final class SettingsPanesUITests: XCTestCase {
    private var app: XCUIApplication!

    /// Settings' rows, in the order the page lists them.
    private let rows = ["profile", "projects", "plugins", "model", "config", "env", "tools", "skills", "mcp", "approvals", "cron",
                        "kanban", "sessions", "channels", "system", "status", "notifications", "security", "icloud", "bots",
                        "appearance", "home", "summaries", "voice", "siri", "companion", "troubleshooting", "about"]

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func pause(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    /// One drag along the window's middle, held at its end so the list doesn't fling.
    private func drag(up: Bool) {
        let w = app.windows.firstMatch
        let (from, to) = up ? (0.75, 0.3) : (0.3, 0.75)
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
            .press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)), withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    /// Back to Settings' root: the bar's Back on the phone, the system's elsewhere; then the list's top.
    private func back() {
        if any("page.back").exists { any("page.back").tap() }
        else if app.navigationBars.buttons.firstMatch.exists { app.navigationBars.buttons.element(boundBy: 0).tap() }
        pause(1.5)
        toTop()
    }

    /// Up Settings' list to its top, by drags only: nothing tapped.
    private func toTop() {
        for _ in 0..<12 where !(any("settings.row.profile").exists && any("settings.row.profile").isHittable) { drag(up: false); pause(0.3) }
    }

    func testEverySettingsPaneOneLevelDown() throws {
        guard let bundle = ProcessInfo.processInfo.environment["HERMES_E2E_BUNDLE"], !bundle.isEmpty else { throw XCTSkip("HERMES_E2E_BUNDLE not set") }
        continueAfterFailure = true
        app = XCUIApplication(bundleIdentifier: bundle)
        app.launchArguments = ["-vory-demo", "-companionPromptShown", "YES", "-launchTab", "settings", "-restore.openChat", "none",
                               "-colorSchemePreference", "light"]
        app.launch()
        XCTAssertTrue(any("settings.row.profile").waitForExistence(timeout: 30), "no Settings rows")
        let limit = app.windows.firstMatch.frame.maxY - 150
        var opened = 0
        for id in rows {
            let row = any("settings.row.\(id)")
            // Down the list until the row is clear of the tab bar, or the list ends without it.
            for _ in 0..<14 where !(row.exists && row.isHittable && row.frame.maxY < limit) { drag(up: true); pause(0.4) }
            guard row.exists && row.isHittable else {
                // Still on Settings' root: back to the list's top, with no tap.
                print("PANE \(id) absent")
                toTop()
                continue
            }
            let title = row.label
            row.tap(); pause(2)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "pane-\(id)"; shot.lifetime = .keepAlways; add(shot)
            print("PANE \(id) \(title)")
            opened += 1
            back()
        }
        print("PANE done, \(opened) of \(rows.count) opened")
        XCTAssertGreaterThan(opened, 20, "fewer panes opened than Settings lists")
    }
}
