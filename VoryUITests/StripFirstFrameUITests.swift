import XCTest

/// #799: on the closed iPhone Duo, where the chat's Back and More first stand, and whether they move
/// after, under the scripted stand-in (`-vory-standin-script`). Readings only: no verdict here. The runner computes every
/// verdict from these lines in plain shell, and the recording (the runner's) is judged on its stills.
///
/// The demo (`-vory-demo`), the frame log (`-vory-morph-frames -vory-morph-log`: the column's `barFirst` and
/// `columnDrawBack`/`columnDrawMore` stamps, the readers' `markerReadBack`/`markerReadMore`), the stand-in's readout (its
/// `script step` line, which the test waits on rather than its own clock), the look from HERMES_E2E_LOOK, the case from
/// HERMES_E2E_CASE:
///   warmup, warmdown  the list, then a chat opened from it; the script up (279) or down (199) from the start;
///   stale             two launches in one container: up, a chat opened (its place kept), ended; then down, a chat opened;
///   coldup, colddown  a launch straight into the chat (`-vory-test-open-chat`, at the restore's moment), up or down;
///   reverse           up; a chat opened and closed; the script takes it down (step 1); a chat opened again;
///   fgup, fgdown      a chat open; the app sent home; the script steps while it's away; the app brought back;
///   follow            a chat open, keyboard down, while the script goes up, turns back for 142 ms, and comes down.
/// Lines: `S799E <case> <look> <event> <epoch>` for the test's own events (open, back, home, front, end);
/// `S799L <case> <look> | <log line>` for every frame-log line of those names; `S799N <case> <look> | VOID: <why>`.
@MainActor
final class StripFirstFrameUITests: XCTestCase {
    private var app: XCUIApplication!
    private var caseName = "warmup", look = "light"
    static let chatID = "20261014_081500_sprout"
    static let up = "0:279:255", down = "0:199:175"
    static let scripts: [String: String] = [
        "warmup": up, "warmdown": down, "coldup": up, "colddown": down,
        "reverse": "0:279:255,14:199:175", "fgup": "0:199:175,12:279:255", "fgdown": "0:279:255,12:199:175",
        "follow": "0:199:175,8:279:255,12:239:215,12.142:279:255,16:199:175",
    ]

    private func pause(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
    private func byID(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    private func event(_ name: String) { print(String(format: "S799E %@ %@ %@ %.3f", caseName, look, name, Date().timeIntervalSince1970)) }
    private func void(_ why: String) { print("S799N \(caseName) \(look) | VOID: \(why)") }

    private func launch(script: String, openChat: Bool) {
        app = XCUIApplication(bundleIdentifier: ProcessInfo.processInfo.environment["HERMES_E2E_BUNDLE"]!)
        app.launchArguments = ["-vory-demo", "-companionPromptShown", "YES", "-launchTab", "chats", "-restore.openChat", "none",
                               "-colorSchemePreference", look, "-vory-morph-frames", "-vory-morph-log", "-vory-standin-readout",
                               "-vory-standin-script", script] + (openChat ? ["-vory-test-open-chat", Self.chatID] : [])
        app.launch()
        event("launch")
    }
    private func row() -> XCUIElement? {
        let r = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Packing list' AND NOT (identifier BEGINSWITH 'chat.')")).firstMatch
        return r.waitForExistence(timeout: 30) ? r : nil
    }
    /// The readout's script step, or -1.
    private func step() -> Int {
        let e = byID("standin.column")
        guard e.exists else { return -1 }
        let t = (e.label.isEmpty ? (e.value as? String) : e.label) ?? ""
        guard let r = t.range(of: "script step ") else { return -1 }
        return Int(t[r.upperBound...].prefix { $0 == "-" || $0.isNumber }) ?? -1
    }
    private func waitStep(_ n: Int, timeout: Double) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if step() >= n { return true }; pause(0.2) }
        return false
    }
    private func openFromList() -> Bool {
        guard let r = row() else { void("no demo chat row 30 s after launch"); return false }
        pause(3)
        event("open")
        r.tap()
        guard byID("chat.more").waitForExistence(timeout: 20) else { void("no chat.more 20 s after the tap"); return false }
        return true
    }
    private func backToList() { event("back"); byID("chat.back").tap(); pause(3) }
    private func dumpLog() {
        let e = byID("debug.morphlog")
        guard e.exists else { void("no frame log"); return }
        let names = ["barFirst", "columnDrawBack", "columnDrawMore", "markerReadBack", "markerReadMore"]
        for line in ((e.value as? String) ?? "").split(separator: "\n") where names.contains(where: { line.contains(" \($0) ") }) {
            print("S799L \(caseName) \(look) | \(line)")
        }
    }

    func testTheFirstFrameAndTheFollow() throws {
        let e = ProcessInfo.processInfo.environment
        guard let bundle = e["HERMES_E2E_BUNDLE"], !bundle.isEmpty else { throw XCTSkip("HERMES_E2E_BUNDLE not set") }
        caseName = Self.scripts[e["HERMES_E2E_CASE"] ?? ""] != nil || e["HERMES_E2E_CASE"] == "stale" ? e["HERMES_E2E_CASE"]! : "warmup"
        look = e["HERMES_E2E_LOOK"] == "dark" ? "dark" : "light"
        continueAfterFailure = true

        switch caseName {
        case "stale":
            launch(script: Self.up, openChat: false)
            guard openFromList() else { return }
            pause(3)
            dumpLog()
            event("end")
            app.terminate()
            launch(script: Self.down, openChat: false)
            guard openFromList() else { return }
            pause(3)
        case "coldup", "colddown":
            launch(script: Self.scripts[caseName]!, openChat: true)
            guard byID("chat.more").waitForExistence(timeout: 30) else { void("no chat.more 30 s after a launch into the chat"); return }
            event("open")
            pause(3)
        case "reverse":
            launch(script: Self.scripts[caseName]!, openChat: false)
            guard openFromList() else { return }
            pause(3)
            backToList()
            guard waitStep(1, timeout: 30) else { void("the script never reached step 1"); return }
            pause(2)
            guard let r = row() else { void("no demo chat row after the step"); return }
            event("open")
            r.tap()
            guard byID("chat.more").waitForExistence(timeout: 20) else { void("no chat.more after the second tap"); return }
            pause(3)
        case "fgup", "fgdown":
            launch(script: Self.scripts[caseName]!, openChat: false)
            guard openFromList() else { return }
            pause(3)
            event("home")
            XCUIDevice.shared.press(.home)
            // The script steps at 12 s from the clock's start, which came within a second of the launch: wait well past it.
            pause(14)
            event("front")
            app.activate()
            guard byID("chat.more").waitForExistence(timeout: 20) else { void("no chat.more 20 s after the return"); return }
            pause(3)
        case "follow":
            launch(script: Self.scripts[caseName]!, openChat: false)
            guard openFromList() else { return }
            guard waitStep(4, timeout: 40) else { void("the script never reached step 4"); return }
            pause(2)
        default:
            launch(script: Self.scripts[caseName]!, openChat: false)
            guard openFromList() else { return }
            pause(3)
        }
        dumpLog()
        event("end")
        app.terminate()
    }
}
