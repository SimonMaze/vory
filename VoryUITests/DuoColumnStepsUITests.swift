import XCTest

/// #789: on the closed iPhone Duo, the chat's Back and More with the keyboard up and down, under the
/// scripted stand-in (`-vory-standin-script`) at 0, 1 or 2 push steps. Readings only: no verdict here. The runner computes
/// every verdict from these lines in plain shell.
///
/// The demo (`-vory-demo`), the look from HERMES_E2E_LOOK, the case from HERMES_E2E_CASE:
///   s0 `0:199:175`, s1 `0:279:255`, s2 `0:359:335`, t238 `0:238:214`, t239 `0:239:215` (Back's middle, the status bottom).
/// With HERMES_E2E_SLOW (a factor, `-vory-test-slow-animations`), the mid-morph stills are taken too.
///
/// One launch: the list; a chat (keyboard down, 3 s after it shows); the message field tapped (keyboard up, at rest); with
/// Back gone (merged), More's menu opened and read, then put away; the keyboard closed by a tap up the thread (keyboard
/// down again). Lines:
///   `K789R <case> <look> <state> | back <frame> more <frame> field <frame> status <frame> | <the readout, one line>`
///   (a frame is x,y,w,h, or `none` where the element isn't there; field is `composer.text`, the keyboard-up field);
///   `K789M <case> <look> | window <h> sight <bottom> more <frame> column <x>/<w> | <n> menu items: <label>@<top>,<bottom>; ...`
///   (More's own menu, from one snapshot with the menu open: the labeled buttons and menu items over 100 pt wide,
///   outside the keyboard, in the column most of them share, off-screen ones included, top to bottom; the sight's bottom
///   is the keyboard's top while one is up; More's frame is read before its tap);
///   `K789MC <case> <look> | chats hittable|not hittable|absent` (an item labeled "Chats" in that column);
///   `K789MX <case> <look> | type <t> label '<label>' frame <frame>` (the record: every wide labeled button or menu
///   item outside the keyboard, any column);
///   `K789MR <case> <look> | reads <k> counts <c1>,<c2>,... settled yes|no` (the menu is read again every 0.5 s
///   until its column's item count is the same twice running, at most 4 s; K789M, K789MC and K789MX are the last read);
///   `K789N <case> <look> | <note>` (a setup failure: VOID).
/// Stills: `k789-<case>-<look>-down`, `-up`, and with HERMES_E2E_SLOW `-midrise` and `-midfall`.
@MainActor
final class DuoColumnStepsUITests: XCTestCase {
    private var app: XCUIApplication!
    private var caseName = "s0", look = "light"
    static let scripts = ["s0": "0:199:175", "s1": "0:279:255", "s2": "0:359:335", "t238": "0:238:214", "t239": "0:239:215"]

