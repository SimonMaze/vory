import XCTest

/// A count, not a judgment: on Home, the elements in the tree that belong only to another tab's page (the Chats page's
/// sign-in banner, the chat list's own controls). A tab the app keeps loaded behind the selected one leaves them in the
/// accessibility tree, where a query across the app can find them first. Every one is logged with its frame and
/// whether it can be hit, then one HIDDENPAGE line with the count. Nothing here fails the run on what it finds.
@MainActor
final class HiddenPageUITests: XCTestCase {
    private var app: XCUIApplication!

    private func pause(_ seconds: Double) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    /// Ids only the chat list's page draws. The tab bar's own buttons are left out, since every tab has them: chats.new,
    /// and chats.voice, which is the bar's mic as well as the list's.
    private static let chatListIDs = ["chats.view", "chats.filters", "chats.sort", "chats.compose"]

    func testHomeCountsAnotherTabsElements() throws {
        let env = ProcessInfo.processInfo.environment
        if let bundle = env["VORY_E2E_BUNDLE"] ?? env["HERMES_E2E_BUNDLE"], !bundle.isEmpty {
            app = XCUIApplication(bundleIdentifier: bundle)
        } else {
            app = XCUIApplication()
        }
        // As the banner's test launches it: Chats once (so its page is loaded), then Home, the banner shown.
        app.launchArguments = [
            "-vory-demo",
            "-companionPromptShown", "YES",
            "-launchTab", "chats",
            "-restore.openChat", "none",
            "-colorSchemePreference", "light",
            "-tabLayout", "dashboard,chats,bots,settings",
            "-tabLayout.homeFirstApplied", "YES",
            "-vory-show-signin"
        ]
        app.launch()
        let later = app.descendants(matching: .any).matching(identifier: "signin.later").firstMatch
        if later.waitForExistence(timeout: 15) { later.tap() }
        let chatsPage = app.descendants(matching: .any).matching(identifier: "chats.view").firstMatch
        print("HIDDENPAGE chats page up: \(chatsPage.waitForExistence(timeout: 15))")
        let home = app.buttons.matching(identifier: "tab.dashboard").firstMatch
        guard home.waitForExistence(timeout: 10), home.isHittable else {
            print("HIDDENPAGE no Home tab to switch to: nothing counted")
            return
        }
        home.tap()
        pause(2)

        var n = 0
        // The sign-in banner: Home has its own, so only the ones that can't be hit are counted.
        for e in app.descendants(matching: .any).matching(identifier: "signin.banner").allElementsBoundByIndex where e.exists {
            let hit = e.isHittable
            print("HIDDENPAGE home signin.banner frame \(e.frame) hittable \(hit)\(hit ? " (Home's own)" : "")")
            if !hit { n += 1 }
        }
        for id in Self.chatListIDs {
            for e in app.descendants(matching: .any).matching(identifier: id).allElementsBoundByIndex where e.exists {
                n += 1
                print("HIDDENPAGE home \(id) frame \(e.frame) hittable \(e.isHittable)")
            }
        }
        print("HIDDENPAGE \(n) (on Home: elements only another tab's page draws, left in the tree)")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "hiddenpage-home"; shot.lifetime = .keepAlways; add(shot)
        app.terminate()
    }
}
