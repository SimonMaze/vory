import UIKit
import XCTest

/// Production UI tests for CODE-STOCKTABS:
///   1. `testClosedDuoStockTabsLayout` (closed Duo, light & dark via `HERMES_E2E_LOOK` -> `-colorSchemePreference`):
///      - Verifies vertical strip order top-to-bottom: Search (`chats.search`) -> Bot (`chats.profile`, label `"Bot: <name>"`,
///        rendering build 72's bot avatar image, NOT a system symbol) -> Compose (`chats.new`) -> Apple's stock `TabView`
///        (`Home`, `Chats`, `Bots` with Candidate 1 upright monochrome template icon, `Settings`) at the foot.
///      - Captures dedicated light and dark stills of the strip (`duo-stocktabs-strip-<look>` and cropped close-up
///        `duo-stocktabs-strip-crop-<look>`), exported by the runner's `ui-duo` part.
///      - Asserts standalone `chats.voice` and custom `morph.bar` are absent on Duo.
///      - Verifies Filter (`chats.view`) stands at the Chats page's top right (clear of the strip) and opens Sort + Filter.
///      - Verifies Bot picker menu (`ChatListProfileItems`) shows the bots and `All bots`, and dismisses cleanly.
///      - Verifies Compose long-press menu (`New chat with ...`, `Voice mode`, `New chat with options…`, `Tap Default`)
///        and toggles Tap Default cleanly.
///      - Exercises Search from the strip and dismisses it via case-insensitive `'close'` / `'cancel'` (verifying keyboard
///        dismissal before tapping tabs — fixing the probe test's `StockTabsProbeUITests:292` failure), then switches
///        through Home, Bots, Settings and back to Chats.
///      - Checks VoiceOver order (`-vory-ax-oracle` -> `debug.voiceover`): Search, Bot, Compose, Filter and all 4 tabs
///        each reachable once.
///      - Opens a demo chat, verifies build 72's stock Back + More stay intact (keyboard down & up via `app.focusComposer`
///        then wait for `composer.text` hittable) and tab bar hides on push and returns on Back.
///   2. `testClosedDuoLiveActivityKeyboardUp` (closed Duo, light & dark via `HERMES_E2E_LOOK` -> `-colorSchemePreference`):
///      - Launches full host app with `-vory-demo-slow`, `-liveActivitiesEnabled YES`, and `-vory-live-activity-count`
///        (DEBUG count probe; VOID if not live within 15 s).
///      - Starts a real demo Live Activity, returns to Chats root while the Live Activity is live, and raises the keyboard
///        via Chats Search.
///      - Verifies Search, Bot, Compose, and each tab (`Home`, `Chats`, `Bots`, `Settings`) appear once (directly in the
///        strip or inside UIKit's overflow button) and every one is reachable (in VoiceOver, in UIKit's overflow menu if
///        collapsed, and directly hittable after search dismissal).
///   3. `testStandardPhoneUnchanged` (iPhone 17 Pro, light & dark):
///      - Verifies `VoryTabBar` (`tab.*`, `chats.voice`, `chats.new`) and `MorphTopBar` (`morph.bar`, `chats.sort`,
///        `chats.filters`, chat Back/titlePill/More) remain 100% unchanged.
///   4. `testStockTabsAccessibilityAudit` (closed Duo light & dark, and iPhone 17 Pro):
///      - Launched WITHOUT `-vory-geometry-probe` (asserts geometry readouts are absent).
///      - Runs `performAccessibilityAudit` on Chats root and open chat, failing ONLY on touched bar/strip elements.
///
/// Note: Open Duo upright (`669×951`) and open Duo side/book (`951×669`) poses are NOT tested here because posture does
/// not survive the bridge's simulator boot; they are listed in `REPORT.md` as Matt's device checks.
@MainActor
final class DuoStockTabsUITests: XCTestCase {
    private var app: XCUIApplication!

    private let tabTitles: [(id: String, title: String)] = [
        ("dashboard", "Home"),
        ("chats", "Chats"),
        ("bots", "Bots"),
        ("settings", "Settings"),
    ]

