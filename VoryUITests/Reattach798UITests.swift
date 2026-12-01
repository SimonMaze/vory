import XCTest

/// #798: the message bar with the keyboard up while the chat's "Reconnecting..." line shows (#641: the mock's ready-held
/// fault). The bar must sit whole above the keyboard, its lower row (+ and the model chip) included, as it does with no
/// line. Found on the open iPhone Duo held upright; run as well on the closed Duo and on a phone, where it checks the bar's
/// place with the line showing (#777) and whether the line's glass draws a cut in the lower row.
///
/// Three readings, keyboard up each time: with no line; the line coming while the keyboard is up; the keyboard coming
/// while the line is up. Each prints (R798) the dock's, the field's, the lower row's and the keyboard's frames, the dock's
/// rest terms (`-vory-dock-rest`), and the fold across the window as the app reads it (`-vory-geometry-probe`), and asserts
/// the dock's bottom at or above the keyboard's top. "R798 HOLD <time> <name>" lines mark the stills the runner takes
/// from its recording: a cut drawn by the glass would leave the frames whole, and only a still shows it.
///
/// Skips unless HERMES_E2E_URL / HERMES_E2E_TOKEN are set (the mock) and the window is taller than wide (the closed Duo, a
/// phone, or the open Duo upright); the window line names which. HERMES_E2E_BUNDLE picks the copy;
/// HERMES_E2E_APPEARANCE is light (the default) or dark.
/// R798_ORIENT (portrait, portraitUpsideDown, landscapeLeft or landscapeRight) turns the device for the run and back to
/// portrait after it; unset, the device is left as it is. R798_PROBE=off launches without the geometry probe, whose
/// on-screen readout stands over the Reconnecting line in the stills: for a shape with no fold to read (the closed Duo,
/// a phone).
@MainActor
final class Reattach798UITests: XCTestCase {
    private var app: XCUIApplication!
    private var base = ""

