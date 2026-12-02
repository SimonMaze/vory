import XCTest

/// #800: down a strip on the Duo, the bar's items in order, top to bottom: New Chat (`chats.new`), Voice
/// chat (`chats.voice`), the tabs' capsule, then on the closed strip the foot slot (Chats' system search button there).
/// Readings only: no verdict here. The runner computes the verdicts from these lines in plain shell.
///
/// The demo (`-vory-demo`); the look from HERMES_E2E_LOOK; the text size from HERMES_E2E_TEXT (`xxxl`:
/// `-UIPreferredContentSizeCategoryName UICTContentSizeCategoryXXXL`, else the default); Mic off with HERMES_E2E_MIC=off
/// (`-tabBar.showVoice NO`); the held bar with HERMES_E2E_HELD=1 (`-vory-test-bar-held`, #796's, the capsule held as
/// a finger holds it, the circles lifted above its growth). The pose is whatever the simulator is in;
/// the window is printed for it.
/// Each root tab of the bar in turn (by its `tab.*` element), 1.2 s after its tap:
///   `ORDER800R <look> <text> <mic> <held> <tab> | new <frame> voice <frame> tabs <frame> searchfields <n> searchbuttons <n> <frames>`
///   (frames x,y,w,h, `none` where absent; `tabs` is the union of the `tab.*` frames; the search buttons are buttons
///   labeled Search). A still per tab, `order800-<look>-<text>-<mic>-<held>-<tab>`.
/// `ORDER800W <look> window W x H`; `ORDER800N <look> | VOID: <why>`.
/// Each line also carries `ntabs <n>` (the `tab.*` count) and `status <y>` (the status's
/// bottom on the strip's side, from `-vory-geometry-probe`'s regions readout, as DuoRailUITests reads it; the probe's
/// yellow line stands at the top left of every still). At rest, after the root tabs, the pushed page Settings > Gateways
/// (`settings.row.gateways`) is read too, as the page `settings.gateways`.
@MainActor
final class TabOrder800UITests: XCTestCase {
    private var app: XCUIApplication!

