import CoreGraphics
import Testing
@testable import Vory

/// Tests for the Duo's stock vertical chat navigation bar rules (`VerticalChatBar.swift`).
@Suite struct VerticalChatBarTests {
    @Test func showsBackOnClosedDuoImmediately() {
        #expect(VerticalChatBar.showsBack(barsVertical: true, wide: false, paneMeasured: false, paneMinX: 0, safeLeading: 0))
        #expect(VerticalChatBar.showsBack(barsVertical: true, wide: false, paneMeasured: true, paneMinX: 0, safeLeading: 0))
    }

    @Test func hidesBackBesideListAndBeforeMeasureOnWideDuo() {
        // Open Duo side/book: no frame-1 flash before paneMinX is measured.
        #expect(!VerticalChatBar.showsBack(barsVertical: true, wide: true, paneMeasured: false, paneMinX: 0, safeLeading: 0))
        // List standing beside the chat (380 pt column): no Back.
        #expect(!VerticalChatBar.showsBack(barsVertical: true, wide: true, paneMeasured: true, paneMinX: 380, safeLeading: 0))
        // Sidebar hidden (detailOnly): Back is shown.
        #expect(VerticalChatBar.showsBack(barsVertical: true, wide: true, paneMeasured: true, paneMinX: 0, safeLeading: 0))
        // Leading-edge strip (84 pt leading safe area): detailOnly starts at 84, doubleColumn further right.
        #expect(VerticalChatBar.showsBack(barsVertical: true, wide: true, paneMeasured: true, paneMinX: 84, safeLeading: 84))
        #expect(!VerticalChatBar.showsBack(barsVertical: true, wide: true, paneMeasured: true, paneMinX: 364, safeLeading: 84))
    }

    @Test func absentWhenBarsAreHorizontal() {
        #expect(!VerticalChatBar.showsBack(barsVertical: false, wide: false, paneMeasured: true, paneMinX: 0, safeLeading: 0))
        #expect(!VerticalChatBar.showsBack(barsVertical: false, wide: true, paneMeasured: true, paneMinX: 0, safeLeading: 0))
    }

    @Test func morphSlotsExcludeRemovedColumnControls() {
        #if os(iOS)
        #expect(MorphSlot.allCases == [.lead, .mid, .trail])
        #endif
    }
}
