import XCTest

/// #780: on the closed foldable, a chat left open while the app is away comes back with Back and More in the status
/// column, their controls in them, and the chat's name beside its face. Away by bringing Settings to the front and back
/// again: no press, no change of pose. On the in-app demo; skips unless its bundle is given.
@MainActor
final class ColumnAfterReturnUITests: XCTestCase {
    private var app: XCUIApplication!
    private func pause(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
    private func byID(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func readout() -> String { (byID("debug.morphframes").value as? String) ?? "" }
    private func fronts(_ log: String) -> Int { log.components(separatedBy: "barstate front ").count - 1 }

    func testBackAndMoreAfterTheAppComesBack() throws {
        guard let bundle = ProcessInfo.processInfo.environment["HERMES_E2E_BUNDLE"], !bundle.isEmpty else {
            throw XCTSkip("HERMES_E2E_BUNDLE not set")
        }
        continueAfterFailure = true
        app = XCUIApplication(bundleIdentifier: bundle)
        app.launchArguments = ["-vory-demo", "-companionPromptShown", "YES", "-launchTab", "chats", "-restore.openChat", "none",
                               "-colorSchemePreference", "light", "-vory-morph-frames", "-vory-morph-log"]
        app.launch()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@ AND NOT (identifier BEGINSWITH 'chat.')", "Packing list for the lake weekend")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30), "no demo chat row")
        row.tap()
        let back = byID("chat.back"), more = byID("chat.more")
        XCTAssertTrue(back.waitForExistence(timeout: 10), "no Back after the tap on the chat")
        XCTAssertTrue(more.waitForExistence(timeout: 10), "no More after the tap on the chat")
        pause(2)
        let win = app.windows.firstMatch.frame
        guard win.height > win.width, back.frame.minX > win.width - 100, more.frame.minX > win.width - 100 else {
            throw XCTSkip("not the closed strip: back \(back.frame) more \(more.frame)")
        }
        let backFrame = back.frame, moreFrame = more.frame
        XCTAssertTrue(readout().contains("name "), "no name beside the face before leaving")
        var seen = fronts((byID("debug.morphlog").value as? String) ?? "")

        for away in [20.0, 180.0] {
            XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()
            pause(away)
            app.activate()
            pause(2)
            let log = (byID("debug.morphlog").value as? String) ?? ""
            let a = XCTAttachment(string: log); a.name = "morph log after \(Int(away)) s away"; a.lifetime = .keepAlways; add(a)
            let now = fronts(log)
            let lastFront = log.components(separatedBy: "\n").last(where: { $0.contains("barstate front ") }) ?? "-"
            print("COLUMN780 after \(Int(away)) s away: front lines \(now) (were \(seen)); last: \(lastFront)")
            XCTAssertGreaterThan(now, seen, "no new front line after \(Int(away)) s away")
            seen = now
            XCTAssertTrue(back.exists && back.isHittable, "Back is not there after \(Int(away)) s away")
            XCTAssertTrue(more.exists && more.isHittable, "More is not there after \(Int(away)) s away")
            XCTAssertEqual(back.frame.midY, backFrame.midY, accuracy: 1, "Back moved after \(Int(away)) s away")
            XCTAssertEqual(more.frame.midY, moreFrame.midY, accuracy: 1, "More moved after \(Int(away)) s away")
            let r = readout()
            print("COLUMN780 after \(Int(away)) s away: readout \(r)")
            XCTAssertTrue(r.contains("name "), "the chat's name is gone after \(Int(away)) s away: \(r)")
        }
        // The audit of the chat it comes back to: every issue printed; it fails only on one lying on Back or More.
        let touched = [back, more].filter { $0.exists }.map(\.frame)
        var flagged: [String] = []
        try app.performAccessibilityAudit { issue in
            let el = issue.element
            let line = "\(issue.auditType) '\(issue.compactDescription)' id '\(el?.identifier ?? "")' label '\(el?.label ?? "")' frame \(el.map { "\($0.frame)" } ?? "-")"
            print("AUDIT780 \(line)")
            if let f = el?.frame, touched.contains(where: { $0.insetBy(dx: -2, dy: -2).contains(f) }) { flagged.append(line) }
            return true
        }
        print("AUDIT780 done, \(flagged.count) on Back or More")
        XCTAssertTrue(flagged.isEmpty, "the audit flags Back or More: \(flagged)")
    }

    // MARK: Away inside the push

    /// A readout entry's rectangle, rounded as the readout gives it ("columnBack 380 120 44 44"); nil when it isn't listed.
    private func entry(_ name: String, in readout: String) -> [Int]? {
        for part in readout.split(separator: ";") {
            let words = part.split(separator: " ")
            if words.count == 5, words[0] == name { return words.dropFirst().compactMap { Int($0) } }
        }
        return nil
    }
    private func same(_ a: [Int]?, _ b: [Int]?) -> Bool {
        guard let a, let b, a.count == 4, b.count == 4 else { return false }
        return zip(a, b).allSatisfy { abs($0 - $1) <= 1 }
    }
    private func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 1 && abs(a.minY - b.minY) <= 1 && abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1
    }
    /// The frame log's drawn frames ("<wall time> <name> x y w h <scene>") after `from` and before `to`.
    private func drawn(_ log: String, after from: Double, before to: Double) -> [(time: Double, name: String, scene: String)] {
        log.split(separator: "\n").compactMap { line in
            let words = line.split(separator: " ")
            guard words.count == 7, words[1] != "barstate", let t = Double(words[0]), t > from, t < to else { return nil }
            return (t, String(words[1]), String(words[6]))
        }
    }

    /// #780, the case the test above can't reach: the app goes away while the bar is still following the chat's push.
    /// The tap on the chat is made through SpringBoard, so the test waits for SpringBoard to settle and not for the push,
    /// and Settings is brought to the front at once. Judged only on what the bar shows once the app is back: Back and More
    /// hittable where they stood at rest, the column's capsules, the chat's name, and its face, which the readout lists
    /// only while the bar is drawn at the chat's end. A bar left part of the way keeps its capsules and the name's frame
    /// (only their opacity and scale change), so the face is the check that sees it. The frame log says whether the bar
    /// reached the chat before the app was in the background: if it did on every try, nothing was shown either way and
    /// the test skips. No press, no change of pose, no drag.
    func testBackAndMoreAfterLeavingInsideThePush() throws {
        guard let bundle = ProcessInfo.processInfo.environment["HERMES_E2E_BUNDLE"], !bundle.isEmpty else {
            throw XCTSkip("HERMES_E2E_BUNDLE not set")
        }
        continueAfterFailure = true
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        var inside = 0, failed = false

        for away in [20.0, 180.0] {
            app = XCUIApplication(bundleIdentifier: bundle)
            app.launchArguments = ["-vory-demo", "-companionPromptShown", "YES", "-launchTab", "chats", "-restore.openChat", "none",
                                   "-colorSchemePreference", "light", "-vory-morph-frames", "-vory-morph-log"]
            app.launch()
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@ AND NOT (identifier BEGINSWITH 'chat.')", "Packing list for the lake weekend")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 30), "no demo chat row")

            // The chat at rest first: where its Back, More, capsules, name and face stand.
            row.tap()
            let back = byID("chat.back"), more = byID("chat.more")
            XCTAssertTrue(back.waitForExistence(timeout: 10), "no Back after the tap on the chat")
            pause(2)
            let rest = readout()
            let win = app.windows.firstMatch.frame
            guard win.height > win.width, back.frame.minX > win.width - 100, more.frame.minX > win.width - 100,
                  ["name", "face"].allSatisfy({ entry($0, in: rest) != nil }) else {
                throw XCTSkip("not the closed strip at rest: \(rest)")
            }
            let backFrame = back.frame, moreFrame = more.frame
            back.tap()
            pause(1.5)
            // Settings once with the list at rest, so the switch inside the push brings back an app that is running.
            settings.activate()
            pause(2)
            app.activate()
            pause(2)

            // A short spell away can take a few tries to land inside the push; the long one gets one.
            for attempt in 1...(away < 60 ? 3 : 1) {
                guard row.waitForExistence(timeout: 10), row.isHittable else {
                    print("COLUMN780M \(Int(away)) s away, try \(attempt): VOID, no chat row to tap")
                    break
                }
                let target = row.frame
                let tap = board.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: target.midX, dy: target.midY))

                // Nothing of the app is read from the tap until it's back: each read waits for the app to settle.
                let tapAt = Date().timeIntervalSince1970
                tap.tap()
                settings.activate()
                let awayAt = Date().timeIntervalSince1970
                pause(away)
                let backAt = Date().timeIntervalSince1970
                app.activate()
                pause(2)

                let log = (byID("debug.morphlog").value as? String) ?? ""
                let a = XCTAttachment(string: log)
                a.name = "morph log after \(Int(away)) s away inside the push, try \(attempt)"
                a.lifetime = .keepAlways
                add(a)
                let still = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                still.name = "still after \(Int(away)) s away inside the push, try \(attempt)"
                still.lifetime = .keepAlways
                add(still)

                // Before the return: frames drawn active, while leaving (inactive) and away (background), and the first
                // face drawn before the background, which is the bar at the chat's end with the app still in front.
                let before = drawn(log, after: tapAt, before: backAt)
                let reached = before.first { $0.name == "face" && $0.scene != "background" }
                let count = { (scene: String) in before.filter { $0.scene == scene }.count }
                let ms = { (t: Double) in Int(((t - tapAt) * 1000).rounded()) }
                let front = log.split(separator: "\n").last { $0.contains("barstate front ") }.map { String($0) } ?? "none"

                let opened = byID("composer.pill").waitForExistence(timeout: 5)
                let r = readout()
                let checks: [(String, Bool)] = [
                    ("Back", back.exists && back.isHittable && same(back.frame, backFrame)),
                    ("More", more.exists && more.isHittable && same(more.frame, moreFrame)),
                    ("name", same(entry("name", in: r), entry("name", in: rest))),
                    ("face", same(entry("face", in: r), entry("face", in: rest))),
                ]
                let wrong = checks.filter { !$0.1 }.map(\.0)
                let verdict: String
                if !opened {
                    verdict = "VOID, no chat page after the return (the tap through SpringBoard didn't open it)"
                } else if !wrong.isEmpty {
                    verdict = "FAIL, wrong after the return: " + wrong.joined(separator: ", ")
                } else if reached != nil {
                    verdict = "VOID, whole after the return, but the bar reached the chat before the app was in the background"
                } else {
                    verdict = "PASS, whole after the return, having left inside the push"
                }
                let left = "Settings in front \(ms(awayAt)) ms after the tap began; "
                    + (reached.map { "the bar reached the chat \(ms($0.time)) ms after it (\($0.scene))" } ?? "the bar hadn't reached the chat before the background")
                    + "; frames drawn \(count("active")) active, \(count("inactive")) leaving, \(count("background")) away"
                print("COLUMN780M \(Int(away)) s away, try \(attempt): \(verdict); \(left); last front line: \(front); readout at rest \(rest); after the return \(r)")

                guard opened else { break }
                for (what, ok) in checks { XCTAssertTrue(ok, "\(what) after \(Int(away)) s away inside the push, try \(attempt): \(verdict)") }
                if !wrong.isEmpty { failed = true; break }
                if reached == nil { inside += 1; break }
                // The push ended before the app was in the background: back to the list for another try.
                back.tap()
                pause(1.5)
            }
        }
        if inside == 0 && !failed {
            throw XCTSkip("the bar reached the chat before the app was in the background on every try: nothing shown either way")
        }
    }
}