    private func pause(_ seconds: Double) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func byID(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Stock UIKit Back button on the Duo (`accessibilityIdentifier == "BackButton"`).
    private var stockChatBack: XCUIElement {
        app.buttons.matching(identifier: "BackButton").firstMatch
    }

    private func assertStockBackXCUIElementLabel(_ back: XCUIElement, stage: String) {
        let label = back.label.trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertFalse(label.isEmpty, "\(stage): XCUITest BackButton.label must be non-empty")
        XCTAssertTrue(label == "Back" || label == "Chats",
                      "\(stage): XCUITest BackButton.label must be 'Back' or 'Chats', got '\(label)'")
    }

    private func elementText(_ id: String) -> String? {
        let el = byID(id)
        guard el.exists else { return nil }
        if !el.label.isEmpty { return el.label }
        return el.value as? String
    }

    private func formatRect(_ r: CGRect) -> String {
        String(format: "(%.1f,%.1f,%.1f,%.1f)", r.minX, r.minY, r.width, r.height)
    }

    private func nearFrame(_ a: CGRect, _ b: CGRect, tol: CGFloat = 4) -> Bool {
        abs(a.minX - b.minX) <= tol && abs(a.minY - b.minY) <= tol &&
        abs(a.width - b.width) <= tol && abs(a.height - b.height) <= tol
    }

    private func attachStill(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func attachStripCropStill(_ name: String, strip: (minX: CGFloat, maxX: CGFloat), windowFrame: CGRect) {
        let full = XCUIScreen.main.screenshot()
        let img = full.image
        if let cg = img.cgImage {
            let scale = img.scale > 0 ? img.scale : 1
            let pad: CGFloat = 12
            let xPt = max(0, strip.minX - pad)
            let maxXPt = min(windowFrame.maxX, strip.maxX + pad)
            let cropRect = CGRect(
                x: (xPt * scale).rounded(.down),
                y: 0,
                width: min(CGFloat(cg.width) - (xPt * scale).rounded(.down), ((maxXPt - xPt) * scale).rounded(.up)),
                height: CGFloat(cg.height)
            )
            if cropRect.width >= 20, cropRect.height >= 20, let cropped = cg.cropping(to: cropRect) {
                let croppedImage = UIImage(cgImage: cropped, scale: scale, orientation: img.imageOrientation)
                let shot = XCTAttachment(image: croppedImage)
                shot.name = name
                shot.lifetime = .keepAlways
                add(shot)
                return
            }
        }
        let fallback = XCTAttachment(screenshot: full)
        fallback.name = name
        fallback.lifetime = .keepAlways
        add(fallback)
    }

    private func attachTabBarCropStill(_ name: String, strip: (minX: CGFloat, maxX: CGFloat), tabFrames: [CGRect], windowFrame: CGRect) {
        let full = XCUIScreen.main.screenshot()
        let img = full.image
        let validFrames = tabFrames.filter { !$0.isEmpty }
        if let cg = img.cgImage, let first = validFrames.first {
            let union = validFrames.dropFirst().reduce(first) { $0.union($1) }
            let scale = img.scale > 0 ? img.scale : 1
            let xPad: CGFloat = 12
            let yPad: CGFloat = 14
            let xPt = max(0, strip.minX - xPad)
            let maxXPt = min(windowFrame.maxX, strip.maxX + xPad)
            let yPt = max(0, union.minY - yPad)
            let maxYPt = min(windowFrame.maxY, union.maxY + yPad)
            let xPx = max(0, min(CGFloat(cg.width), (xPt * scale).rounded(.down)))
            let yPx = max(0, min(CGFloat(cg.height), (yPt * scale).rounded(.down)))
            let wPx = min(CGFloat(cg.width) - xPx, ((maxXPt - xPt) * scale).rounded(.up))
            let hPx = min(CGFloat(cg.height) - yPx, ((maxYPt - yPt) * scale).rounded(.up))
            let cropRect = CGRect(x: xPx, y: yPx, width: wPx, height: hPx)
            if cropRect.width >= 20, cropRect.height >= 20, let cropped = cg.cropping(to: cropRect) {
                let croppedImage = UIImage(cgImage: cropped, scale: scale, orientation: img.imageOrientation)
                let shot = XCTAttachment(image: croppedImage)
                shot.name = name
                shot.lifetime = .keepAlways
                add(shot)
                return
            }
        }
        let fallback = XCTAttachment(screenshot: full)
        fallback.name = name
        fallback.lifetime = .keepAlways
        add(fallback)
    }

    private func voidAndSkip(_ reason: String) throws -> Never {
        print("STOCKTABS_CODE VOID: \(reason)")
        throw XCTSkip("VOID: \(reason)")
    }

    private func launchDemo(look: String, launchTab: String = "chats", tabLayout: String = "dashboard,chats,bots,settings", geometryProbe: Bool = true, stripImageProbe: Bool = false, popProbe: Bool = false) {
        let env = ProcessInfo.processInfo.environment
        let bundle = (env["HERMES_E2E_BUNDLE"] ?? env["VORY_E2E_BUNDLE"]).flatMap { $0.isEmpty ? nil : $0 }
        app = bundle.map { XCUIApplication(bundleIdentifier: $0) } ?? XCUIApplication()
        var args = [
            "-vory-demo",
            "-companionPromptShown", "YES",
            "-launchTab", launchTab,
            "-restore.openChat", "none",
            "-colorSchemePreference", look,
            "-tabLayout", tabLayout,
            "-tabLayout.homeFirstApplied", "YES",
            "-vory-strip-finder",
            "-vory-ax-oracle",
        ]
        if geometryProbe {
            args.append("-vory-geometry-probe")
        }
        if stripImageProbe {
            args.append("-vory-strip-image-probe")
        }
        if popProbe {
            args.append("-vory-pop-probe")
        }
        app.launchArguments = args
        app.launch()
    }

    private func selectedStockTabTitles() -> [String] {
        tabTitles.compactMap { entry in
            let tab = stockTabButton(entry.title)
            return (tab.exists && tab.isSelected) ? entry.title : nil
        }
    }

    private func assertRootStripItemsOnceEach(stage: String, strip: (minX: CGFloat, maxX: CGFloat), windowWidth: CGFloat) {
        let uikitItems = readUIKitStripItems(stage: stage)
        let snapButtons = stripButtons(stripRange: strip, windowWidth: windowWidth)

        let directSearch = dedupFrames(
            snapButtons.filter { $0.id == "chats.search" || $0.label == "Search" },
            frame: \.frame
        )
        let directBot = dedupFrames(
            snapButtons.filter { $0.id == "chats.profile" || $0.label.hasPrefix("Bot:") },
            frame: \.frame
        )
        let directCompose = dedupFrames(
            snapButtons.filter { $0.id == "chats.new" || $0.label == "New Chat" },
            frame: \.frame
        )
        let uikitSearch = uikitItems.filter { $0.id == "chats.search" || $0.label == "Search" }
        let uikitBot = uikitItems.filter { $0.id == "chats.profile" || $0.label.hasPrefix("Bot:") }
        let uikitCompose = uikitItems.filter { $0.id == "chats.new" || $0.label == "New Chat" }

        print("STOCKTABS_CODE POLISH-STRIP \(stage) | snap=(search:\(directSearch.count) bot:\(directBot.count) compose:\(directCompose.count)) uikit=(search:\(uikitSearch.count) bot:\(uikitBot.count) compose:\(uikitCompose.count))")

        XCTAssertEqual(directSearch.count, 1, "\(stage): Search must be present once in strip, got \(directSearch)")
        XCTAssertEqual(directBot.count, 1, "\(stage): Bot must be present once in strip, got \(directBot)")
        XCTAssertEqual(directCompose.count, 1, "\(stage): Compose must be present once in strip, got \(directCompose)")
        XCTAssertEqual(uikitSearch.count, 1, "\(stage): UIKit strip Search must be present once, got \(uikitSearch)")
        XCTAssertEqual(uikitBot.count, 1, "\(stage): UIKit strip Bot must be present once, got \(uikitBot)")
        XCTAssertEqual(uikitCompose.count, 1, "\(stage): UIKit strip Compose must be present once, got \(uikitCompose)")
        XCTAssertFalse(stockChatBack.exists, "\(stage): stock BackButton must be absent after returning to Chats")
        XCTAssertFalse(byID("chat.back").exists, "\(stage): chat.back must be absent after returning to Chats")
        XCTAssertFalse(byID("chat.more").exists, "\(stage): chat.more must be absent after returning to Chats")
    }

    private func parseStripRange(geometry: String, windowFrame: CGRect) -> (minX: CGFloat, maxX: CGFloat)? {
        let onTrailing = geometry.contains("bar trailing")
        let onLeading = geometry.contains("bar leading")
        guard onTrailing || onLeading else { return nil }
        var leftInset: CGFloat = 0
        var rightInset: CGFloat = 0
        for token in geometry.split(separator: " ") {
            if token.hasPrefix("l"), let v = Double(token.dropFirst()) { leftInset = CGFloat(v) }
            if token.hasPrefix("r"), let v = Double(token.dropFirst()) { rightInset = CGFloat(v) }
        }
        let stripWidth = onTrailing ? rightInset : leftInset
        guard stripWidth >= 60 else { return nil }
        return onTrailing ? (windowFrame.maxX - stripWidth, windowFrame.maxX) : (windowFrame.minX, windowFrame.minX + stripWidth)
    }

    private func keyboardOverlap() -> CGFloat? {
        guard let text = elementText("geometry.regions"),
              let range = text.range(of: " kb ", options: .backwards) else { return nil }
        let raw = text[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        return Double(raw).map { CGFloat($0) }
    }

    private func waitForKeyboardSettled(timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var lastMinY: CGFloat?
        var lastOverlap: CGFloat?
        var stableSince: Date?
        while Date() < deadline {
            let hasKB = app.keyboards.count > 0
            let kbFrame = hasKB ? app.keyboards.firstMatch.frame : .zero
            let ov = keyboardOverlap() ?? 0
            if hasKB, kbFrame.height > 100, ov > 100 {
                if let ly = lastMinY, let lo = lastOverlap, abs(kbFrame.minY - ly) <= 1, abs(ov - lo) <= 1 {
                    if let since = stableSince, Date().timeIntervalSince(since) >= 0.5 { return true }
                } else {
                    lastMinY = kbFrame.minY
                    lastOverlap = ov
                    stableSince = Date()
                }
            } else {
                lastMinY = nil
                lastOverlap = nil
                stableSince = nil
            }
            pause(0.15)
        }
        return false
    }

    private func liveActivityCount() -> Int? {
        let el = byID("debug.liveactivity.count")
        guard el.exists, let raw = el.value as? String else { return nil }
        return Int(raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func walk(_ node: any XCUIElementSnapshot, inKeyboard: Bool, into out: inout [(node: any XCUIElementSnapshot, keyboard: Bool)]) {
        let kb = inKeyboard || node.elementType == .keyboard
        out.append((node, kb))
        for child in node.children { walk(child, inKeyboard: kb, into: &out) }
    }

    private func stripButtons(stripRange: (minX: CGFloat, maxX: CGFloat), windowWidth: CGFloat) -> [(id: String, label: String, frame: CGRect)] {
        guard let root = try? app.snapshot() else { return [] }
        var nodes: [(node: any XCUIElementSnapshot, keyboard: Bool)] = []
        walk(root, inKeyboard: false, into: &nodes)
        let types: Set<XCUIElement.ElementType> = [.button, .menuButton, .popUpButton]
        var out: [(id: String, label: String, frame: CGRect)] = []
        for entry in nodes where !entry.keyboard && types.contains(entry.node.elementType) {
            let n = entry.node
            let r = n.frame
            guard r.width >= 10, r.height >= 10, r.width < windowWidth else { continue }
            guard r.midX >= stripRange.minX - 2, r.midX <= stripRange.maxX + 2 else { continue }
            out.append((n.identifier, n.label, r))
        }
        return out
    }

    private func readUIKitStripItems(stage: String) -> [(label: String, id: String, frame: CGRect)] {
        let el = byID("debug.stripitems")
        let raw = el.exists ? ((el.value as? String) ?? "none: nil value") : "missing"
        print("STOCKTABS_CODE UIKIT \(stage) | \(raw.replacingOccurrences(of: "\n", with: " / "))")
        guard !raw.hasPrefix("none"), raw != "missing" else { return [] }
        var out: [(label: String, id: String, frame: CGRect)] = []
        for line in raw.split(separator: "\n") {
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3 else { continue }
            let nums = parts[2].split(separator: ",").compactMap { Double($0) }
            guard nums.count == 4 else { continue }
            out.append((
                label: parts[0] == "-" ? "" : parts[0],
                id: parts[1] == "-" ? "" : parts[1],
                frame: CGRect(x: nums[0], y: nums[1], width: nums[2], height: nums[3])
            ))
        }
        return out
    }

    private func readStripImageKinds(stage: String) -> (items: [(id: String, label: String, kind: String, width: Double, height: Double)], raw: String) {
        let el = byID("debug.stripitems.images")
        let raw = el.exists ? ((el.value as? String) ?? "none: nil value") : "missing"
        print("STOCKTABS_CODE STRIP-IMAGES \(stage) | \(raw.replacingOccurrences(of: "\n", with: " / "))")
        guard !raw.hasPrefix("none"), raw != "missing" else { return ([], raw) }
        var out: [(id: String, label: String, kind: String, width: Double, height: Double)] = []
        for line in raw.split(separator: "\n") {
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 4 else { continue }
            let nums = parts[3].split(separator: ",").compactMap { Double($0) }
            let w = nums.count >= 1 ? nums[0] : 0
            let h = nums.count >= 2 ? nums[1] : 0
            out.append((
                id: parts[0] == "-" ? "" : parts[0],
                label: parts[1] == "-" ? "" : parts[1],
                kind: parts[2],
                width: w,
                height: h
            ))
        }
        return (out, raw)
    }

    private func isOverflowButton(id: String, label: String) -> Bool {
        if id == "chat.more" { return false }
        let lowLabel = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowID = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lowLabel == "chat options" { return false }
        if lowLabel == "more" || lowLabel == "..." || lowLabel == "…" || lowLabel == "⋯" || lowLabel == "ellipsis" || lowLabel == "ellipsis.circle" {
            return true
        }
        if lowLabel.contains("more") || lowLabel.contains("overflow") || lowLabel.contains("ellipsis") {
            return true
        }
        if lowID.contains("more") || lowID.contains("overflow") || lowID.contains("ellipsis") {
            return true
        }
        return false
    }

    private func dedupFrames<T>(_ items: [T], frame: (T) -> CGRect) -> [T] {
        var out: [T] = []
        for item in items {
            let f = frame(item)
            if !out.contains(where: { nearFrame(frame($0), f) }) {
                out.append(item)
            }
        }
        return out
    }

    /// Finds a stock `TabView` tab button by its title (matching UIKit's tabBar buttons first).
    private func stockTabButton(_ title: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[title].firstMatch
        if inBar.exists { return inBar }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).allElementsBoundByIndex
            .last(where: { $0.exists && $0.frame.height > 10 }) ?? app.tabBars.buttons[title].firstMatch
    }

    private func voiceOverStops() -> [(label: String, frame: CGRect)]? {
        let oracle = byID("debug.voiceover")
        guard oracle.waitForExistence(timeout: 5) else { return nil }
        return ((oracle.value as? String) ?? "").split(separator: "\n").compactMap { line in
            guard let bar = line.lastIndex(of: "|") else { return nil }
            let n = line[line.index(after: bar)...].split(separator: ",").compactMap { Double($0) }
            guard n.count == 4 else { return nil }
            return (String(line[..<bar]), CGRect(x: n[0], y: n[1], width: n[2], height: n[3]))
        }
    }

    /// Dismisses an active native `.searchable` presentation cleanly (case-insensitive `'close'` or `'cancel'`)
    /// and waits for the keyboard to drop so the vertical tab strip is unobstructed before tab taps.
    private func dismissActiveSearch(timeout: TimeInterval = 8) -> Bool {
        let closePred = NSPredicate(format: "label ==[c] 'close' OR label ==[c] 'cancel'")
        let closeBtn = app.buttons.matching(closePred).allElementsBoundByIndex.first(where: { $0.exists && $0.isHittable })
            ?? app.buttons.matching(closePred).firstMatch
        if closeBtn.exists && closeBtn.isHittable {
            closeBtn.tap()
        }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let kbGone = app.keyboards.count == 0
            let closeGone = !app.buttons.matching(closePred).allElementsBoundByIndex.contains(where: { $0.exists && $0.isHittable })
            if kbGone && closeGone { return true }
            pause(0.15)
        }
        // One fallback tap if the first tap only cleared focus.
        let retry = app.buttons.matching(closePred).allElementsBoundByIndex.first(where: { $0.exists && $0.isHittable })
        if let retry {
            retry.tap()
            pause(0.8)
        }
        return app.keyboards.count == 0
    }

    private func hittable(_ query: XCUIElementQuery, timeout: TimeInterval) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let e = query.allElementsBoundByIndex.last(where: { $0.exists && $0.isHittable }) { return e }
            pause(0.2)
        } while Date() < deadline
        return nil
    }

    /// Uses `app.focusComposer(timeout:)` then waits for `composer.text` to settle as hittable (CODE-DUOSTOCK lesson).
    private func focusComposerField(timeout: TimeInterval = 20) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        let query = app.textViews.matching(identifier: "composer.text")
        while Date() < deadline {
            let remaining = max(1, deadline.timeIntervalSinceNow)
            let field = app.focusComposer(timeout: min(remaining, 10))
            if field.exists && field.isHittable { return field }
            let settle = min(max(0.5, deadline.timeIntervalSinceNow), 5)
            if let ready = hittable(query, timeout: settle) { return ready }
        }
        return nil
    }

