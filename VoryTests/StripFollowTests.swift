#if os(iOS)
import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import Vory

/// #799: the closed strip's shown place. Its first place is never a guess (`firstPlace`). A read is shown at once when it's
/// a first for its key or for the key shown last; a read for a key shown before, replacing another key's place, waits
/// the Settle. Nothing is shown in the background, with the keyboard up, or off the strip. The kept store still keeps a
/// place only once it has stood the Settle. Vory's own count is taken with each shown keyboard-down read.
@MainActor @Suite struct StripFollowTests {
    private func first(current: CGFloat?, own: Bool, kept: CGFloat?) -> CGFloat {
        StripMarkers.firstPlace(current: current, ownShowing: own, kept: kept, unpushed: 199, step: 80)
    }

    @Test func theFirstPlaceIsTheShownOneWhenThereIsOne() {
        #expect(first(current: 279, own: false, kept: 199) == 279)
        #expect(first(current: 199, own: true, kept: 279) == 199)
        #expect(first(current: 199, own: false, kept: 279) == 199)
    }

    @Test func withNothingShownVorysOwnGivesThePushedPlace() {
        #expect(first(current: nil, own: true, kept: 279) == 279)
        #expect(first(current: nil, own: true, kept: 199) == 279)
        #expect(first(current: nil, own: true, kept: nil) == 279)
    }

    @Test func withNothingShownAndNoneOfVorysOwnTheUnpushedPlace() {
        #expect(first(current: nil, own: false, kept: 279) == 199)
        #expect(first(current: nil, own: false, kept: nil) == 199)
    }

    private func follow(_ state: UIScene.ActivationState? = .foregroundActive, up: Bool = false, inStrip: Bool = true,
                        key: String = "A", last: String? = "A", shown: Bool = true) -> StripMarkers.Follow {
        StripMarkers.follow(state: state, keyboardUp: up, inStrip: inStrip, key: key, lastShownKey: last, hasShown: shown)
    }

    @Test func aSameKeyReadIsShownAtOnce() {
        #expect(follow() == .show)
        #expect(follow(.foregroundInactive) == .show)
    }

    @Test func aFirstReadForAKeyIsShownAtOnce() {
        #expect(follow(key: "B", last: "A", shown: false) == .show)
        #expect(follow(key: "A", last: nil, shown: false) == .show)
    }

    @Test func aReadForAnotherKeyShownBeforeWaits() {
        #expect(follow(key: "B", last: "A", shown: true) == .wait)
    }

    @Test func nothingIsShownInTheBackgroundWithTheKeyboardUpOrOffTheStrip() {
        #expect(follow(.background) == .ignore)
        #expect(follow(nil) == .ignore)
        #expect(follow(up: true) == .ignore)
        #expect(follow(inStrip: false) == .ignore)
    }

    private func markers() -> StripMarkers {
        let suite = "StripFollowTests." + UUID().uuidString
        return StripMarkers(defaults: UserDefaults(suiteName: suite)!)
    }
    private func back(_ y: CGFloat) -> CGRect { CGRect(x: 399, y: y - 24, width: 38, height: 48) }

    @Test func eitherDirectionIsShownOnTheSameTurn() {
        let m = markers()
        m.noteRead(.back, back(199), for: "A", state: .foregroundActive, keyboardUp: false, source: "root")
        #expect(m.current(for: "A") == 199)
        m.noteRead(.back, back(279), for: "A", state: .foregroundActive, keyboardUp: false, source: "root")
        #expect(m.current(for: "A") == 279)
        m.noteRead(.back, back(199), for: "A", state: .foregroundActive, keyboardUp: false, source: "page")
        #expect(m.current(for: "A") == 199)
    }

    @Test func aReadWithTheKeyboardUpOrInTheBackgroundChangesNothing() {
        let m = markers()
        m.noteRead(.back, back(199), for: "A", state: .foregroundActive, keyboardUp: false, source: "root")
        m.noteRead(.back, back(279), for: "A", state: .foregroundActive, keyboardUp: true, source: "root")
        #expect(m.current(for: "A") == 199)
        m.noteRead(.back, back(279), for: "A", state: .background, keyboardUp: false, source: "root")
        #expect(m.current(for: "A") == 199)
    }

    @Test func aNewKeysReadIsShownOnlyOnceItHasStood() async throws {
        let m = markers()
        m.noteRead(.back, back(199), for: "A", state: .foregroundActive, keyboardUp: false, source: "root")
        m.noteRead(.back, back(175), for: "B", state: .foregroundActive, keyboardUp: false, source: "root")
        m.noteRead(.back, back(199), for: "A", state: .foregroundActive, keyboardUp: false, source: "root")
        // B was shown first (a first read), then A again (the key shown last is B now: A waits).
        m.noteRead(.back, back(279), for: "A", state: .foregroundActive, keyboardUp: false, source: "root")
        #expect(m.current(for: "A") == 199)
        try await Task.sleep(for: .seconds(0.4))
        #expect(m.current(for: "A") == 279)
    }

    @Test func theKeptStoreStillTakesAPlaceOnlyAfterTheSettle() {
        var s = StripMarkers.Settle()
        let took = s.note(back(279), at: 10)
        #expect(took)
        #expect(s.due(at: 10.1) == nil)
        #expect(s.due(at: 10.25) == back(279))
    }

    #if DEBUG
    @Test func vorysOwnCountIsTakenWithEachShownKeyboardDownRead() {
        let m = markers()
        OwnActivityCount.shared.setStandIn(2)
        defer { OwnActivityCount.shared.setStandIn(nil) }
        m.noteRead(.back, back(279), for: "A", state: .foregroundActive, keyboardUp: false, source: "root")
        #expect(m.ownAtRead(for: "A") == 2)
        OwnActivityCount.shared.setStandIn(3)
        m.noteRead(.back, back(279), for: "A", state: .foregroundActive, keyboardUp: true, source: "root")
        #expect(m.ownAtRead(for: "A") == 2)
        m.noteRead(.back, back(359), for: "A", state: .foregroundActive, keyboardUp: false, source: "root")
        #expect(m.ownAtRead(for: "A") == 3)
    }
    #endif
}
#endif
