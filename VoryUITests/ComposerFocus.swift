import XCTest

extension XCUIApplication {
    /// The composer's text field, ready for words. On the iPhone since 59 the bar at rest is the pill
    /// (`composer.pill`), and the field (`composer.text`) is there only after a tap on it; with the field already
    /// open (and on the Mac, which has no pill) it is there at once. Waits up to `timeout` for either, taps the pill
    /// if that is what shows, and returns the field. The caller still checks that the field exists, as before.
    @discardableResult
    func focusComposer(timeout: TimeInterval = 30) -> XCUIElement {
        let field = textViews.matching(identifier: "composer.text").firstMatch
        let pill = descendants(matching: .any).matching(identifier: "composer.pill").firstMatch
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if field.exists { return field }
            if pill.exists {
                pill.tap()
                _ = field.waitForExistence(timeout: max(1, deadline.timeIntervalSinceNow))
                return field
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return field
    }
}
