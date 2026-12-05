import CoreGraphics
import Testing
@testable import Vory

/// Top bar padding in a Split View pane (61) and search-bar preservation over the floating bar (#648)
/// for non-Duo iPhones and iPad panes.
@Suite struct PaneBarPaddingTests {
    /// The padding as the bar works it out from the window (`WindowGeometry.paneSafeTop`).
    private func padding(window: CGSize, screen: CGSize, safeTop: CGFloat) -> CGFloat {
        TopBarRoom.barPadding(paneSafeTop: TopBarRoom.isPane(window: window, screen: screen) ? safeTop : nil)
    }

    @Test func wholeScreenWindowsAreNotPanes() {
        // The phones, an iPad in full screen, and the Duo in each pose fill their screen.
        #expect(!TopBarRoom.isPane(window: CGSize(width: 402, height: 874), screen: CGSize(width: 402, height: 874)))
        #expect(!TopBarRoom.isPane(window: CGSize(width: 375, height: 667), screen: CGSize(width: 375, height: 667)))
        #expect(!TopBarRoom.isPane(window: CGSize(width: 820, height: 1180), screen: CGSize(width: 820, height: 1180)))
        #expect(!TopBarRoom.isPane(window: CGSize(width: 466, height: 678), screen: CGSize(width: 466, height: 678)))
        #expect(!TopBarRoom.isPane(window: CGSize(width: 951, height: 669), screen: CGSize(width: 951, height: 669)))
        #expect(!TopBarRoom.isPane(window: CGSize(width: 669, height: 951), screen: CGSize(width: 669, height: 951)))
        // Nothing measured yet (the Mac's empty geometry, a launch's first frame): not a pane.
        #expect(!TopBarRoom.isPane(window: .zero, screen: .zero))
        #expect(!TopBarRoom.isPane(window: CGSize(width: 469, height: 669), screen: .zero))
    }

    @Test func theGuardedLayoutsKeepTheirPadding() {
        // The full-screen iPhone (17 Pro, SE): 4, as before.
        #expect(padding(window: CGSize(width: 402, height: 874), screen: CGSize(width: 402, height: 874), safeTop: 62) == 4)
        #expect(padding(window: CGSize(width: 375, height: 667), screen: CGSize(width: 375, height: 667), safeTop: 20) == 4)
        // The iPad in full screen: 4.
        #expect(padding(window: CGSize(width: 820, height: 1180), screen: CGSize(width: 820, height: 1180), safeTop: 24) == 4)
        // The iPad in Split View (right or left, half or a third): a pane, but under its 24 pt status bar 4 still
        // reaches past 26, so 4.
        #expect(padding(window: CGSize(width: 410, height: 1180), screen: CGSize(width: 820, height: 1180), safeTop: 24) == 4)
        #expect(padding(window: CGSize(width: 320, height: 1180), screen: CGSize(width: 820, height: 1180), safeTop: 24) == 4)
        #expect(TopBarRoom.barPadding(paneSafeTop: nil) == TopBarRoom.barPadding())
    }

    @Test func aPaneWithNoStatusOverItStandsItsRowLower() {
        // A Split View pane with no safe area at its top stands its row at 26 pt from the top.
        let pane = padding(window: CGSize(width: 469, height: 669), screen: CGSize(width: 951, height: 669), safeTop: 0)
        #expect(pane == TopBarRoom.paneRowTop)
        #expect(pane == 26)
        // Some safe area at its top: the row's top stays at 26 from the window's top.
        #expect(padding(window: CGSize(width: 469, height: 669), screen: CGSize(width: 951, height: 669), safeTop: 10) == 16)
        // Never less than the 4 it had.
        #expect(padding(window: CGSize(width: 469, height: 669), screen: CGSize(width: 951, height: 669), safeTop: 40) == 4)
    }

    @Test func standardPhoneKeepsNavigationBarWhileSearching() {
        // #648: on a standard iPhone (17 Pro, SE), MorphTopBar stands over the system's navigation bar band,
        // so search keeps the bar visible rather than sliding its Close button under the trailing capsule.
        let phone = CGSize(width: 402, height: 874)
        let floatingOnPhone = TopBarRoom.floatingBarOverBand(barOn: true, barsVertical: false, size: phone)
        #expect(floatingOnPhone)
        #expect(TopBarRoom.keepsBarWhileSearching(floatingBar: floatingOnPhone))

        // On iPad or Duo (MorphTopBar off), the system's own search presentation behavior runs unchanged.
        let ipad = CGSize(width: 820, height: 1180)
        let floatingOnIPad = TopBarRoom.floatingBarOverBand(barOn: false, barsVertical: false, size: ipad)
        #expect(!floatingOnIPad)
        #expect(!TopBarRoom.keepsBarWhileSearching(floatingBar: floatingOnIPad))

        let closedDuo = CGSize(width: 466, height: 678)
        #expect(TopBarRoom.closedStrip(barsVertical: true, size: closedDuo))
        #expect(!TopBarRoom.floatingBarOverBand(barOn: false, barsVertical: true, size: closedDuo))
    }
}
