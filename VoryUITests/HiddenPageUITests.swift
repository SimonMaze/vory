import XCTest

/// #792: the tabs the app keeps loaded behind the selected one leave the accessibility tree. On Home, with Chats, Bots and
/// Settings visited first (their stacks, banners and search fields mounted behind it), nothing only another tab's page
/// draws is left in the tree: each is logged with its frame and whether it can be hit, then one HIDDENPAGE line with the
/// count, which must be 0. Chats comes back whole when selected again. Each tab passes the audit with the others mounted
/// behind it, in light and dark. The DEBUG strip finder (`-vory-strip-finder`) reads only the shown page's strip.
@MainActor
final class HiddenPageUITests: XCTestCase {
    private var app: XCUIApplication!

    private func pause(_ seconds: Double) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func any(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func launch(_ arguments: [String]) {
        let env = ProcessInfo.processInfo.environment
        if let bundle = env["VORY_E2E_BUNDLE"] ?? env["HERMES_E2E_BUNDLE"], !bundle.isEmpty {
            app = XCUIApplication(bundleIdentifier: bundle)
        } else {
            app = XCUIApplication()
        }
        app.launchArguments = arguments
        app.launch()
    }

    private static func base(_ look: String) -> [String] {
        ["-vory-demo", "-companionPromptShown", "YES", "-launchTab", "chats", "-restore.openChat", "none",
         "-colorSchemePreference", look, "-tabLayout", "dashboard,chats,bots,settings", "-tabLayout.homeFirstApplied", "YES"]
    }

    /// Ids only another tab's page draws (Chats, Bots or Settings), never Home or the shared tab bar. The bar's own
    /// buttons are left out, since every tab has them: chats.new, and chats.voice, which is the bar's mic as well.
    private static let otherTabIDs = ["chats.view", "chats.filters", "chats.sort", "chats.compose", "chats.profile",
                                      "chats.noChat", "bots.newBot", "settings.row.profile", "settings.row.about"]

    /// Labels VoiceOver would speak only on Chats, Bots or Settings.
    private static let otherTabSpoken = ["Search chats", "Search bots", "Search settings", "No chat selected",
                                         "API Keys & Environment"]

    private func visit(_ tabs: [String]) {
        for id in tabs {
            let tab = app.buttons.matching(identifier: "tab.\(id)").firstMatch
            if tab.waitForExistence(timeout: 5), tab.isHittable { tab.tap(); pause(1) }
        }
    }

    func testHomeCountsAnotherTabsElements() throws {
        launch(Self.base("light") + ["-vory-show-signin", "-vory-ax-oracle"])
        let later = any("signin.later")
        if later.waitForExistence(timeout: 15) { later.tap() }
        let chatsUp = any("signin.banner").waitForExistence(timeout: 15) || any("chats.view").waitForExistence(timeout: 5)
        print("HIDDENPAGE chats page up: \(chatsUp)")
        XCTAssertTrue(chatsUp, "Chats didn't load before the tabs were switched")
        // Bots and Settings too, so their stacks and search fields stand mounted behind Home.
        visit(["bots", "settings"])
        let home = app.buttons.matching(identifier: "tab.dashboard").firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 10) && home.isHittable, "no Home tab to switch to")
        home.tap()
        pause(2)

