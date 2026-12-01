import XCTest

/// The closed Duo's strip during a slow swipe back from a chat (#768): the chat's Back and More, and the tab capsule, keep
/// the strip filled the whole way, following the finger, and a swipe called off brings the chat's controls back.
///
/// The strip's controls leave the accessibility tree mid-swipe, so what they draw is read from the bar's DEBUG frame log
/// (`-vory-morph-frames -vory-morph-log`, the `debug.morphlog` element), one line per drawn change,
/// "<wall time> <name> x y w h <scene>":
///   - "ride": the capsule, x its minX, y the page's leading edge, w the part of it drawn, h its width;
///   - "columnBack", "columnMore": the chat's Back and More in the strip; a zero frame when one goes;
///   - "strip", where the build logs it: the strip's handover, x the swipe's progress, y Back and More's share and w the
///     capsule's, each in thousandths.
/// The log check reads what is drawn and where; how it looks (no blank, no pop) is read from recorded frames, not here.
/// Each test ends with the accessibility audit of the screen it comes to rest on, light and dark, and fails only on an
/// issue lying on the strip's controls.
@MainActor
final class StripPop768UITests: XCTestCase {
    private var app: XCUIApplication!

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func pause(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    /// The closed Duo's strip: the window taller than wide, and the tab capsule standing at its trailing edge.
    private var closedStrip: Bool {
        let w = app.windows.firstMatch.frame, tab = any("tab.chats")
        return w.height > w.width && tab.exists && tab.frame.minX > w.width - 120
    }

    /// The demo on Chats, with the bar's frame log on.
    private func launchDemo(_ look: String) throws {
        guard let bundle = ProcessInfo.processInfo.environment["HERMES_E2E_BUNDLE"], !bundle.isEmpty else { throw XCTSkip("HERMES_E2E_BUNDLE not set") }
        app = XCUIApplication(bundleIdentifier: bundle)
        app.launchArguments = ["-vory-demo", "-companionPromptShown", "YES", "-launchTab", "chats", "-restore.openChat", "none",
                               "-colorSchemePreference", look, "-vory-morph-frames", "-vory-morph-log"]
        app.launch()
    }

    /// Opens the first demo chat and waits for it to settle; skips off the closed strip.
    private func openChat() throws {
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@ AND NOT (identifier BEGINSWITH 'chat.')", "Packing list for the lake weekend")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30), "no demo chat row")
        guard closedStrip else { throw XCTSkip("not the closed Duo's strip") }
        row.tap()
        XCTAssertTrue(app.buttons["chat.back"].firstMatch.waitForExistence(timeout: 5), "no Back")
        pause(1.5)
    }

    /// A slow swipe back from the leading edge to `to` (a fraction of the window's width), about 120 points a second,
    /// held still before the finger lifts, so the stack decides by where the page is, not by a flick. Returns the wall
    /// time just before the finger went down.
    private func slowSwipeBack(to: CGFloat) -> TimeInterval {
        let w = app.windows.firstMatch
        let size = w.frame.size
        let start = w.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 3, dy: size.height * 0.55))
        let end = w.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: size.width * to, dy: size.height * 0.55))
        let t0 = Date().timeIntervalSince1970
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: XCUIGestureVelocity(rawValue: 120), thenHoldForDuration: 0.8)
        return t0
    }

    /// One drawn frame of the capsule's ride, with what else the strip held then.
    private struct Frame { let time: Double; let progress: Double; let capsuleDrawn: Bool; let columnPresent: Bool }
    /// One line of the strip's handover, in thousandths.
    private struct Handover { let time: Double; let progress: Double; let out: Double; let into: Double }

    /// The frame log since `t0`, as the capsule's drawn frames (with the chat's column as it stood at each) and the
    /// handover's lines. The column's state is carried from the whole log, so a slot shown before `t0` counts.
    private func readLog(since t0: Double) -> (frames: [Frame], handover: [Handover]) {
        let text = (any("debug.morphlog").value as? String) ?? ""
        let width = Double(app.windows.firstMatch.frame.width)
        var column: [String: Bool] = [:]
        var frames: [Frame] = [], handover: [Handover] = []
        for line in text.split(separator: "\n") {
            let p = line.split(separator: " ")
            guard p.count >= 6, let time = Double(p[0]), let x = Double(p[2]), let y = Double(p[3]), let w = Double(p[4]), let h = Double(p[5]) else { continue }
            switch p[1] {
            case "columnBack", "columnMore":
                column[String(p[1])] = w > 0 && h > 0
            case "ride" where time >= t0:
                frames.append(Frame(time: time, progress: y / max(1, width), capsuleDrawn: w > 0, columnPresent: column.values.contains(true)))
            case "strip" where time >= t0:
                handover.append(Handover(time: time, progress: x / 1000, out: y / 1000, into: w / 1000))
            default: break
            }
        }
        return (frames, handover)
    }

    /// The chat's Back and More as the frame log lays them out since `t0` (#797): how many lines, the largest move of either
    /// one's middle from its place at rest (its last line before `t0`), and how many lines stand outside the strip. The log
    /// has the laid-out place, not the drawn glyph, so this can't see a glyph leave its glass; it checks only that the
    /// column itself stays put in the strip.
    private func columnMoves(since t0: Double) -> (lines: Int, largest: Double, outside: Int) {
        let text = (any("debug.morphlog").value as? String) ?? ""
        let width = Double(app.windows.firstMatch.frame.width)
        var rest: [String: (x: Double, y: Double)] = [:]
        var lines = 0, outside = 0
        var largest = 0.0
        for line in text.split(separator: "\n") {
            let p = line.split(separator: " ")
            guard p.count >= 6, p[1] == "columnBack" || p[1] == "columnMore", let time = Double(p[0]), let x = Double(p[2]),
                  let y = Double(p[3]), let w = Double(p[4]), let h = Double(p[5]), w > 0, h > 0 else { continue }
            let name = String(p[1]), mid = (x: x + w / 2, y: y + h / 2)
            guard time >= t0 else { rest[name] = mid; continue }
            lines += 1
            if mid.x < width - 120 { outside += 1 }
            if let r = rest[name] { largest = max(largest, abs(mid.x - r.x), abs(mid.y - r.y)) }
        }
        return (lines, largest, outside)
    }

    /// Every drawn frame with the page between `low` and `high` has something in the strip: the capsule drawn, or the
    /// chat's Back or More there; at least `atLeast` such frames, so a swipe too quick to look at can't pass. Where the
    /// handover is logged, neither share is near nothing at once through the middle of the swipe.
    private func checkStrip(since t0: Double, low: Double, high: Double, atLeast: Int, _ look: String) {
        let (frames, handover) = readLog(since: t0)
        let mid = frames.filter { $0.progress >= low && $0.progress <= high }
        let empty = mid.filter { !$0.capsuleDrawn && !$0.columnPresent }
        print("STRIP768 \(look) frames \(frames.count), between \(low) and \(high) \(mid.count), empty \(empty.count), handover lines \(handover.count)")
        XCTAssertGreaterThanOrEqual(mid.count, atLeast, "\(look): too few drawn frames between \(low) and \(high) (\(mid.count)): the swipe wasn't slow")
        XCTAssertTrue(empty.isEmpty, "\(look): the strip was empty at \(empty.count) of \(mid.count) frames, first at progress \(empty.first.map { String(format: "%.2f", $0.progress) } ?? "-")")
        for h in handover where h.progress >= 0.1 && h.progress <= 0.9 {
            XCTAssertGreaterThanOrEqual(max(h.out, h.into), 0.15, "\(look): the strip's handover near nothing at progress \(h.progress): Back and More \(h.out), the capsule \(h.into)")
        }
        let column = columnMoves(since: t0)
        print("STRIP797 \(look) column lines \(column.lines), largest move \(String(format: "%.1f", column.largest)) pt, outside the strip \(column.outside)")
        XCTAssertEqual(column.outside, 0, "\(look): Back or More stood outside the strip at \(column.outside) logged frames")
        XCTAssertLessThanOrEqual(column.largest, 1, "\(look): Back or More moved \(String(format: "%.1f", column.largest)) pt from its place at rest")
    }

    /// The audit, every issue printed and attached; the issues whose element lies within `touched` returned.
    private func audit(_ name: String, touched: [CGRect]) throws -> [String] {
        var flagged: [String] = []
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "audit768-\(name)"; shot.lifetime = .keepAlways; add(shot)
        try app.performAccessibilityAudit { issue in
            let el = issue.element
            let line = "\(issue.auditType) '\(issue.compactDescription)' id '\(el?.identifier ?? "")' label '\(el?.label ?? "")' frame \(el.map { "\($0.frame)" } ?? "-")"
            print("AUDIT768 \(name) \(line)")
            if let f = el?.frame, touched.contains(where: { $0.insetBy(dx: -2, dy: -2).contains(f) }) { flagged.append(line) }
            return true
        }
        print("AUDIT768 \(name) done, \(flagged.count) on the touched controls")
        return flagged
    }

    /// A slow swipe that goes through: the strip is filled from the middle of the swipe on, and Chats comes back with
    /// its capsule in reach.
    func testASlowSwipeBackThatGoesThroughKeepsTheStripFilled() throws {
        for look in ["light", "dark"] {
            try launchDemo(look)
            try openChat()
            let t0 = slowSwipeBack(to: 0.75)
            pause(1.5)
            let chats = any("tab.chats")
            XCTAssertTrue(chats.waitForExistence(timeout: 3) && chats.isHittable, "\(look): the capsule isn't back after the pop")
            let back = app.buttons["chat.back"].firstMatch
            XCTAssertFalse(back.exists && back.isHittable, "\(look): the chat's Back is still in reach after the pop")
            checkStrip(since: t0, low: 0.5, high: 0.75, atLeast: 8, look)
            let parts = ["tab.dashboard", "tab.chats", "tab.status", "tab.settings", "chats.voice", "chats.new"].map { any($0) }.filter { $0.exists }.map(\.frame)
            let flagged = try audit("chats-after-slow-pop-\(look)", touched: parts)
            XCTAssertTrue(flagged.isEmpty, "\(look): the audit flags the capsule: \(flagged)")
            app.terminate()
        }
    }

    /// A slow swipe called off: the strip stays filled on the way, and the chat's Back and More come back, the capsule
    /// out of reach. Where the handover is logged, it ends on the chat's controls whole.
    func testASlowSwipeBackThatIsCalledOffComesBackToTheChat() throws {
        for look in ["light", "dark"] {
            try launchDemo(look)
            try openChat()
            let t0 = slowSwipeBack(to: 0.35)
            pause(1.5)
            let back = app.buttons["chat.back"].firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 3) && back.isHittable, "\(look): the chat's Back isn't back after the swipe was called off")
            let chats = any("tab.chats")
            XCTAssertFalse(chats.exists && chats.isHittable, "\(look): the capsule is in reach over the chat")
            checkStrip(since: t0, low: 0.1, high: 0.35, atLeast: 8, look)
            if let last = readLog(since: t0).handover.last {
                XCTAssertEqual(last.out, 1, accuracy: 0.01, "\(look): the handover didn't end on the chat's controls whole")
                XCTAssertEqual(last.into, 0, accuracy: 0.01, "\(look): the handover didn't end with the capsule gone")
            }
            let parts = [back, any("chat.more")].filter { $0.exists }.map(\.frame)
            let flagged = try audit("chat-after-called-off-\(look)", touched: parts)
            XCTAssertTrue(flagged.isEmpty, "\(look): the audit flags the chat's Back or More: \(flagged)")
            app.terminate()
        }
    }
}
