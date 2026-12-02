import XCTest

/// #789, #799: `performAccessibilityAudit` on the closed Duo's touched screens, under the scripted
/// stand-in at 0, 1 or 2 steps (HERMES_E2E_CASE s0, s1, s2, as DuoColumnStepsUITests' scripts): the chat with the keyboard
/// up and More's menu shut; More's menu open (merged, where it is); the list. The look from HERMES_E2E_LOOK, the text size
/// from HERMES_E2E_TEXT (`axxxl`: `-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXXXL`).
/// Readings and the audit's own pass or fail: every issue is printed, and the test fails on an issue over the column's
/// controls (`chat.back`, `chat.more`) or an item of More's menu.
///   `AUDIT789 <case> <look> <text> <screen> | <type> '<description>' id '<id>' label '<label>' frame <frame>` per issue;
///   `AUDIT789D <case> <look> <text> <screen> | issues <n> on the column <m>`; `AUDIT789N <case> <look> | VOID: <why>`;
///   `AUDIT789X <case> <look> | window <W> x <H>` once, for the runner's pose gate; `AUDIT789M <case> <look> <text> |
///   merged yes|no` with the keyboard up (no chat.back on the page: More's menu is read and audited). VOID where the
///   column is empty with the keyboard up, or More's menu shows no items. More's menu items are read as the menu test
///   reads them: the labeled buttons and menu items over 100 pt wide, outside the keyboard, in the column most of them
///   share (rows and the composer don't share it).
@MainActor
final class DuoColumnAuditUITests: XCTestCase {
    private var app: XCUIApplication!
    private var caseName = "s0", look = "light", text = "default"
    static let scripts = ["s0": "0:199:175", "s1": "0:279:255", "s2": "0:359:335"]

    private func pause(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
    private func byID(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func void(_ why: String) { print("AUDIT789N \(caseName) \(look) | VOID: \(why)") }

    private func walk(_ s: any XCUIElementSnapshot, inKeyboard: Bool, into out: inout [(node: any XCUIElementSnapshot, keyboard: Bool)]) {
        let k = inKeyboard || s.elementType == .keyboard
        out.append((s, k))
        for c in s.children { walk(c, inKeyboard: k, into: &out) }
    }
    /// More's open menu's items (window frames), as the menu test reads them: one snapshot, the labeled buttons and
    /// menu items over 100 pt wide outside the keyboard, in the column (x and width to the point) most of them share.
    private func menuItems() -> [CGRect] {
        guard let root = try? app.snapshot() else { return [] }
        var nodes: [(node: any XCUIElementSnapshot, keyboard: Bool)] = []
        walk(root, inKeyboard: false, into: &nodes)
        let kinds: [XCUIElement.ElementType] = [.button, .menuItem]
        let wide = nodes.filter { !$0.keyboard && kinds.contains($0.node.elementType) && !$0.node.label.isEmpty && $0.node.frame.width > 100 }.map { $0.node.frame }
        func key(_ r: CGRect) -> String { String(format: "%.0f/%.0f", r.minX, r.width) }
        var counts: [String: Int] = [:]
        for f in wide { counts[key(f), default: 0] += 1 }
        guard let col = counts.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }).first?.key else { return [] }
        return wide.filter { key($0) == col }
    }

    /// One audit of the screen as it stands. `column` is the frames an issue over which fails the test.
    private func audit(_ screen: String, column: [CGRect]) throws -> Int {
        var issues = 0, onColumn = 0
        try app.performAccessibilityAudit { issue in
            let el = issue.element
            let f = el?.frame
            print("AUDIT789 \(self.caseName) \(self.look) \(self.text) \(screen) | \(issue.auditType) '\(issue.compactDescription)' id '\(el?.identifier ?? "")' label '\(el?.label ?? "")' frame \(f.map { "\($0)" } ?? "-")")
            issues += 1
            if let f, column.contains(where: { $0.insetBy(dx: -2, dy: -2).contains(f) }) { onColumn += 1 }
            return true
        }
        print("AUDIT789D \(caseName) \(look) \(text) \(screen) | issues \(issues) on the column \(onColumn)")
        return onColumn
    }

    func testTheColumnsScreens() throws {
        let e = ProcessInfo.processInfo.environment
        guard let bundle = e["HERMES_E2E_BUNDLE"], !bundle.isEmpty else { throw XCTSkip("HERMES_E2E_BUNDLE not set") }
        caseName = Self.scripts[e["HERMES_E2E_CASE"] ?? ""] != nil ? e["HERMES_E2E_CASE"]! : "s0"
        look = e["HERMES_E2E_LOOK"] == "dark" ? "dark" : "light"
        text = e["HERMES_E2E_TEXT"] == "axxxl" ? "axxxl" : "default"
        app = XCUIApplication(bundleIdentifier: bundle)
        app.launchArguments = ["-vory-demo", "-companionPromptShown", "YES", "-launchTab", "chats", "-restore.openChat", "none",
                               "-colorSchemePreference", look, "-vory-standin-script", Self.scripts[caseName]!]
            + (text == "axxxl" ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : [])
        app.launch()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Packing list' AND NOT (identifier BEGINSWITH 'chat.')")).firstMatch
        guard row.waitForExistence(timeout: 30) else { void("no demo chat row 30 s after launch"); return }
        let w = app.windows.firstMatch.frame
        print(String(format: "AUDIT789X %@ %@ | window %.0f x %.0f", caseName, look, w.width, w.height))
        pause(2)
        var onColumn = try audit("list", column: [])
        row.tap()
        guard byID("chat.more").waitForExistence(timeout: 20) else { void("no chat.more 20 s after the tap"); return }
        pause(3)
        let pill = byID("composer.pill")
        guard pill.waitForExistence(timeout: 10) else { void("no composer.pill"); return }
        pill.tap()
        guard app.keyboards.firstMatch.waitForExistence(timeout: 10) else { void("no keyboard 10 s after the field's tap"); return }
        pause(1.5)
        let column = [byID("chat.back"), byID("chat.more")].filter(\.exists).map(\.frame)
        guard !column.isEmpty else { void("the column is empty with the keyboard up (no chat.back, no chat.more)"); return }
        onColumn += try audit("up", column: column)
        let merged = !byID("chat.back").exists && byID("chat.more").exists
        print("AUDIT789M \(caseName) \(look) \(text) | merged \(merged ? "yes" : "no")")
        // More's menu, where Back is merged into it: opened, audited, put away. Nothing in it is chosen.
        if merged {
            byID("chat.more").tap()
            pause(1.5)
            let items = menuItems()
            guard !items.isEmpty else { void("More's menu shows no items"); return }
            onColumn += try audit("menu", column: items)
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.3)).tap()
            pause(1)
        }
        app.terminate()
        XCTAssertEqual(onColumn, 0, "the audit flags the column's controls or More's menu")
    }
}
