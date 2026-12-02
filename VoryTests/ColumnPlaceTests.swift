#if os(iOS)
import CoreGraphics
import Testing
@testable import Vory

/// #789: where each closed column slot is drawn for the fit in force (`MorphTopBar.columnPlace`). Keyboard down and at
/// 0 steps the pair stands on the markers, the same numbers as `columnCentre`. At 1 step with room under Back's marker the
/// pair moves: More to the message field's middle, Back 58 above it. Merged, both slots answer the one More's place. The
/// numbers are the closed Duo simulator's: the keyboard's top 374, the field's middle 301 with it up.
@MainActor @Suite struct ColumnPlaceTests {
    private let x: CGFloat = 418
    private func markers(_ back: CGFloat) -> (back: CGPoint, more: CGPoint) {
        (CGPoint(x: x, y: back), CGPoint(x: x, y: back + 70))
    }
    private func places(back: CGFloat, keyboardTop: CGFloat?, steps: Int, field: CGFloat?) -> (back: CGPoint, more: CGPoint) {
        let m = markers(back)
        let fit = TopBarRoom.column(back: back, keyboardTop: keyboardTop, steps: steps, field: field)
        return (MorphTopBar.columnPlace(.columnBack, fit: fit, byMarkers: MorphTopBar.columnCentre(.columnBack, back: m.back, more: m.more)),
                MorphTopBar.columnPlace(.columnMore, fit: fit, byMarkers: MorphTopBar.columnCentre(.columnMore, back: m.back, more: m.more)))
    }

    @Test func keyboardDownThePairStandsOnTheMarkers() {
        for steps in 0...2 {
            let p = places(back: 239, keyboardTop: nil, steps: steps, field: nil)
            let m = markers(239)
            #expect(p.back == MorphTopBar.columnCentre(.columnBack, back: m.back, more: m.more))
            #expect(p.more == MorphTopBar.columnCentre(.columnMore, back: m.back, more: m.more))
            #expect(p.back == CGPoint(x: x, y: 239))
            #expect(p.more == CGPoint(x: x, y: 239 + TopBarRoom.stripPitch))
        }
    }

    @Test func noStepsKeepsTheMarkersWithTheKeyboardUp() {
        let p = places(back: 199, keyboardTop: 374, steps: 0, field: 301)
        #expect(p.back == CGPoint(x: x, y: 199))
        #expect(p.more == CGPoint(x: x, y: 199 + TopBarRoom.stripPitch))
    }

    @Test func oneStepWithRoomMovesThePairToTheField() {
        let p = places(back: 239, keyboardTop: 374, steps: 1, field: 301)
        #expect(p.more == CGPoint(x: x, y: 301))
        #expect(p.back == CGPoint(x: x, y: 301 - TopBarRoom.columnSide - TopBarRoom.stripGroupGap))
        #expect(p.more.y - p.back.y == 58)
        // Not where the markers stand it: the pair moves with the keyboard.
        #expect(p.back.y != 239)
        #expect(p.more.y != 239 + TopBarRoom.stripPitch)
    }

    @Test func mergedBothSlotsAnswerTheOneMore() {
        // 1 step without room under the marker (the field 23 below it): merged at the marker.
        let one = places(back: 279, keyboardTop: 374, steps: 1, field: 302)
        #expect(one.back == CGPoint(x: x, y: 279))
        #expect(one.more == CGPoint(x: x, y: 279))
        // 2 steps: merged at the keyboard's top less 32, the lower of that and the marker.
        let two = places(back: 359, keyboardTop: 374, steps: 2, field: 302)
        #expect(two.back == CGPoint(x: x, y: 342))
        #expect(two.more == CGPoint(x: x, y: 342))
    }
}
#endif