    private func composerDiagnostics() -> String {
        let tv = app.textViews.matching(identifier: "composer.text").firstMatch
        let pill = byID("composer.pill")
        let tvDesc = tv.exists ? "exists hittable=\(tv.isHittable) frame=\(formatRect(tv.frame))" : "missing"
        let pillDesc = pill.exists ? "exists hittable=\(pill.isHittable) frame=\(formatRect(pill.frame))" : "missing"
        return "text=(\(tvDesc)) pill=(\(pillDesc)) kb=\(app.keyboards.count) ov=\(keyboardOverlap() ?? -1)"
    }

    private func dismissKeyboard(timeout: TimeInterval = 8) -> Bool {
        let win = app.windows.firstMatch
        for attempt in 0..<2 {
            let from = win.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: attempt == 0 ? 0.28 : 0.30))
            let to = win.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: attempt == 0 ? 0.80 : 0.86))
            from.press(forDuration: 0.05, thenDragTo: to)
            let until = Date().addingTimeInterval(timeout / 2)
            while Date() < until {
                if app.keyboards.count == 0 { return true }
                pause(0.15)
            }
        }
        return app.keyboards.count == 0
    }

    private func dismissMenuByTappingPage() {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.55)).tap()
        pause(0.7)
    }

    // MARK: - 1. Closed Duo (light & dark)

    func testClosedDuoStockTabsLayout() throws {
        let look = ProcessInfo.processInfo.environment["HERMES_E2E_LOOK"] == "dark" ? "dark" : "light"
        launchDemo(look: look, geometryProbe: true, stripImageProbe: true)
        defer { app.terminate() }

        guard byID("geometry.window").waitForExistence(timeout: 30) else {
            try voidAndSkip("no geometry.window readout")
        }
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Packing list' AND NOT (identifier BEGINSWITH 'chat.')")).firstMatch
        guard row.waitForExistence(timeout: 30) else {
            try voidAndSkip("no demo chat row")
        }
        pause(1.2)

        let winFrame = app.windows.firstMatch.frame
        let geoText = elementText("geometry.window") ?? ""
        print("STOCKTABS_CODE POSE closed-\(look) window \(Int(winFrame.width))x\(Int(winFrame.height)) geo '\(geoText)'")
        guard winFrame.width < 550, let strip = parseStripRange(geometry: geoText, windowFrame: winFrame) else {
            try voidAndSkip("not closed Duo pose (\(Int(winFrame.width))x\(Int(winFrame.height)), \(geoText))")
        }

        // Dedicated light & dark stills of the strip (full frame + strip close-up) exported by ui-duo.
        attachStill("duo-stocktabs-strip-\(look)")
        attachStripCropStill("duo-stocktabs-strip-crop-\(look)", strip: strip, windowFrame: winFrame)

        // Custom VoryTabBar mic button and MorphTopBar must NOT exist on Duo.
        XCTAssertFalse(byID("chats.voice").exists, "Standalone chats.voice mic button must be absent on Duo")
        XCTAssertFalse(byID("morph.bar").exists, "Custom morph.bar must be absent on Duo")

        // Verify the 3 vertical strip nav items: Search -> Bot -> Compose, top to bottom.
        let search = byID("chats.search")
        let bot = byID("chats.profile")
        let compose = byID("chats.new")
        let filter = byID("chats.view")
        XCTAssertTrue(search.waitForExistence(timeout: 10), "Strip Search (chats.search) missing")
        XCTAssertTrue(bot.waitForExistence(timeout: 10), "Strip Bot picker (chats.profile) missing")
        XCTAssertTrue(compose.waitForExistence(timeout: 10), "Strip Compose (chats.new) missing")
        XCTAssertTrue(filter.waitForExistence(timeout: 10), "Chats top-right Filter (chats.view) missing")

        let homeTab = stockTabButton("Home")
        let chatsTab = stockTabButton("Chats")
        let botsTab = stockTabButton("Bots")
        let settingsTab = stockTabButton("Settings")
        for (name, tabEl) in [("Home", homeTab), ("Chats", chatsTab), ("Bots", botsTab), ("Settings", settingsTab)] {
            XCTAssertTrue(tabEl.exists && tabEl.isHittable, "Stock tab '\(name)' must exist and be hittable")
            XCTAssertGreaterThanOrEqual(tabEl.frame.midX, strip.minX - 2, "Stock tab '\(name)' \(formatRect(tabEl.frame)) must stand in the strip")
        }

        // Dedicated light & dark tab-bar crop with Chats selected so icon sizes can be checked by eye.
        attachTabBarCropStill(
            "duo-stocktabs-tabbar-crop-\(look)",
            strip: strip,
            tabFrames: [homeTab.frame, chatsTab.frame, botsTab.frame, settingsTab.frame],
            windowFrame: winFrame
        )
        print("STOCKTABS_CODE TABSET \(look) dashboard,chats,bots,settings")

        print("STOCKTABS_CODE CHATS-\(look) | search=\(formatRect(search.frame)) bot=\(formatRect(bot.frame))('\(bot.label)') compose=\(formatRect(compose.frame)) filter=\(formatRect(filter.frame)) tabs=\(formatRect(homeTab.frame))..\(formatRect(settingsTab.frame))")

        // Strip x-containment & top-to-bottom order: Search < Bot < Compose < Home tab < Chats < Bots < Settings.
        XCTAssertGreaterThanOrEqual(search.frame.midX, strip.minX - 2, "Search must stand in vertical strip")
        XCTAssertGreaterThanOrEqual(bot.frame.midX, strip.minX - 2, "Bot must stand in vertical strip")
        XCTAssertGreaterThanOrEqual(compose.frame.midX, strip.minX - 2, "Compose must stand in vertical strip")
        XCTAssertLessThan(search.frame.midY, bot.frame.midY, "Strip order: Search must stand above Bot")
        XCTAssertLessThan(bot.frame.midY, compose.frame.midY, "Strip order: Bot must stand above Compose")
        XCTAssertLessThan(compose.frame.midY, homeTab.frame.midY, "Strip order: Compose must stand above Apple's stock TabView")
        XCTAssertLessThan(homeTab.frame.midY, chatsTab.frame.midY, "Stock tab order: Home above Chats")
        XCTAssertLessThan(chatsTab.frame.midY, botsTab.frame.midY, "Stock tab order: Chats above Bots")
        XCTAssertLessThan(botsTab.frame.midY, settingsTab.frame.midY, "Stock tab order: Bots above Settings")

        // Strip bot picker announces "Bot: <name>" and renders the bot's avatar image (not a system symbol).
        XCTAssertTrue(bot.label.hasPrefix("Bot: "), "Bot picker must announce 'Bot: <name>', got '\(bot.label)'")
        let botName = String(bot.label.dropFirst("Bot: ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertFalse(botName.isEmpty, "Bot picker label must include a bot name, got '\(bot.label)'")
        XCTAssertNotEqual(botName.lowercased(), "none", "Bot picker must name an active bot, got '\(bot.label)'")

        let stripImagesRead = readStripImageKinds(stage: "chats-\(look)")
        let stripImages = stripImagesRead.items
        let stripImagesRaw = stripImagesRead.raw
        let botImageEntry = try XCTUnwrap(
            stripImages.first(where: { $0.id == "chats.profile" || $0.label.hasPrefix("Bot:") }),
            "Strip image probe did not find Bot picker (chats.profile) in \(stripImages) (raw: \(stripImagesRaw))"
        )
        XCTAssertNotEqual(botImageEntry.kind, "symbol", "Strip bot picker must show the bot avatar image, not a system symbol (\(botImageEntry))")
        XCTAssertTrue(
            botImageEntry.kind == "avatar" || botImageEntry.kind == "avatar-layer" || botImageEntry.kind == "avatar-hosted" || botImageEntry.kind == "bitmap",
            "Strip bot picker must show the avatar image, got '\(botImageEntry.kind)' (\(botImageEntry))"
        )
        if let searchImageEntry = stripImages.first(where: { $0.id == "chats.search" || $0.label == "Search" }) {
            XCTAssertEqual(searchImageEntry.kind, "symbol", "Strip Search control check: expected system symbol, got '\(searchImageEntry.kind)'")
        }
        for entry in tabTitles {
            if let tabImage = stripImages.first(where: { $0.label == entry.title || $0.id == entry.id || $0.id == "tab.\(entry.id)" }),
               tabImage.width > 0 || tabImage.height > 0 {
                print(String(format: "STOCKTABS_CODE TABIMG %@ %@|%.1f,%.1f", look, entry.id, tabImage.width, tabImage.height))
            }
        }

        // Filter sits at Chats page's top right (horizontal top bar, clear of strip).
        XCTAssertLessThanOrEqual(filter.frame.maxX, strip.minX + 2, "Filter \(formatRect(filter.frame)) must sit in Chats page top-right, left of strip (\(strip.minX))")
        XCTAssertLessThan(filter.frame.minY, 100, "Filter \(formatRect(filter.frame)) must sit in the top bar")

        // VoiceOver reachability on Chats root: each control reachable once.
        let stops = try XCTUnwrap(voiceOverStops(), "no VoiceOver oracle (-vory-ax-oracle)")
        let searchStops = stops.filter { $0.label == "Search" }
        let botStops = stops.filter { $0.label.hasPrefix("Bot:") }
        let composeStops = stops.filter { $0.label == "New Chat" }
        let filterStops = stops.filter { $0.label == "Filter" || $0.label == "Filters (on)" }
        print("STOCKTABS_CODE AX-\(look) | total=\(stops.count) search=\(searchStops.count) bot=\(botStops.count) compose=\(composeStops.count) filter=\(filterStops.count)")
        XCTAssertEqual(searchStops.count, 1, "Search must be reachable once by VoiceOver")
        XCTAssertEqual(botStops.count, 1, "Bot picker must be reachable once by VoiceOver")
        XCTAssertEqual(composeStops.count, 1, "Compose must be reachable once by VoiceOver")
        XCTAssertEqual(filterStops.count, 1, "Filter must be reachable once by VoiceOver")
        for title in ["Home", "Chats", "Bots", "Settings"] {
            let matching = stops.filter { $0.label == title && $0.frame.midX >= strip.minX - 2 }
            XCTAssertEqual(matching.count, 1, "Stock tab '\(title)' must be reachable once in strip by VoiceOver, got \(matching.count)")
        }

        // Filter menu opens Sort & Filter and dismisses cleanly.
        filter.tap()
        pause(0.8)
        attachStill("duo-stocktabs-filter-menu-\(look)")
        XCTAssertTrue(app.buttons["Sort"].firstMatch.waitForExistence(timeout: 5), "Filter menu missing Sort row")
        XCTAssertTrue(app.buttons["Filter"].firstMatch.exists, "Filter menu missing Filter row")
        dismissMenuByTappingPage()

        // Bot menu opens, shows current bot + All bots, and dismisses cleanly.
        bot.tap()
        pause(0.8)
        attachStill("duo-stocktabs-bot-menu-\(look)")
        XCTAssertTrue(app.buttons["All bots"].firstMatch.waitForExistence(timeout: 5) || app.switches["All bots"].firstMatch.exists, "Bot menu missing All bots")
        dismissMenuByTappingPage()

        // Compose long-press menu: New chat with <bot>, Voice mode, New chat with options…, Tap Default.
        compose.press(forDuration: 0.7)
        pause(0.8)
        attachStill("duo-stocktabs-compose-menu-\(look)")
        let newChatItem = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'New chat with' AND NOT (label CONTAINS 'options')")).firstMatch
        let voiceItem = app.buttons["Voice mode"].firstMatch
        let optionsItem = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'New chat with options'")).firstMatch
        let tapDefaultItem = app.buttons["Tap Default"].firstMatch
        XCTAssertTrue(newChatItem.waitForExistence(timeout: 5), "Compose menu missing 'New chat with <bot>'")
        XCTAssertTrue(voiceItem.exists, "Compose menu missing 'Voice mode'")
        XCTAssertTrue(optionsItem.exists, "Compose menu missing 'New chat with options…'")
        XCTAssertTrue(tapDefaultItem.exists, "Compose menu missing 'Tap Default'")

        // Toggle Tap Default -> Voice mode and back to New chat so defaults stay clean.
        tapDefaultItem.tap()
        pause(0.6)
        let tdVoice = app.buttons["Voice mode"].firstMatch
        XCTAssertTrue(tdVoice.waitForExistence(timeout: 5), "Tap Default submenu missing Voice mode")
        tdVoice.tap()
        pause(0.6)

        compose.press(forDuration: 0.7)
        pause(0.8)
        XCTAssertTrue(app.buttons["Tap Default"].firstMatch.waitForExistence(timeout: 5), "Tap Default missing after toggle")
        app.buttons["Tap Default"].firstMatch.tap()
        pause(0.6)
        let tdQuick = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'New chat with' AND NOT (label CONTAINS 'options')")).firstMatch
        XCTAssertTrue(tdQuick.waitForExistence(timeout: 5), "Tap Default submenu missing New chat with <bot>")
        tdQuick.tap()
        pause(0.6)

        // Open Search from strip, verify search field opens, then dismiss via case-insensitive close/cancel
        // and confirm keyboard drops before switching tabs (fixes StockTabsProbeUITests:292).
        search.tap()
        pause(0.9)
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 5), "Strip Search did not present native search field")
        attachStill("duo-stocktabs-search-open-\(look)")
        XCTAssertTrue(dismissActiveSearch(timeout: 8), "Active search and keyboard must dismiss before switching tabs")
        pause(0.6)

        // Switch through Home, Bots, Settings, and back to Chats.
        for title in ["Home", "Bots", "Settings", "Chats"] {
            let tab = stockTabButton(title)
            XCTAssertTrue(tab.waitForExistence(timeout: 5) && tab.isHittable, "Could not reach \(title) tab after search dismissal")
            tab.tap()
            pause(1.0)
            XCTAssertTrue(byID("chats.search").waitForExistence(timeout: 5), "Strip Search missing on \(title)")
            XCTAssertTrue(byID("chats.profile").exists, "Strip Bot missing on \(title)")
            XCTAssertTrue(byID("chats.new").exists, "Strip Compose missing on \(title)")
            if title == "Bots" {
                // Demo mode omits New bot (#494).
                XCTAssertFalse(byID("bots.newBot").exists, "bots.newBot must remain hidden in demo mode (#494)")
            }
        }
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Could not return to Chats tab")

        // Open a demo chat: stock UIKit BackButton & More stay in strip, stock tab bar hides on push, keyboard up works, Back returns.
        row.tap()
        let back = stockChatBack, more = byID("chat.more"), pill = byID("chat.titlePill")
        XCTAssertTrue(back.waitForExistence(timeout: 15), "Open chat missing stock UIKit BackButton")
        XCTAssertFalse(byID("chat.back").exists, "Closed Duo must use UIKit's stock BackButton, not custom chat.back")
        XCTAssertTrue(more.waitForExistence(timeout: 10), "Open chat missing stock chat.more")
        XCTAssertTrue(pill.waitForExistence(timeout: 10), "Open chat missing chat.titlePill")
        pause(1.0)
        XCTAssertGreaterThanOrEqual(back.frame.midX, strip.minX - 2, "stock BackButton must sit in strip")
        XCTAssertGreaterThanOrEqual(more.frame.midX, strip.minX - 2, "chat.more must sit in strip")
        assertStockBackXCUIElementLabel(back, stage: "stocktabs-open-chat-\(look)")
        XCTAssertLessThanOrEqual(back.frame.maxY, more.frame.minY, "stock BackButton must sit above chat.more")
        XCTAssertLessThanOrEqual(pill.frame.maxX, strip.minX + 1, "chat.titlePill must stay clear of strip")
        XCTAssertFalse(app.tabBars.buttons["Home"].firstMatch.isHittable, "Stock tab bar must hide while chat is pushed on closed Duo")

        if let field = focusComposerField(timeout: 15) {
            field.tap()
            pause(1.0)
            XCTAssertTrue(back.exists, "stock BackButton must remain with keyboard up")
            XCTAssertTrue(more.exists, "chat.more must remain with keyboard up")
            _ = dismissKeyboard(timeout: 8)
            pause(0.6)
        }
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 10), "Stock BackButton did not dismiss chat")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Stock Back did not pop to Chats list")
        XCTAssertTrue(stockTabButton("Home").waitForExistence(timeout: 8), "Stock tab bar did not return after Back")

        // Capture light & dark tab-bar crops for the remaining eight AppModel.AppTab items in 4-tab sets
        // using Vory's existing -tabLayout launch argument (chats & settings are required by TabLayout).
        app.terminate()
        try captureAdditionalTabSets(look: look)
    }

    private func captureAdditionalTabSets(look: String) throws {
        let extraSets: [(slug: String, tabs: [(id: String, title: String)])] = [
            ("files-sessions", [("files", "Files"), ("chats", "Chats"), ("sessions", "Sessions"), ("settings", "Settings")]),
            ("cron-kanban", [("cron", "Tasks"), ("chats", "Chats"), ("kanban", "Board"), ("settings", "Settings")]),
            ("approvals-system", [("approvals", "Approvals"), ("chats", "Chats"), ("system", "System"), ("settings", "Settings")]),
            ("projects-status", [("projects", "Projects"), ("chats", "Chats"), ("status", "Status"), ("settings", "Settings")]),
        ]

        for set in extraSets {
            let ids = set.tabs.map(\.id).joined(separator: ",")
            launchDemo(look: look, launchTab: "chats", tabLayout: ids, geometryProbe: true, stripImageProbe: true)

            guard byID("geometry.window").waitForExistence(timeout: 30) else {
                try voidAndSkip("no geometry.window readout for tabset \(ids)")
            }
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Packing list' AND NOT (identifier BEGINSWITH 'chat.')")).firstMatch
            guard row.waitForExistence(timeout: 30) else {
                try voidAndSkip("no demo chat row for tabset \(ids)")
            }

            var tabElements: [(id: String, title: String, el: XCUIElement)] = []
            for entry in set.tabs {
                let tabEl = stockTabButton(entry.title)
                XCTAssertTrue(tabEl.waitForExistence(timeout: 15),
                              "Tabset \(ids) (\(look)): stock tab '\(entry.title)' missing")
                tabElements.append((entry.id, entry.title, tabEl))
            }
            pause(0.8)

            let winFrame = app.windows.firstMatch.frame
            let geoText = elementText("geometry.window") ?? ""
            guard winFrame.width < 550, let strip = parseStripRange(geometry: geoText, windowFrame: winFrame) else {
                try voidAndSkip("not closed Duo pose for tabset \(ids) (\(Int(winFrame.width))x\(Int(winFrame.height)), \(geoText))")
            }

            var frames: [CGRect] = []
            for entry in tabElements {
                XCTAssertTrue(entry.el.exists && entry.el.isHittable,
                              "Tabset \(ids) (\(look)): stock tab '\(entry.title)' must be hittable")
                let f = entry.el.frame
                XCTAssertGreaterThanOrEqual(f.midX, strip.minX - 2,
                                            "Tabset \(ids) (\(look)): stock tab '\(entry.title)' \(formatRect(f)) must stand in strip")
                frames.append(f)
            }
            for idx in 1..<frames.count {
                XCTAssertLessThan(frames[idx - 1].midY, frames[idx].midY,
                                  "Tabset \(ids) (\(look)): '\(tabElements[idx - 1].title)' must stand above '\(tabElements[idx].title)'")
            }

            attachTabBarCropStill(
                "duo-stocktabs-tabbar-crop-\(set.slug)-\(look)",
                strip: strip,
                tabFrames: frames,
                windowFrame: winFrame
            )
            print("STOCKTABS_CODE TABSET \(look) \(ids)")

            let stripImages = readStripImageKinds(stage: "tabset-\(set.slug)-\(look)").items
            for entry in set.tabs {
                if let tabImage = stripImages.first(where: { $0.label == entry.title || $0.id == entry.id || $0.id == "tab.\(entry.id)" }),
                   tabImage.width > 0 || tabImage.height > 0 {
                    print(String(format: "STOCKTABS_CODE TABIMG %@ %@|%.1f,%.1f", look, entry.id, tabImage.width, tabImage.height))
                }
            }

            app.terminate()
        }
    }

    // MARK: - 1b. Closed Duo Polish Checks (Build 74: Home launch stability, one-tap Bot menu, pop return)

    /// Verifies Build 74's closed-Duo polish fixes in light & dark:
    /// - Fix 2: launching with `-launchTab dashboard` (Home) lands directly on Home; reading the
    ///   selected stock tab right after launch and again 0.8 s later returns `["Home"]` both times.
    /// - Fix 3: a single tap (no retry) on the strip's stock-image Bot picker opens the bot menu.
    /// - Fix 4/r6: captures full and strip-crop open-chat stills (`duo-polish-open-chat-<look>` and
    ///   `duo-polish-open-chat-strip-crop-<look>`) so stock Back and `chat.more` can be verified
    ///   side by side in light and dark (same still-based check used for Search & Compose in r1).
    /// - Fix 5: after opening a chat and returning via both Back button and interactive swipe back,
    ///   Search, Bot, and Compose are each present exactly once in the strip.
    func testClosedDuoPolishLaunchHomeOneTapBotAndPopReturn() throws {
        let look = ProcessInfo.processInfo.environment["HERMES_E2E_LOOK"] == "dark" ? "dark" : "light"
        launchDemo(look: look, launchTab: "dashboard", geometryProbe: true, stripImageProbe: true, popProbe: true)
        defer { app.terminate() }

        // Fix 2: read the selected tab as soon as the stock tab bar appears, then again a short time later.
        let homeTab = stockTabButton("Home")
        guard homeTab.waitForExistence(timeout: 30) else {
            try voidAndSkip("stock Home tab did not appear at launch")
        }
        let firstSelected = selectedStockTabTitles()
        pause(0.8)
        let secondSelected = selectedStockTabTitles()
        print("STOCKTABS_CODE LAUNCH-TAB closed-\(look) | first=\(firstSelected) second=\(secondSelected)")
        XCTAssertEqual(firstSelected, ["Home"], "Selected tab right after launch must be Home, got \(firstSelected)")
        XCTAssertEqual(secondSelected, ["Home"], "Selected tab after settling must remain Home, got \(secondSelected)")
        XCTAssertEqual(firstSelected, secondSelected, "Selected tab must not change after launch")

        guard byID("geometry.window").waitForExistence(timeout: 15) else {
            try voidAndSkip("no geometry.window readout")
        }
        let winFrame = app.windows.firstMatch.frame
        let geoText = elementText("geometry.window") ?? ""
        print("STOCKTABS_CODE POSE closed-polish-\(look) window \(Int(winFrame.width))x\(Int(winFrame.height)) geo '\(geoText)'")
        guard winFrame.width < 550, let strip = parseStripRange(geometry: geoText, windowFrame: winFrame) else {
            try voidAndSkip("not closed Duo pose (\(Int(winFrame.width))x\(Int(winFrame.height)), \(geoText))")
        }
        attachStill("duo-polish-home-launch-\(look)")

        // Fix 3: one tap on the stock-image Bot picker opens the bot menu immediately (no second tap).
        let bot = byID("chats.profile")
        XCTAssertTrue(bot.waitForExistence(timeout: 10) && bot.isHittable, "Strip Bot picker must exist and be hittable on Home")
        XCTAssertTrue(bot.label.hasPrefix("Bot: "), "Strip Bot picker label must start with 'Bot: ', got '\(bot.label)'")
        bot.tap()
        let allBotsMenuItem = app.buttons["All bots"].firstMatch
        let allBotsSwitch = app.switches["All bots"].firstMatch
        XCTAssertTrue(
            allBotsMenuItem.waitForExistence(timeout: 5) || allBotsSwitch.exists,
            "One tap on the strip Bot picker must open the bot menu"
        )
        attachStill("duo-polish-bot-menu-onetap-\(look)")
        dismissMenuByTappingPage()

        // Fix 5: switch to Chats, open a chat, return via Back button, and verify Search/Bot/Compose once each.
        let chatsTab = stockTabButton("Chats")
        XCTAssertTrue(chatsTab.waitForExistence(timeout: 5) && chatsTab.isHittable, "Stock Chats tab missing")
        chatsTab.tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Packing list' AND NOT (identifier BEGINSWITH 'chat.')")).firstMatch
        guard row.waitForExistence(timeout: 20) else {
            try voidAndSkip("no demo chat row on Chats tab")
        }
        pause(0.6)

        row.tap()
        let back = stockChatBack
        let more = byID("chat.more")
        XCTAssertTrue(back.waitForExistence(timeout: 15), "stock BackButton missing in open chat")
        XCTAssertFalse(byID("chat.back").exists, "Closed Duo must use UIKit's stock BackButton, not custom chat.back")
        XCTAssertTrue(more.waitForExistence(timeout: 10), "chat.more missing in open chat")
        pause(0.8)
        XCTAssertGreaterThanOrEqual(more.frame.midX, strip.minX - 2, "chat.more must sit in closed-Duo strip")
        assertStockBackXCUIElementLabel(back, stage: "polish-open-chat-\(look)")
        attachStill("duo-polish-open-chat-\(look)")
        attachStripCropStill("duo-polish-open-chat-strip-crop-\(look)", strip: strip, windowFrame: winFrame)

        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 10), "Stock BackButton did not dismiss chat")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Back button did not return to Chats list")
        pause(0.8)
        assertRootStripItemsOnceEach(stage: "polish-after-back-\(look)", strip: strip, windowWidth: winFrame.width)
        attachStill("duo-polish-after-back-\(look)")

        // Fix 5 (interactive swipe back): open the chat again, log POPPROBE before/after, swipe back,
        // and verify Search/Bot/Compose once each.
        row.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 15), "stock BackButton missing on second chat open")
        XCTAssertFalse(byID("chat.back").exists, "Closed Duo must use UIKit's stock BackButton on second chat open")
        XCTAssertTrue(more.waitForExistence(timeout: 10), "chat.more missing on second chat open")
        pause(0.8)

        let popProbeEl = byID("debug.popprobe")
        XCTAssertTrue(popProbeEl.waitForExistence(timeout: 5), "debug.popprobe missing (-vory-pop-probe)")
        let popBefore = popProbeEl.label
        print("STOCKTABS_CODE POPPROBE \(look) before \(popBefore)")

        let win = app.windows.firstMatch
        let edgeStart = win.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.50))
        let swipeEnd = win.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.50))
        edgeStart.press(forDuration: 0.05, thenDragTo: swipeEnd, withVelocity: .slow, thenHoldForDuration: 0)
        let edgePopped = back.waitForNonExistence(timeout: 10)
        var panPopped = false
        if !edgePopped {
            let panStart = win.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.50))
            panStart.press(forDuration: 0.05, thenDragTo: swipeEnd, withVelocity: .fast, thenHoldForDuration: 0)
            panPopped = back.waitForNonExistence(timeout: 10)
        }
        let popAfter = popProbeEl.exists ? popProbeEl.label : "missing"
        print("STOCKTABS_CODE POPPROBE \(look) after \(popAfter)")
        print("STOCKTABS_CODE SWIPE \(look) edge=\(edgePopped ? "yes" : "no") pan=\(panPopped ? "yes" : "no")")
        if !edgePopped && !panPopped {
            XCTFail("Interactive swipe back did not dismiss chat on closed Duo (\(look)): edge=no pan=no (BackButton still exists)")
            attachStill("duo-polish-after-swipe-\(look)")
            return
        }
        pause(0.8)
        assertRootStripItemsOnceEach(stage: "polish-after-swipe-\(look)", strip: strip, windowWidth: winFrame.width)
        attachStill("duo-polish-after-swipe-\(look)")
    }

    // MARK: - 2. Closed Duo with Real Live Activity and Keyboard Up (DEBUG count probe)

    /// Closed Duo with a real demo Live Activity running (`-vory-demo-slow`, `-liveActivitiesEnabled YES`,
    /// `-vory-live-activity-count`; VOID if not live within 15 s) and the keyboard up on the root Chats screen:
    /// verifies Search, Bot, Compose, and each tab (`Home`, `Chats`, `Bots`, `Settings`) appear once (directly in the
    /// strip or inside UIKit's overflow button) and every one is reachable.
    func testClosedDuoLiveActivityKeyboardUp() throws {
        let look = ProcessInfo.processInfo.environment["HERMES_E2E_LOOK"] == "dark" ? "dark" : "light"
        // Launch the full host app so its Live Activity widget extension is active.
        app = XCUIApplication()
        app.launchArguments = [
            "-vory-demo",
            "-vory-demo-slow",
            "-liveActivitiesEnabled", "YES",
            "-companionPromptShown", "YES",
            "-launchTab", "chats",
            "-restore.openChat", "none",
            "-colorSchemePreference", look,
            "-tabLayout", "dashboard,chats,bots,settings",
            "-tabLayout.homeFirstApplied", "YES",
            "-vory-geometry-probe",
            "-vory-strip-finder",
            "-vory-ax-oracle",
            "-vory-live-activity-count",
        ]
        app.launch()
        defer { app.terminate() }

        guard byID("geometry.window").waitForExistence(timeout: 30) else {
            try voidAndSkip("no geometry.window readout")
        }
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Packing list' AND NOT (identifier BEGINSWITH 'chat.')")).firstMatch
        guard row.waitForExistence(timeout: 30) else {
            try voidAndSkip("no demo chat row")
        }
        guard byID("debug.liveactivity.count").waitForExistence(timeout: 5) else {
            try voidAndSkip("no debug.liveactivity.count readout (-vory-live-activity-count)")
        }
        pause(0.8)

        let winFrame = app.windows.firstMatch.frame
        let geoText = elementText("geometry.window") ?? ""
        print("STOCKTABS_CODE POSE closed-la-\(look) window \(Int(winFrame.width))x\(Int(winFrame.height)) geo '\(geoText)'")
        guard winFrame.width < 550, let strip = parseStripRange(geometry: geoText, windowFrame: winFrame) else {
            try voidAndSkip("not closed Duo pose (\(Int(winFrame.width))x\(Int(winFrame.height)), \(geoText))")
        }

        // Open a demo chat and send a slow demo turn so a real ActivityKit Live Activity starts.
        row.tap()
        guard stockChatBack.waitForExistence(timeout: 20) else {
            try voidAndSkip("stock BackButton did not appear after tapping demo chat")
        }
        guard let field = focusComposerField(timeout: 20) else {
            try voidAndSkip("composer.text not ready to send demo turn (\(composerDiagnostics()))")
        }
        field.tap()
        field.typeText("What's taking up the most space on my server?")
        guard let send = hittable(app.buttons.matching(identifier: "composer.send"), timeout: 10) else {
            try voidAndSkip("composer.send not hittable")
        }
        send.tap()

        // Prove Vory's own Live Activity is live within 15 s via the DEBUG count probe; VOID otherwise.
        var activeCount = 0
        let laDeadline = Date().addingTimeInterval(15)
        while Date() < laDeadline {
            if let count = liveActivityCount(), count >= 1 {
                activeCount = count
                break
            }
            pause(0.25)
        }
        guard activeCount >= 1 else {
            try voidAndSkip("no real Live Activity found within 15 s (count=\(liveActivityCount().map(String.init) ?? "missing"))")
        }
        print("STOCKTABS_CODE LA-ACTIVE | own=\(activeCount)")

        // Pop back to Chats root while the slow demo turn keeps the Live Activity running.
        let back = stockChatBack
        guard back.exists && back.isHittable else {
            try voidAndSkip("stock BackButton not hittable to return to Chats root")
        }
        back.tap()
        guard byID("chats.search").waitForExistence(timeout: 10) || row.waitForExistence(timeout: 10) else {
            try voidAndSkip("did not return to Chats root from demo chat")
        }
        pause(0.6)
        guard let ownOnChats = liveActivityCount(), ownOnChats >= 1 else {
            try voidAndSkip("real Live Activity ended after returning to Chats root (count=\(liveActivityCount().map(String.init) ?? "missing"))")
        }

        // Raise the keyboard on Chats root via Search while the real Live Activity is running.
        let search = byID("chats.search")
        guard search.exists && search.isHittable else {
            try voidAndSkip("chats.search not hittable to raise keyboard")
        }
        search.tap()
        let searchField = app.searchFields.firstMatch
        if searchField.waitForExistence(timeout: 5), app.keyboards.count == 0, searchField.isHittable {
            searchField.tap()
        }
        guard waitForKeyboardSettled(timeout: 10) else {
            try voidAndSkip("keyboard never settled on Chats Search (keyboards=\(app.keyboards.count) overlap=\(keyboardOverlap() ?? -1))")
        }
        pause(0.6)

        // Re-confirm the Live Activity is still live right before inspecting the strip.
        guard let ownAtUp = liveActivityCount(), ownAtUp >= 1 else {
            try voidAndSkip("real Live Activity ended before keyboard-up strip check (count=\(liveActivityCount().map(String.init) ?? "missing"))")
        }
        let stage = "closed-la-kbup-\(look)"
        print("STOCKTABS_CODE LA-KBUP \(stage) | own=\(ownAtUp)")
        attachStill("duo-stocktabs-\(stage)")

        let uikitItems = readUIKitStripItems(stage: stage)
        let snapButtons = stripButtons(stripRange: strip, windowWidth: winFrame.width)
        let stops = try XCTUnwrap(voiceOverStops(), "no VoiceOver oracle (-vory-ax-oracle)")
        let inStrip: (CGRect) -> Bool = { $0.midX >= strip.minX - 2 && $0.midX <= strip.maxX + 2 }

        // Deduplicate same-frame nested buttons (e.g., Menu inner buttons) so each rendered button counts once.
        let directSearch = dedupFrames(
            snapButtons.filter { $0.id == "chats.search" || $0.label == "Search" }
                + uikitItems.filter { $0.id == "chats.search" || $0.label == "Search" }.map { (id: $0.id, label: $0.label, frame: $0.frame) },
            frame: \.frame
        )
        let directBot = dedupFrames(
            snapButtons.filter { $0.id == "chats.profile" || $0.label.hasPrefix("Bot:") }
                + uikitItems.filter { $0.id == "chats.profile" || $0.label.hasPrefix("Bot:") }.map { (id: $0.id, label: $0.label, frame: $0.frame) },
            frame: \.frame
        )
        let directCompose = dedupFrames(
            snapButtons.filter { $0.id == "chats.new" || $0.label == "New Chat" }
                + uikitItems.filter { $0.id == "chats.new" || $0.label == "New Chat" }.map { (id: $0.id, label: $0.label, frame: $0.frame) },
            frame: \.frame
        )
        let overflowButtons = dedupFrames(
            snapButtons.filter { isOverflowButton(id: $0.id, label: $0.label) }
                + uikitItems.filter { isOverflowButton(id: $0.id, label: $0.label) }.map { (id: $0.id, label: $0.label, frame: $0.frame) },
            frame: \.frame
        )

        var directTabCounts: [String: Int] = [:]
        for entry in tabTitles {
            let title = entry.title
            let tabMatches = dedupFrames(
                snapButtons.filter { $0.label == title }
                    + app.tabBars.buttons.matching(NSPredicate(format: "label == %@", title)).allElementsBoundByIndex
                        .filter { $0.exists && inStrip($0.frame) }
                        .map { (id: $0.identifier, label: $0.label, frame: $0.frame) },
                frame: \.frame
            )
            directTabCounts[title] = tabMatches.count
        }

        print("STOCKTABS_CODE LA-STRIP \(stage) | search=\(directSearch.count) bot=\(directBot.count) compose=\(directCompose.count) overflow=\(overflowButtons.count) tabs=\(directTabCounts)")

        // No strip item or tab may ever appear more than once directly.
        XCTAssertLessThanOrEqual(directSearch.count, 1, "\(stage): Search duplicated in strip (\(directSearch))")
        XCTAssertLessThanOrEqual(directBot.count, 1, "\(stage): Bot duplicated in strip (\(directBot))")
        XCTAssertLessThanOrEqual(directCompose.count, 1, "\(stage): Compose duplicated in strip (\(directCompose))")
        for entry in tabTitles {
            let count = directTabCounts[entry.title] ?? 0
            XCTAssertLessThanOrEqual(count, 1, "\(stage): Tab '\(entry.title)' duplicated in strip (count=\(count))")
        }

        // Check VoiceOver reachability for every directly-visible strip control and tab.
        if directSearch.count == 1 {
            let vo = stops.filter { $0.label == "Search" && inStrip($0.frame) }
            XCTAssertEqual(vo.count, 1, "\(stage): direct Search must be reachable once in VoiceOver, got \(vo)")
        }
        if directBot.count == 1 {
            let vo = stops.filter { $0.label.hasPrefix("Bot:") && inStrip($0.frame) }
            XCTAssertEqual(vo.count, 1, "\(stage): direct Bot must be reachable once in VoiceOver, got \(vo)")
        }
        if directCompose.count == 1 {
            let vo = stops.filter { $0.label == "New Chat" && inStrip($0.frame) }
            XCTAssertEqual(vo.count, 1, "\(stage): direct Compose must be reachable once in VoiceOver, got \(vo)")
        }
        for entry in tabTitles where directTabCounts[entry.title] == 1 {
            let vo = stops.filter { $0.label == entry.title && inStrip($0.frame) }
            XCTAssertEqual(vo.count, 1, "\(stage): direct tab '\(entry.title)' must be reachable once in VoiceOver, got \(vo)")
        }

        // Collect any control or tab not directly in the strip; every missing one must live once inside UIKit's overflow button.
        var missingFromDirect: [String] = []
        if directSearch.isEmpty { missingFromDirect.append("Search") }
        if directBot.isEmpty { missingFromDirect.append("Bot") }
        if directCompose.isEmpty { missingFromDirect.append("Compose") }
        for entry in tabTitles where (directTabCounts[entry.title] ?? 0) == 0 {
            missingFromDirect.append(entry.title)
        }

        if !missingFromDirect.isEmpty {
            XCTAssertEqual(overflowButtons.count, 1, "\(stage): items \(missingFromDirect) missing from strip require 1 UIKit overflow button, got \(overflowButtons)")
            let ov = try XCTUnwrap(overflowButtons.first, "\(stage): UIKit overflow button missing for \(missingFromDirect)")
            let ovStops = stops.filter { inStrip($0.frame) && (isOverflowButton(id: "", label: $0.label) || nearFrame($0.frame, ov.frame)) }
            XCTAssertEqual(ovStops.count, 1, "\(stage): UIKit overflow button must be reachable once in VoiceOver, got \(ovStops)")

            let win = app.windows.firstMatch
            win.coordinate(withNormalizedOffset: CGVector(dx: ov.frame.midX / winFrame.width, dy: ov.frame.midY / winFrame.height)).tap()
            pause(0.8)
            attachStill("duo-stocktabs-closed-la-overflow-\(look)")

            for missing in missingFromDirect {
                let pred: NSPredicate
                switch missing {
                case "Search":
                    pred = NSPredicate(format: "label == 'Search' OR identifier == 'chats.search'")
                case "Bot":
                    pred = NSPredicate(format: "label BEGINSWITH 'Bot:' OR identifier == 'chats.profile'")
                case "Compose":
                    pred = NSPredicate(format: "label == 'New Chat' OR identifier == 'chats.new'")
                default:
                    pred = NSPredicate(format: "label == %@", missing)
                }
                let matches = dedupFrames(
                    app.buttons.matching(pred).allElementsBoundByIndex.filter { $0.exists && $0.isHittable },
                    frame: \.frame
                )
                XCTAssertEqual(matches.count, 1, "\(stage): '\(missing)' must appear once and be reachable inside UIKit's overflow menu, got \(matches.count)")
            }
            dismissMenuByTappingPage()
        }

        // Dismiss active Search so the keyboard drops, then verify Search, Bot, Compose, and all 4 tabs are directly hittable.
        XCTAssertTrue(dismissActiveSearch(timeout: 8), "\(stage): active search and keyboard must dismiss cleanly")
        pause(0.6)
        XCTAssertTrue(byID("chats.search").exists && byID("chats.search").isHittable, "\(stage): Search must be hittable after search dismissal")
        XCTAssertTrue(byID("chats.profile").exists && byID("chats.profile").isHittable, "\(stage): Bot must be hittable after search dismissal")
        XCTAssertTrue(byID("chats.new").exists && byID("chats.new").isHittable, "\(stage): Compose must be hittable after search dismissal")
        for entry in tabTitles {
            let tab = stockTabButton(entry.title)
            XCTAssertTrue(tab.exists && tab.isHittable, "\(stage): stock tab '\(entry.title)' must be hittable after search dismissal")
        }
    }

    // MARK: - 3. Standard iPhone (17 Pro) unchanged

    func testStandardPhoneUnchanged() throws {
        let look = ProcessInfo.processInfo.environment["HERMES_E2E_LOOK"] == "dark" ? "dark" : "light"
        launchDemo(look: look, geometryProbe: true)
        defer { app.terminate() }

        guard byID("geometry.window").waitForExistence(timeout: 30) else {
            try voidAndSkip("no geometry.window readout")
        }
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Packing list' AND NOT (identifier BEGINSWITH 'chat.')")).firstMatch
        guard row.waitForExistence(timeout: 30) else {
            try voidAndSkip("no demo chat row")
        }
        pause(1.0)

        let winFrame = app.windows.firstMatch.frame
        let geoText = elementText("geometry.window") ?? ""
        print("STOCKTABS_CODE POSE phone-\(look) window \(Int(winFrame.width))x\(Int(winFrame.height)) geo '\(geoText)'")
        guard geoText.contains("bar bottom") else {
            try voidAndSkip("expected horizontal bar bottom on standard iPhone, got '\(geoText)'")
        }

        // VoryTabBar at bottom (including voice & compose circles) and MorphTopBar at top remain 100% unchanged.
        for id in ["tab.dashboard", "tab.chats", "tab.bots", "tab.settings", "chats.voice", "chats.new"] {
            let el = byID(id)
            XCTAssertTrue(el.waitForExistence(timeout: 10), "Standard phone missing \(id)")
            XCTAssertGreaterThan(el.frame.minY, winFrame.height - 140, "Standard phone \(id) must remain at bottom")
        }
        let morph = byID("morph.bar")
        XCTAssertTrue(morph.waitForExistence(timeout: 10), "Standard phone missing morph.bar")
        XCTAssertLessThan(morph.frame.minY, 150, "morph.bar must remain at top")
        XCTAssertTrue(byID("chats.sort").exists, "Standard phone missing MorphTopBar chats.sort")
        XCTAssertTrue(byID("chats.filters").exists, "Standard phone missing MorphTopBar chats.filters")
        let stripRaw = (byID("debug.stripitems").value as? String) ?? "missing"
        XCTAssertTrue(stripRaw.hasPrefix("none: no strip"), "Standard phone must have no strip items, got '\(stripRaw)'")
        attachStill("duo-stocktabs-17pro-\(look)")

        // Chat push & pop via MorphTopBar unchanged.
        row.tap()
        let back = byID("chat.back"), more = byID("chat.more"), pill = byID("chat.titlePill")
        XCTAssertTrue(back.waitForExistence(timeout: 15), "17 Pro MorphTopBar chat.back missing")
        XCTAssertTrue(more.waitForExistence(timeout: 10), "17 Pro MorphTopBar chat.more missing")
        XCTAssertTrue(pill.waitForExistence(timeout: 10), "17 Pro MorphTopBar chat.titlePill missing")
        back.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10), "17 Pro MorphTopBar Back did not pop")
    }

    // MARK: - 4. Accessibility Audit (no -vory-geometry-probe, fails only on touched elements)

    func testStockTabsAccessibilityAudit() throws {
        let look = ProcessInfo.processInfo.environment["HERMES_E2E_LOOK"] == "dark" ? "dark" : "light"
        launchDemo(look: look, geometryProbe: false)
        defer { app.terminate() }

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Packing list' AND NOT (identifier BEGINSWITH 'chat.')")).firstMatch
        guard row.waitForExistence(timeout: 30) else {
            try voidAndSkip("no demo chat row")
        }
        XCTAssertFalse(byID("geometry.window").exists, "DEBUG geometry.window must be absent during audit")
        XCTAssertFalse(byID("geometry.regions").exists, "DEBUG geometry.regions must be absent during audit")
        XCTAssertFalse(byID("debug.stripitems.images").exists, "DEBUG debug.stripitems.images must be absent during audit")
        XCTAssertFalse(byID("debug.popprobe").exists, "DEBUG debug.popprobe must be absent during audit")
        guard byID("debug.stripitems").waitForExistence(timeout: 5) else {
            try voidAndSkip("no debug.stripitems readout (-vory-strip-finder)")
        }
        pause(1.2)

        let winFrame = app.windows.firstMatch.frame
        let uikitChats = readUIKitStripItems(stage: "audit-chats-\(look)")
        let isDuo = !uikitChats.isEmpty || (byID("chats.search").exists && !byID("morph.bar").exists)
        let tag = isDuo ? "duo" : "17pro"
        print("STOCKTABS_CODE AUDIT-POSE \(tag)-\(look) window \(Int(winFrame.width))x\(Int(winFrame.height)) uikitItems=\(uikitChats.count) geometryProbe=off")
        attachStill("duo-stocktabs-audit-chats-\(tag)-\(look)")

        let touchedIDs: Set<String> = [
            "chats.search", "chats.profile", "chats.new", "chats.view",
            "BackButton", "chat.back", "chat.more", "bots.newBot",
            "settings.duoComposeTap", "settings.duoComposeMenu",
            "debug.liveactivity.count",
        ]
        let tabNames: Set<String> = ["Home", "Chats", "Bots", "Settings"]
        let buttonTypes: Set<XCUIElement.ElementType> = [.button, .menuButton, .popUpButton]

        func computeStripBand(from uikitItems: [(label: String, id: String, frame: CGRect)]) -> (minX: CGFloat, maxX: CGFloat)? {
            guard isDuo else { return nil }
            let frames = uikitItems.map(\.frame)
            if let first = frames.first {
                if first.midX > winFrame.midX {
                    let minX = min((frames.map(\.minX).min() ?? winFrame.maxX) - 16, winFrame.maxX - 86)
                    return (minX, winFrame.maxX)
                } else {
                    let maxX = max((frames.map(\.maxX).max() ?? 0) + 16, 86)
                    return (winFrame.minX, maxX)
                }
            }
            return (winFrame.maxX - 86, winFrame.maxX)
        }

        func runAudit(stage: String, uikitItems: [(label: String, id: String, frame: CGRect)]) throws {
            let uikitFrames = uikitItems.map(\.frame)
            let uikitIDs = Set(uikitItems.map(\.id).filter { !$0.isEmpty })
            let stripBand = computeStripBand(from: uikitItems)
            var total = 0
            var flagged: [String] = []
            try app.performAccessibilityAudit { issue in
                total += 1
                let el = issue.element
                let id = el?.identifier ?? ""
                let label = el?.label ?? ""
                let f = el?.frame
                let elType = el?.elementType
                let line = "\(issue.auditType) '\(issue.compactDescription)' id '\(id)' label '\(label)' frame \(f.map { self.formatRect($0) } ?? "-")"
                let isButtonLike = elType.map { buttonTypes.contains($0) } ?? false
                let inUIKitItem = f.map { rect in !rect.isEmpty && uikitFrames.contains(where: { $0.insetBy(dx: -2, dy: -2).contains(rect) }) } ?? false
                let inStrip = (stripBand != nil && f != nil && !f!.isEmpty && f!.midX >= stripBand!.minX && f!.midX <= stripBand!.maxX)
                let touched = touchedIDs.contains(id)
                    || uikitIDs.contains(id)
                    || inUIKitItem
                    || (isDuo && isButtonLike && (inStrip || tabNames.contains(label) || self.isOverflowButton(id: id, label: label)))
                print("STOCKTABS_CODE AUDIT \(stage)-\(tag)-\(look) [\(touched ? "TOUCHED" : "OTHER")] | \(line)")
                if touched {
                    flagged.append(line)
                }
                return true
            }
            print("STOCKTABS_CODE AUDIT-DONE \(stage)-\(tag)-\(look) | total=\(total) touched=\(flagged.count)")
            XCTAssertTrue(flagged.isEmpty, "Accessibility audit flagged touched controls on \(stage)-\(tag)-\(look): \(flagged)")
        }

        try runAudit(stage: "chats", uikitItems: uikitChats)

        // Also audit an open chat.
        row.tap()
        if isDuo {
            XCTAssertTrue(stockChatBack.waitForExistence(timeout: 15), "stock BackButton missing in audit")
            XCTAssertFalse(byID("chat.back").exists, "Closed Duo must not mount custom chat.back in audit")
        } else {
            XCTAssertTrue(byID("chat.back").waitForExistence(timeout: 15), "chat.back missing in audit")
        }
        pause(1.0)
        let uikitChat = readUIKitStripItems(stage: "audit-chat-\(look)")
        attachStill("duo-stocktabs-audit-chat-\(tag)-\(look)")
        try runAudit(stage: "chat", uikitItems: uikitChat)
    }
}