        var n = 0
        var homesOwn = false
        // The sign-in banner: Home has its own, so only the ones that can't be hit are counted.
        for e in app.descendants(matching: .any).matching(identifier: "signin.banner").allElementsBoundByIndex where e.exists {
            let hit = e.isHittable
            print("HIDDENPAGE home signin.banner frame \(e.frame) hittable \(hit)\(hit ? " (Home's own)" : "")")
            if hit { homesOwn = true } else { n += 1 }
        }
        for id in Self.otherTabIDs {
            for e in app.descendants(matching: .any).matching(identifier: id).allElementsBoundByIndex where e.exists {
                n += 1
                print("HIDDENPAGE home \(id) frame \(e.frame) hittable \(e.isHittable)")
            }
        }
        // Home has no search field and no strip Search: any found is a hidden tab's.
        for f in app.searchFields.allElementsBoundByIndex where f.exists {
            n += 1
            print("HIDDENPAGE home searchField '\(f.label)' frame \(f.frame) hittable \(f.isHittable)")
        }
        for b in app.buttons.matching(NSPredicate(format: "label == 'Search'")).allElementsBoundByIndex where b.exists {
            n += 1
            print("HIDDENPAGE home Search button frame \(b.frame) hittable \(b.isHittable)")
        }
        print("HIDDENPAGE \(n) (on Home: elements only another tab's page draws, left in the tree)")

        // VoiceOver's walk (the oracle skips views at opacity 0, so this one guards, it isn't the count).
        let oracle = any("debug.voiceover")
        XCTAssertTrue(oracle.waitForExistence(timeout: 5), "no VoiceOver oracle readout")
        let stops = ((oracle.value as? String) ?? "").split(separator: "\n").map(String.init)
        let spoken = stops.filter { stop in
            let label = String(stop.prefix { $0 != "|" })
            return Self.otherTabSpoken.contains { label.contains($0) }
        }
        for s in spoken { print("HIDDENPAGE home spoken from another tab: \(s)") }
        print("HIDDENPAGE oracle \(stops.count) stops, \(spoken.count) from another tab")

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "hiddenpage-home"; shot.lifetime = .keepAlways; add(shot)
        XCTAssertTrue(homesOwn, "Home's own sign-in banner isn't in the tree")
        XCTAssertEqual(n, 0, "on Home, \(n) elements only another tab's page draws are left in the tree")
        XCTAssertTrue(spoken.isEmpty, "on Home, VoiceOver's walk reaches another tab: \(spoken)")

        // Chats again: its own banner and controls come back, and Home's leave.
        let chats = app.buttons.matching(identifier: "tab.chats").firstMatch
        XCTAssertTrue(chats.exists && chats.isHittable, "no Chats tab to go back to")
        chats.tap()
        pause(1.5)
        let banners = app.descendants(matching: .any).matching(identifier: "signin.banner").allElementsBoundByIndex.filter(\.exists)
        let hitBanners = banners.filter(\.isHittable).count
        print("HIDDENPAGE chats signin.banner \(banners.count) in the tree, \(hitBanners) hittable")
        XCTAssertEqual(hitBanners, 1, "Chats' sign-in banner didn't come back")
        XCTAssertEqual(banners.count - hitBanners, 0, "on Chats, \(banners.count - hitBanners) banners that can't be hit stay in the tree")
        XCTAssertTrue(any("chats.view").exists || any("chats.filters").exists || app.searchFields.firstMatch.exists
                      || app.buttons.matching(NSPredicate(format: "label == 'Search'")).firstMatch.exists,
                      "Chats' controls didn't come back")
        app.terminate()
    }

    func testEachTabPassesTheAuditWithTheOthersMounted() throws {
        let tabs: [(tab: String, own: Set<String>)] = [
            ("dashboard", []),
            ("chats", ["chats.view", "chats.filters", "chats.sort", "chats.compose", "chats.profile", "chats.noChat"]),
            ("bots", ["bots.newBot"]),
            ("settings", ["settings.row.profile", "settings.row.about"])
        ]
        let allOwn = tabs.reduce(into: Set<String>()) { $0.formUnion($1.own) }
        let judged: XCUIAccessibilityAuditType = [.sufficientElementDescription, .hitRegion, .elementDetection, .textClipped]
        for look in ["light", "dark"] {
            launch(Self.base(look))
            XCTAssertTrue(any("tab.chats").waitForExistence(timeout: 30), "no Chats tab (\(look))")
            pause(1.5)
            visit(tabs.map(\.tab))
            for entry in tabs {
                let button = app.buttons.matching(identifier: "tab.\(entry.tab)").firstMatch
                XCTAssertTrue(button.exists && button.isHittable, "tab.\(entry.tab) can't be hit (\(look))")
                button.tap()
                pause(1.5)
                let others = allOwn.subtracting(entry.own)
                // The bars' own elements, by id: the tab bar's buttons, its two circles and the morph bar, with every
                // element inside each, keyed by type, id, label and frame (as ModelConfirmationUITests keys an alert's
                // own). Not by frame containment: on the closed strip the bars' frames take in the page's own text.
                var barRoots = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tab.'")).allElementsBoundByIndex
                barRoots += ["chats.voice", "chats.new", "morph.bar"].map { any($0) }.filter(\.exists)
                func key(_ x: XCUIElement) -> String { "\(x.elementType.rawValue)|\(x.identifier)|\(x.label)|\(x.frame)" }
                let bars = Set(barRoots.flatMap { [$0] + $0.descendants(matching: .any).allElementsBoundByIndex }.map(key))
                // The open Duo on its side times out on Settings' full audit (#801): the judged types and two more
                // (iOS has no parent-child audit; that one is the Mac's).
                let w = app.windows.firstMatch.frame
                let types: XCUIAccessibilityAuditType = entry.tab == "settings" && w.width > 800 && w.height < 750
                    ? judged.union([.contrast, .trait]) : .all
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "hiddenpage-audit-\(look)-\(entry.tab)"; shot.lifetime = .keepAlways; add(shot)
                var flagged: [String] = []
                try app.performAccessibilityAudit(for: types) { issue in
                    let el = issue.element
                    let id = el?.identifier ?? ""
                    let line = "\(issue.auditType) '\(issue.compactDescription)' id '\(id)' label '\(el?.label ?? "")' frame \(el.map { "\($0.frame)" } ?? "-")"
                    print("AUDIT792 \(look) \(entry.tab) \(line)")
                    if !id.isEmpty, others.contains(id) {
                        flagged.append("another tab's element: \(line)")
                    } else if let e = el, !issue.auditType.intersection(judged).isEmpty, bars.contains(key(e)) {
                        flagged.append("bar: \(line)")
                    }
                    return true
                }
                XCTAssertTrue(flagged.isEmpty, "the audit flags \(entry.tab) (\(look)): \(flagged)")
            }
            app.terminate()
        }
    }

    func testTheStripFinderReadsTheShownTabOnly() throws {
        launch(Self.base("light") + ["-vory-geometry-probe", "-vory-strip-finder"])
        XCTAssertTrue(any("tab.chats").waitForExistence(timeout: 30), "no Chats tab")
        let probe = any("geometry.window")
        let finder = any("debug.stripitems")
        XCTAssertTrue(probe.waitForExistence(timeout: 10), "no geometry readout")
        XCTAssertTrue(finder.waitForExistence(timeout: 10), "no debug.stripitems readout")
        pause(1.5)
        let g = probe.label.isEmpty ? ((probe.value as? String) ?? "") : probe.label
        let side = g.contains("bar trailing") || g.contains("bar leading")
        let closed = side && app.windows.firstMatch.frame.width < 550
        let onChats = (finder.value as? String) ?? ""
        print("STRIPFINDER chats (\(g)): \(onChats.replacingOccurrences(of: "\n", with: " / "))")
        if closed {
            XCTAssertTrue(onChats.contains("Search|"), "on the closed strip Chats' Search isn't read: \(onChats)")
        } else if !side {
            XCTAssertEqual(onChats, "none", "no side strip, yet the finder reads \(onChats)")
        }
        let home = app.buttons.matching(identifier: "tab.dashboard").firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 10) && home.isHittable, "no Home tab")
        home.tap()
        pause(1.5)
        let onHome = (finder.value as? String) ?? ""
        print("STRIPFINDER home: \(onHome.replacingOccurrences(of: "\n", with: " / "))")
        XCTAssertEqual(onHome, "none", "Home has no system strip controls; the hidden Chats' Search is still read: \(onHome)")
        app.terminate()
    }
}