    private func pause(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
    private func byID(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func f(_ r: CGRect) -> String { String(format: "%.1f,%.1f,%.1f,%.1f", r.minX, r.minY, r.width, r.height) }
    private func f(_ e: XCUIElement) -> String { e.exists ? f(e.frame) : "none" }

    /// The bottom of the status on the strip's side, read as DuoRailUITests reads it: the
    /// regions readout of `-vory-geometry-probe` ("occl ON x.. y.. w.. h.." lines), the lowest edge of the occlusions that
    /// touch the window's top on the trailing half. "none" with no readout.
    private func statusBottom() -> String {
        let readout = byID("geometry.regions")
        guard readout.exists else { return "none" }
        let text = (readout.label.isEmpty ? (readout.value as? String) : readout.label) ?? ""
        let w = app.windows.firstMatch.frame
        var bottoms: [Double] = []
        for line in text.split(separator: "\n") where line.hasPrefix("occl ON") {
            var v: [Character: Double] = [:]
            for part in line.split(separator: " ") {
                guard let k = part.first, "xywh".contains(k), let n = Double(part.dropFirst()) else { continue }
                v[k] = n
            }
            guard let x = v["x"], let y = v["y"], let ww = v["w"], let h = v["h"], y <= 0.5, x + ww / 2 > Double(w.midX) else { continue }
            bottoms.append(y + h)
        }
        return bottoms.max().map { String(format: "%.1f", $0) } ?? "0.0"
    }

    /// One page's read: the circles, the tabs' union and their count, the search controls, and the status bottom.
    private func pageLine(_ look: String, _ text: String, _ mic: String, _ held: String, _ page: String) -> String {
        let tabs = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'tab.'")).allElementsBoundByIndex.filter(\.exists)
        let union = tabs.dropFirst().reduce(tabs.first?.frame ?? .null) { $0.union($1.frame) }
        let searchButtons = app.buttons.matching(NSPredicate(format: "label == 'Search'")).allElementsBoundByIndex.filter(\.exists)
        return "ORDER800R \(look) \(text) \(mic) \(held) \(page) | new \(f(byID("chats.new"))) voice \(f(byID("chats.voice")))"
            + " tabs \(union.isNull ? "none" : f(union)) ntabs \(tabs.count) status \(statusBottom())"
            + " searchfields \(app.searchFields.count) searchbuttons \(searchButtons.count) \(searchButtons.map { f($0.frame) }.joined(separator: " "))"
    }

    func testTheStripOrder() throws {
        let e = ProcessInfo.processInfo.environment
        guard let bundle = e["HERMES_E2E_BUNDLE"], !bundle.isEmpty else { throw XCTSkip("HERMES_E2E_BUNDLE not set") }
        let look = e["HERMES_E2E_LOOK"] == "dark" ? "dark" : "light"
        let text = e["HERMES_E2E_TEXT"] == "xxxl" ? "xxxl" : "default"
        let mic = e["HERMES_E2E_MIC"] == "off" ? "micoff" : "micon"
        let held = e["HERMES_E2E_HELD"] == "1" ? "held" : "rest"
        continueAfterFailure = true

        app = XCUIApplication(bundleIdentifier: bundle)
        var args = ["-vory-demo", "-companionPromptShown", "YES", "-launchTab", "chats", "-restore.openChat", "none", "-colorSchemePreference", look,
                    "-vory-geometry-probe"]
        if text == "xxxl" { args += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"] }
        if mic == "micoff" { args += ["-tabBar.showVoice", "NO"] }
        if held == "held" { args += ["-vory-test-bar-held"] }
        app.launchArguments = args
        app.launch()
        guard byID("tab.chats").waitForExistence(timeout: 30) else { print("ORDER800N \(look) | VOID: no Chats tab 30 s after launch"); return }
        pause(2)
        let w = app.windows.firstMatch.frame
        print(String(format: "ORDER800W %@ window %.0f x %.0f", look, w.width, w.height))
        let tabIDs = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'tab.'")).allElementsBoundByIndex
            .filter(\.exists).map(\.identifier)
        for id in tabIDs {
            let tab = byID(id)
            // Held (`-vory-test-bar-held`), the expanded bar's tabs aren't hittable to XCUITest and nothing is tapped, so
            // only their existence is asked; at rest the guard stands, since each tab is tapped.
            guard tab.exists, held == "held" || tab.isHittable else { print("ORDER800N \(look) | \(id) not hittable"); continue }
            if held == "rest" { tab.tap() }
            pause(1.2)
            print(pageLine(look, text, mic, held, id.replacingOccurrences(of: "tab.", with: "")))
            let a = XCTAttachment(screenshot: app.screenshot())
            a.name = "order800-\(look)-\(text)-\(mic)-\(held)-\(id.replacingOccurrences(of: "tab.", with: ""))"
            a.lifetime = .keepAlways
            add(a)
            if held == "held" { break }   // held, the bar stands as if held on the selected tab; one read is enough
        }
        // A pushed page, Settings > Gateways, at rest.
        if held == "rest" {
            let settings = byID("tab.settings")
            if settings.exists, settings.isHittable {
                settings.tap()
                pause(1.2)
                let gateways = byID("settings.row.gateways")
                if gateways.waitForExistence(timeout: 10) {
                    gateways.tap()
                    pause(1.5)
                    print(pageLine(look, text, mic, held, "settings.gateways"))
                    let a = XCTAttachment(screenshot: app.screenshot())
                    a.name = "order800-\(look)-\(text)-\(mic)-\(held)-settings.gateways"
                    a.lifetime = .keepAlways
                    add(a)
                } else { print("ORDER800N \(look) | settings.gateways: no Gateways row (settings.row.gateways) 10 s after the tap") }
            } else { print("ORDER800N \(look) | settings.gateways: no Settings tab to tap") }
        }
        app.terminate()
    }

    /// The held capsule's motion down a strip: the capsule held on its middle tab, a slow drag along it, held 1.5 s, then
    /// let go, for a recording of the run. The circles lift with the held capsule and come back on release.
    /// Lines: `ORDER800M <look> | before <frames> | after <frames>` (new, voice, tabs).
    func testHoldAndRelease() throws {
        let e = ProcessInfo.processInfo.environment
        guard let bundle = e["HERMES_E2E_BUNDLE"], !bundle.isEmpty else { throw XCTSkip("HERMES_E2E_BUNDLE not set") }
        let look = e["HERMES_E2E_LOOK"] == "dark" ? "dark" : "light"
        app = XCUIApplication(bundleIdentifier: bundle)
        app.launchArguments = ["-vory-demo", "-companionPromptShown", "YES", "-launchTab", "chats", "-restore.openChat", "none",
                               "-colorSchemePreference", look]
        app.launch()
        guard byID("tab.chats").waitForExistence(timeout: 30) else { print("ORDER800N \(look) | VOID: no Chats tab 30 s after launch"); return }
        pause(2)
        func frames() -> String {
            let tabs = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'tab.'")).allElementsBoundByIndex.filter(\.exists)
            let union = tabs.dropFirst().reduce(tabs.first?.frame ?? .null) { $0.union($1.frame) }
            return "new \(f(byID("chats.new"))) voice \(f(byID("chats.voice"))) tabs \(union.isNull ? "none" : f(union))"
        }
        let before = frames()
        let tabs = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'tab.'")).allElementsBoundByIndex.filter(\.exists)
        guard tabs.count >= 2 else { print("ORDER800N \(look) | VOID: fewer than two tabs"); return }
        let middle = tabs[tabs.count / 2], last = tabs[tabs.count - 1]
        let start = middle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = last.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.6, thenDragTo: end, withVelocity: XCUIGestureVelocity(rawValue: 80), thenHoldForDuration: 1.5)
        pause(1.5)
        print("ORDER800M \(look) | before \(before) | after \(frames())")
        app.terminate()
    }
}