    private func pause(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
    private func log(_ s: String) { print(String(format: "R798 %.3f %@", Date().timeIntervalSince1970, s)) }
    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func f(_ r: CGRect) -> String { String(format: "(%.1f,%.1f,%.1f,%.1f)", r.minX, r.minY, r.width, r.height) }

    /// Marks a still for the runner and holds the screen long enough for it.
    private func hold(_ name: String) {
        print(String(format: "R798 HOLD %.3f %@", Date().timeIntervalSince1970, name))
        pause(2.5)
    }

    /// The mock's fault switch (`/mock/fault?mode=...`), as Fold669UITests' own.
    private func fault(_ mode: String, count: Int? = nil) {
        var s = base + "/mock/fault?mode=" + mode
        if let count { s += "&count=\(count)" }
        guard let u = URL(string: s) else { return }
        let done = expectation(description: "fault \(mode)")
        URLSession.shared.dataTask(with: u) { data, _, _ in
            print("MOCK-FAULT \(data.map { String(decoding: $0, as: UTF8.self) } ?? "no answer")")
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 10)
        log("fault \(mode)\(count.map { " \($0)" } ?? "")")
    }

    private var keyboardUp: Bool { app.keyboards.count > 0 }
    private func waitKeyboard(_ up: Bool, _ s: Double) -> Bool {
        let end = Date().addingTimeInterval(s)
        while Date() < end { if keyboardUp == up { return true }; pause(0.1) }
        return keyboardUp == up
    }

    /// The bar focused: the pill (or the field) tapped, the keyboard waited for.
    private func keyboardOn(_ what: String) throws {
        let pill = any("composer.pill")
        if pill.exists { pill.tap() } else { app.textViews["composer.text"].firstMatch.tap() }
        guard waitKeyboard(true, 5) else {
            log("VOID \(what): no software keyboard (a hardware keyboard attached?)")
            throw XCTSkip("no software keyboard")
        }
        pause(1.5)
    }

    /// The thread's band above the dock, as Keyboard777UITests reads it: from this far below the window's top, clear of the
    /// top bar's row on a phone and on the Duo. Not from the header element's frame: on the closed Duo it takes in the
    /// strip's Back and More, down past the dock's top with the keyboard up.
    private let bandTop: CGFloat = 140

    /// The keyboard put away by Keyboard777UITests' slow swipe down over the thread, from the band to the window's foot,
    /// through the keyboard (the thread dismisses it interactively). Not a tap: a tap in the thread can land on a message's
    /// attachment and open it over the chat (an image's viewer, with Done), which hides the composer from the next step.
    private func keyboardOff() throws {
        let dock = any("chat.dock").frame, win = app.windows.firstMatch.frame
        let from = CGPoint(x: win.midX, y: max(win.minY + bandTop, dock.minY - 120)), to = CGPoint(x: win.midX, y: win.maxY - 12)
        log("keyboard off: a swipe from (\(Int(from.x)),\(Int(from.y))) to (\(Int(to.x)),\(Int(to.y)))")
        let origin = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: from.x - win.minX, dy: from.y - win.minY))
            .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: to.x - win.minX, dy: to.y - win.minY)),
                   withVelocity: .slow, thenHoldForDuration: 0.2)
        let down = waitKeyboard(false, 5)
        pause(1.5)
        let done = app.buttons["Done"].firstMatch
        if done.exists && done.isHittable {
            log("VOID keyboard off: something opened over the chat (a Done button at \(f(done.frame)))")
            throw XCTSkip("the keyboard-off swipe opened something over the chat")
        }
        guard down else {
            log("VOID keyboard off: the keyboard is still up after the swipe")
            throw XCTSkip("the keyboard didn't go down")
        }
    }

    /// One reading, keyboard up: everything printed; the dock's bottom against the keyboard's top asserted.
    private func read(_ name: String, fold: CGRect?) {
        let dock = any("chat.dock").frame
        let field = app.textViews["composer.text"].firstMatch
        let lower = ["composer.attach", "composer.modelChip"].map(any).filter { $0.exists && $0.frame.height > 0 }.map(\.frame)
        let kb = app.keyboards.firstMatch
        let kbf = keyboardUp && kb.exists ? kb.frame : .null
        let row = any("chat.reattach")
        let rest = any("debug.dockrest")
        log("\(name) dock \(f(dock)) field \(field.exists ? f(field.frame) : "-") lower \(lower.map(f).joined(separator: " ")) keyboard \(kbf.isNull ? "-" : f(kbf)) row \(row.exists ? f(row.frame) : "none") fold \(fold.map(f) ?? "none")")
        log("\(name) dockrest \(rest.exists ? rest.label : "-")")
        hold(name)
        guard !kbf.isNull else { XCTFail("\(name): no keyboard frame to judge against"); return }
        let bottom = max(dock.maxY, lower.map(\.maxY).max() ?? 0)
        log("\(name) the bar's bottom \(String(format: "%.1f", bottom)) against the keyboard's top \(String(format: "%.1f", kbf.minY))")
        XCTAssertLessThanOrEqual(bottom, kbf.minY + 1, "\(name): the bar's bottom \(bottom) is under the keyboard's top \(kbf.minY)")
    }

    /// An orientation by its name, as R798_ORIENT gives it; nil for none or any other word.
    static func orientation(_ name: String?) -> UIDeviceOrientation? {
        switch name {
        case "portrait": .portrait
        case "portraitUpsideDown": .portraitUpsideDown
        case "landscapeLeft": .landscapeLeft
        case "landscapeRight": .landscapeRight
        default: nil
        }
    }

    func testTheBarStaysWholeAboveTheKeyboardWhileReconnecting() throws {
        let e = ProcessInfo.processInfo.environment
        guard let url = e["HERMES_E2E_URL"], let token = e["HERMES_E2E_TOKEN"], !url.isEmpty, !token.isEmpty else {
            throw XCTSkip("HERMES_E2E_URL / HERMES_E2E_TOKEN not set")
        }
        continueAfterFailure = true
        base = url
        fault("none")
        // As TabDragHitch796UITests turns it: set for the run, set back when the test ends, however it ends.
        let turned = Self.orientation(e["R798_ORIENT"])
        if let turned { XCUIDevice.shared.orientation = turned; pause(2.5) }
        defer { if turned != nil { XCUIDevice.shared.orientation = .portrait } }
        log("orient \(e["R798_ORIENT"] ?? "as found")")
        let look = e["HERMES_E2E_APPEARANCE"] == "dark" ? "dark" : "light"
        let probe = e["R798_PROBE"] != "off"
        log("probe \(probe ? "on" : "off")")
        let args = ["-companionPromptShown", "YES", "-launchTab", "chats", "-colorSchemePreference", look, "-vory-dock-rest"]
            + (probe ? ["-vory-geometry-probe"] : [])
        if let bundle = e["HERMES_E2E_BUNDLE"], !bundle.isEmpty {
            app = XCUIApplication(bundleIdentifier: bundle)
            app.launchArguments = ["-vory-demo-gateway", url, token, "Workshop"] + args
        } else {
            app = XCUIApplication()
            app.launchArguments = args
        }
        app.launch()

        let win = app.windows.firstMatch.frame
        guard win.height > win.width else {
            log("not taller than wide: window \(f(win))")
            throw XCTSkip("the window isn't taller than wide (\(Int(win.width)) x \(Int(win.height)))")
        }
        let shape = win.width > 600 ? "the open Duo upright" : (Int(win.width.rounded()) == 466 ? "the closed Duo" : "a phone")
        log("shape: \(shape)")
        let readout = app.staticTexts["geometry.regions"].firstMatch
        var fold: CGRect?
        if probe, readout.waitForExistence(timeout: 20) {
            pause(1)
            log("readout \(readout.label.replacingOccurrences(of: "\n", with: " | "))")
            fold = FoldPoseUITests.activeFolds(in: readout.label).first(where: { $0.width > $0.height })
        }
        log("window \(f(win)), fold across the window \(fold.map(f) ?? "none"), \(look)")

        // A chat of the mock's, any approval left waiting by an earlier run denied, the bar at rest.
        XCTAssertTrue(any("chats.new").waitForExistence(timeout: 40), "the app did not come up")
        let chat = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Disk cleanup' AND identifier != 'chat.titlePill'")).firstMatch
        guard chat.waitForExistence(timeout: 30) else { throw XCTSkip("no Disk cleanup row on the mock") }
        chat.tap()
        if !(any("composer.pill").waitForExistence(timeout: 8) || app.textViews["composer.text"].firstMatch.exists) {
            let deny = app.buttons["Deny"].firstMatch
            if deny.waitForExistence(timeout: 15) { deny.tap(); log("denied a waiting approval first") }
        }
        XCTAssertTrue(any("composer.pill").waitForExistence(timeout: 20) || app.textViews["composer.text"].firstMatch.exists, "no bar")
        pause(1.5)

        // 1. No line: the keyboard up.
        try keyboardOn("no line")
        read("\(look)-noline", fold: fold)

        // 2. The line comes while the keyboard is up.
        fault("ready-held", count: 45)
        XCTAssertTrue(any("chat.reattach").waitForExistence(timeout: 20), "CASE NOT MADE: no Reconnecting line by 20 s")
        pause(1.5)
        XCTAssertTrue(keyboardUp, "CASE NOT MADE: the keyboard went down with the line")
        read("\(look)-line-after-keyboard", fold: fold)
        fault("none")
        let gone = Date().addingTimeInterval(60)
        while any("chat.reattach").exists, Date() < gone { pause(0.5) }
        log("the line gone: \(!any("chat.reattach").exists)")

        // 3. The keyboard comes while the line is up.
        try keyboardOff()
        fault("ready-held", count: 45)
        XCTAssertTrue(any("chat.reattach").waitForExistence(timeout: 20), "CASE NOT MADE: no Reconnecting line by 20 s")
        pause(1.0)
        try keyboardOn("line first")
        XCTAssertTrue(any("chat.reattach").exists, "CASE NOT MADE: the line went before the keyboard was up")
        read("\(look)-keyboard-after-line", fold: fold)

        // Leave the mock as found: the fault off.
        fault("none")
        log("done")
    }
}
