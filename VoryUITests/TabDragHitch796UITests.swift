import XCTest

/// #796: how smooth the tab bar's lens drag is, the same script on every bar (along the bottom, down the open Duo's side
/// in landscape, down the closed Duo's strip), scored by the drag's own animation interval (`Smooth`'s "tabDrag", from the
/// lens's lift to its drop) with XCTest's signpost metric: hitch time ratio, hitch total and frame rate.
///
/// The demo opens on Chats. Each measured round presses the Chats tab, holds until the lens lifts, drags it to the
/// Settings tab at a fixed speed, holds it there for a second and lifts; the measurement stops there. Out of the
/// measurement the round then taps Chats again, so every round starts the same way.
///
/// Before the first round it prints the window, the orientation and both tabs' frames (HITCH796 POSE), so the pose each
/// run measured is on record from the app's own geometry: a vertical bar has both tabs in one column.
///
/// HERMES_E2E_BUNDLE names the demo copy to drive, as the other demo tests take it. HITCH796_ORIENT turns the device
/// before the launch: portrait, landscapeLeft or landscapeRight (landscape is landscapeLeft). The open Duo starts at no
/// orientation with its wide window, so each is set explicitly. After the run it is set back to portrait, as the other
/// orientation tests do. Unset, the device is left as it is.
@MainActor
final class TabDragHitch796UITests: XCTestCase {
    private func pause(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    func testLensDragHitches() throws {
        let env = ProcessInfo.processInfo.environment
        guard let bundle = env["HERMES_E2E_BUNDLE"], !bundle.isEmpty else { throw XCTSkip("HERMES_E2E_BUNDLE not set") }
        // As HomeColumnsUITests turns it: set for the run, set back when the test ends, however it ends.
        let orient = env["HITCH796_ORIENT"] ?? ""
        let turned = ["portrait", "landscape", "landscapeLeft", "landscapeRight"].contains(orient)
        switch orient {
        case "portrait": XCUIDevice.shared.orientation = .portrait
        case "landscape", "landscapeLeft": XCUIDevice.shared.orientation = .landscapeLeft
        case "landscapeRight": XCUIDevice.shared.orientation = .landscapeRight
        default: break
        }
        if turned { pause(2.5) }
        defer { if turned { XCUIDevice.shared.orientation = .portrait } }
        let app = XCUIApplication(bundleIdentifier: bundle)
        // -vory-frame-gaps: the Debug build's frame-gap probe times each tabDrag interval into the app's Caches folder
        // (frame-gaps.jsonl, one line per round); the simulator gives the signpost metric no hitch figures.
        app.launchArguments = ["-vory-demo", "-companionPromptShown", "YES", "-launchTab", "chats", "-restore.openChat", "none",
                               "-vory-frame-gaps"]
        app.launch()
        let from = app.descendants(matching: .any).matching(identifier: "tab.chats").firstMatch
        let to = app.descendants(matching: .any).matching(identifier: "tab.settings").firstMatch
        XCTAssertTrue(from.waitForExistence(timeout: 30), "no Chats tab")
        XCTAssertTrue(to.waitForExistence(timeout: 5), "no Settings tab")
        pause(1.5)

        let window = app.windows.firstMatch.frame
        let vertical = abs(from.frame.midX - to.frame.midX) < 2
        print("HITCH796 POSE window \(Int(window.width))x\(Int(window.height)) orientation \(XCUIDevice.shared.orientation.rawValue) "
            + "bar \(vertical ? "vertical" : "horizontal") chats \(from.frame) settings \(to.frame)")

        let options = XCTMeasureOptions()
        options.iterationCount = 5
        options.invocationOptions = [.manuallyStop]
        measure(metrics: [XCTOSSignpostMetric(subsystem: "Vory", category: "Smooth", name: "tabDrag")], options: options) {
            let start = from.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let end = to.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.5, thenDragTo: end, withVelocity: XCUIGestureVelocity(rawValue: 150), thenHoldForDuration: 1.0)
            pause(0.5)
            stopMeasuring()
            // Back to Chats for the next round, out of the measurement.
            from.tap()
            pause(1.5)
        }
        print("HITCH796 done")
    }
}
