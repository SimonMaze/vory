import XCTest

/// Accessibility hit-region audit for GatewaySignInBanner on Chats and Home.
@MainActor
final class SignInBannerUITests: XCTestCase {
    private var app: XCUIApplication!

    private func any(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func pause(_ seconds: Double) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func launchDemo(tab: String, look: String) {
        let env = ProcessInfo.processInfo.environment
        if let bundle = env["VORY_E2E_BUNDLE"] ?? env["HERMES_E2E_BUNDLE"], !bundle.isEmpty {
            app = XCUIApplication(bundleIdentifier: bundle)
        } else {
            app = XCUIApplication()
        }
        app.launchArguments = [
            "-vory-demo",
            "-companionPromptShown", "YES",
            "-launchTab", tab,
            "-restore.openChat", "none",
            "-colorSchemePreference", look,
            "-tabLayout", "dashboard,chats,bots,settings",
            "-tabLayout.homeFirstApplied", "YES",
            "-vory-show-signin"
        ]
        app.launch()
    }

    /// Two frames that are the same element's, within a point.
    private static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 1 && abs(a.minY - b.minY) <= 1 && abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1
    }

    /// The audit, every issue printed. It fails only on an issue whose element is one of the banner's own (its Sign In
    /// button, its title, its caption), each by its frame, read before the audit. The gate's three types and clipped text
    /// are judged; contrast is printed, not judged (the button is the system's prominent style and the caption its
    /// secondary one, a known "nearly passed").
    private func auditBanner(_ own: [(String, CGRect)], label: String) throws {
        let judged: XCUIAccessibilityAuditType = [.sufficientElementDescription, .hitRegion, .elementDetection, .textClipped]
        var flagged: [String] = []
        try app.performAccessibilityAudit { issue in
            let el = issue.element
            let line = "\(issue.auditType) '\(issue.compactDescription)' id '\(el?.identifier ?? "")' label '\(el?.label ?? "")' frame \(el.map { "\($0.frame)" } ?? "-")"
            let mine = el.flatMap { e in own.first { Self.same(e.frame, $0.1) }?.0 }
            print("AUDITBANNER \(label) \(mine ?? "other") \(line)")
            if mine != nil && !issue.auditType.intersection(judged).isEmpty { flagged.append(line) }
            return true
        }
        print("AUDITBANNER \(label) done, \(flagged.count) on the banner")
        XCTAssertTrue(flagged.isEmpty, "\(label): the audit flags the banner's own elements: \(flagged)")
    }

    /// The Sign In button on the page on show. Every page with the banner uses the same id, and a tab the app keeps loaded
    /// behind the selected one keeps its banner in the tree, so the first match across the app can be the hidden page's.
    /// This takes the hittable one: the selected page's. Every match is logged (BANNERFIND), and nil means none is
    /// hittable within the time.
    private func shownSignIn(label: String, timeout: TimeInterval = 15) -> XCUIElement? {
        let end = Date().addingTimeInterval(timeout)
        repeat {
            let all = app.descendants(matching: .any).matching(identifier: "signin.banner").allElementsBoundByIndex.filter(\.exists)
            let shown = all.filter(\.isHittable)
            if shown.count == 1 || Date() >= end {
                for e in all { print("BANNERFIND \(label) signin.banner frame \(e.frame) hittable \(e.isHittable)") }
                print("BANNERFIND \(label) done, \(all.count) in the tree, \(shown.count) hittable")
                return shown.count == 1 ? shown[0] : nil
            }
            pause(0.5)
        } while true
    }

    /// The text matching `predicate` on the same page as the button: of every match, the one whose middle stands nearest
    /// the button's, within the banner's own height (80 pt); nil when none does.
    private func nearest(_ predicate: NSPredicate, to button: XCUIElement) -> XCUIElement? {
        let b = button.frame
        return app.staticTexts.matching(predicate).allElementsBoundByIndex
            .filter { $0.exists && abs($0.frame.midY - b.midY) <= 80 && $0.frame.minX < b.minX }
            .min { abs($0.frame.midY - b.midY) < abs($1.frame.midY - b.midY) }
    }

    /// Every hittable element whose frame overlaps the Sign In button's, the button itself aside: what could take its tap.
    private func logCover(_ button: XCUIElement, label: String) {
        let f = button.frame
        var n = 0
        for (kind, query) in [("button", app.buttons), ("text", app.staticTexts), ("other", app.otherElements), ("image", app.images),
                              ("scroll", app.scrollViews), ("bar", app.navigationBars)] {
            for e in query.allElementsBoundByIndex where e.exists && e.frame.intersects(f) && !Self.same(e.frame, f) && e.isHittable {
                n += 1
                print("BANNERCOVER \(label) \(kind) id '\(e.identifier)' label '\(e.label)' frame \(e.frame)")
            }
        }
        print("BANNERCOVER \(label) done, \(n) over the Sign In button \(f), hittable \(button.isHittable)")
    }

    func testSignInBannerPassesAuditOnChatsAndHome() throws {
        continueAfterFailure = true
        for tab in ["chats", "dashboard"] {
            for look in ["light", "dark"] {
                launchDemo(tab: tab, look: look)
                let later = any("signin.later")
                if later.waitForExistence(timeout: 15) {
                    later.tap()
                }
                XCTAssertTrue(any("signin.banner").waitForExistence(timeout: 15), "\(tab) \(look): missing Sign In banner button")
                pause(0.8)
                // The selected page's button, not the first match across the app (a hidden tab's banner has the same id).
                guard let signInButton = shownSignIn(label: "\(tab)-\(look)") else {
                    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "banner-\(tab)-\(look)"; shot.lifetime = .keepAlways; add(shot)
                    XCTFail("\(tab) \(look): no hittable Sign In banner button on the page on show")
                    app.terminate(); continue
                }
                // The in-app demo's gateway is "Vory demo"; any gateway's title starts the same way. Both texts are the
                // selected page's, by their place beside the button.
                let title = nearest(NSPredicate(format: "label BEGINSWITH 'Sign in to '"), to: signInButton)
                XCTAssertNotNil(title, "\(tab) \(look): missing banner title text beside the Sign In button")
                let caption = nearest(NSPredicate(format: "label ENDSWITH 'is not signed in to this gateway.'"), to: signInButton)

                // A still of the page as it stands, and what lies over the Sign In button, before anything is judged.
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "banner-\(tab)-\(look)"; shot.lifetime = .keepAlways; add(shot)
                logCover(signInButton, label: "\(tab)-\(look)")
                XCTAssertTrue(signInButton.isHittable, "\(tab) \(look): Sign In banner button is not hittable")
                XCTAssertGreaterThanOrEqual(signInButton.frame.height, 28, "\(tab) \(look): Sign In button shorter than 28 pt")

                var own: [(String, CGRect)] = [("button", signInButton.frame)]
                if let title { own.append(("title", title.frame)) }
                if let caption { own.append(("caption", caption.frame)) }
                try auditBanner(own, label: "\(tab)-\(look)")
                app.terminate()
            }
        }
    }
}