    private func pause(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
    private func byID(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func f(_ e: XCUIElement) -> String {
        guard e.exists else { return "none" }
        let r = e.frame
        return String(format: "%.1f,%.1f,%.1f,%.1f", r.minX, r.minY, r.width, r.height)
    }
    private func readout() -> String {
        let e = byID("standin.column")
        guard e.exists else { return "no readout" }
        return ((e.label.isEmpty ? (e.value as? String) : e.label) ?? "").replacingOccurrences(of: "\n", with: " | ")
    }
    private func read(_ state: String) {
        print("K789R \(caseName) \(look) \(state) | back \(f(byID("chat.back"))) more \(f(byID("chat.more"))) field \(f(app.textViews["composer.text"].firstMatch)) status \(f(byID("standin.status"))) | \(readout())")
    }
    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = "k789-\(caseName)-\(look)-\(name)"
        a.lifetime = .keepAlways
        add(a)
    }
    private func void(_ why: String) { print("K789N \(caseName) \(look) | VOID: \(why)") }

    private func n(_ v: CGFloat) -> String { String(format: "%.1f", v) }
    private func fr(_ r: CGRect) -> String { String(format: "%.1f,%.1f,%.1f,%.1f", r.minX, r.minY, r.width, r.height) }
    private func columnKey(_ r: CGRect) -> String { String(format: "%.0f/%.0f", r.minX, r.width) }
    private func clean(_ s: String) -> String {
        String(s.prefix(40)).replacingOccurrences(of: ";", with: ",").replacingOccurrences(of: "@", with: " ").replacingOccurrences(of: "|", with: " ")
    }

    /// Every node of a snapshot, with whether it sits inside a keyboard.
    private func walk(_ s: any XCUIElementSnapshot, inKeyboard: Bool, into out: inout [(node: any XCUIElementSnapshot, keyboard: Bool)]) {
        let k = inKeyboard || s.elementType == .keyboard
        out.append((s, k))
        for c in s.children { walk(c, inKeyboard: k, into: &out) }
    }

    /// One read of More's open menu from one snapshot: the wide candidates and the column's items (nil, no snapshot).
    private func menuSnapshot() -> (wide: [any XCUIElementSnapshot], col: String, items: [any XCUIElementSnapshot])? {
        guard let root = try? app.snapshot() else { return nil }
        var nodes: [(node: any XCUIElementSnapshot, keyboard: Bool)] = []
        walk(root, inKeyboard: false, into: &nodes)
        let kinds: [XCUIElement.ElementType] = [.button, .menuItem]
        let wide = nodes.filter { !$0.keyboard && kinds.contains($0.node.elementType) && !$0.node.label.isEmpty && $0.node.frame.width > 100 }.map { $0.node }
        // The menu's column: the x and width most of the wide items share (ties to the lower key, for a stable read).
        var counts: [String: Int] = [:]
        for e in wide { counts[columnKey(e.frame), default: 0] += 1 }
        let col = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.first?.key ?? "none"
        let items = wide.filter { columnKey($0.frame) == col }.sorted { $0.frame.minY < $1.frame.minY }
        return (wide, col, items)
    }

    /// More's own menu, read with the menu open (K789M, K789MC, K789MX). Nothing is chosen. It's read again every
    /// 0.5 s until the column's item count is the same twice running, at most 4 s (K789MR); the lines are the last read.
    private func readMenu(more: String) {
        guard var read = menuSnapshot() else { void("no snapshot with More's menu open"); return }
        var counts = [read.items.count], settled = false
        for _ in 0..<8 {
            pause(0.5)
            guard let next = menuSnapshot() else { break }
            read = next
            counts.append(next.items.count)
            if counts[counts.count - 1] == counts[counts.count - 2] { settled = true; break }
        }
        print("K789MR \(caseName) \(look) | reads \(counts.count) counts \(counts.map { String($0) }.joined(separator: ",")) settled \(settled ? "yes" : "no")")
        let (wide, col, items) = read
        let win = app.windows.firstMatch.frame
        let kb = app.keyboards.count > 0 ? app.keyboards.firstMatch.frame : CGRect.null
        let sight = kb.isNull ? win.maxY : min(win.maxY, kb.minY)
        for e in wide { print("K789MX \(caseName) \(look) | type \(e.elementType.rawValue) label '\(clean(e.label))' frame \(fr(e.frame))") }
        print("K789M \(caseName) \(look) | window \(n(win.height)) sight \(n(sight)) more \(more) column \(col) | \(items.count) menu items: "
            + items.map { "\(clean($0.label))@\(n($0.frame.minY)),\(n($0.frame.maxY))" }.joined(separator: "; "))
        let chats = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Chats'")).allElementsBoundByIndex
            .first { $0.exists && ($0.elementType == .button || $0.elementType == .menuItem) && columnKey($0.frame) == col }
        print("K789MC \(caseName) \(look) | chats \(chats.map { $0.isHittable ? "hittable" : "not hittable" } ?? "absent")")
    }

    func testTheColumnByPushSteps() throws {
        let e = ProcessInfo.processInfo.environment
        guard let bundle = e["HERMES_E2E_BUNDLE"], !bundle.isEmpty else { throw XCTSkip("HERMES_E2E_BUNDLE not set") }
        caseName = Self.scripts[e["HERMES_E2E_CASE"] ?? ""] != nil ? e["HERMES_E2E_CASE"]! : "s0"
        look = e["HERMES_E2E_LOOK"] == "dark" ? "dark" : "light"
        let slow = e["HERMES_E2E_SLOW"].flatMap { Double($0) }
        continueAfterFailure = true

        app = XCUIApplication(bundleIdentifier: bundle)
        app.launchArguments = ["-vory-demo", "-companionPromptShown", "YES", "-launchTab", "chats", "-restore.openChat", "none",
                               "-colorSchemePreference", look, "-vory-standin-script", Self.scripts[caseName]!]
            + (slow == nil ? ["-vory-standin-readout"] : ["-vory-test-slow-animations", String(slow!)])
        app.launch()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Packing list' AND NOT (identifier BEGINSWITH 'chat.')")).firstMatch
        guard row.waitForExistence(timeout: 30) else { void("no demo chat row 30 s after launch"); return }
        pause(2)
        let w = app.windows.firstMatch.frame
        print(String(format: "K789W %@ %@ window %.0f x %.0f", caseName, look, w.width, w.height))
        read("list")
        row.tap()
        guard byID("chat.more").waitForExistence(timeout: 20) else { void("no chat.more 20 s after the tap"); return }
        pause(3)
        read("down")
        shot("down")
        let pill = byID("composer.pill")
        guard pill.waitForExistence(timeout: 10) else { void("no composer.pill"); return }
        pill.tap()
        if let slow {
            pause(0.25 / slow * 0.4)
            shot("midrise")
            pause(0.25 / slow * 2)
        } else {
            guard app.keyboards.firstMatch.waitForExistence(timeout: 10) else { void("no keyboard 10 s after the field's tap"); return }
            pause(1.5)
        }
        read("up")
        shot("up")
        // Merged (Back not on the page): More's menu, read and put away. Nothing in it is chosen.
        if !byID("chat.back").exists, byID("chat.more").exists, slow == nil {
            let more = f(byID("chat.more"))
            byID("chat.more").tap()
            pause(1.2)
            readMenu(more: more)
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.3)).tap()
            pause(1.0)
        }
        // The keyboard down again: a tap up the thread, at the leading margin.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.3)).tap()
        if let slow {
            pause(0.25 / slow * 0.4)
            shot("midfall")
            pause(0.25 / slow * 2)
        } else {
            pause(1.5)
        }
        read("down again")
        app.terminate()
    }
}
