import CoreGraphics
import Testing
@testable import Vory

/// #789: the closed Duo's column by the strip's push steps. A system item pushes the closed strip down 80 pt a step;
/// Back's unpushed marker middle is 199. One step counts from half a step down (239), two from one and a half (319).
/// With the keyboard up, the held count is corrected by Vory's own count's change since the reading. 1 step stands More
/// at the message field's middle with Back 58 above it, or merges where the pair doesn't fit under Back's marker; 2 steps
/// merge. The numbers are the closed Duo simulator's: the keyboard's top 374, so the merged More's lowest middle is 342.
@Suite struct ColumnStepsTests {
    private func steps(_ back: CGFloat, closed: Bool = true, read: Bool = true) -> Int {
        TopBarRoom.stripPushSteps(backMid: back, closed: closed, readThisSession: read)
    }

    @Test func theStepsByBacksMiddle() {
        #expect(steps(199) == 0)
        #expect(steps(238) == 0)
        #expect(steps(239) == 1)
        #expect(steps(279) == 1)
        #expect(steps(318) == 1)
        #expect(steps(319) == 2)
        #expect(steps(359) == 2)
    }

    @Test func noStepsWithoutAReadingThisSessionOrOffTheClosedStrip() {
        #expect(steps(279, read: false) == 0)
        #expect(steps(359, read: false) == 0)
        #expect(steps(279, closed: false) == 0)
        #expect(steps(359, closed: false) == 0)
    }

    @Test func pushedDownIsOneStepOrMore() {
        #expect(!TopBarRoom.stripPushedDown(backMid: 238, closed: true, readThisSession: true))
        #expect(TopBarRoom.stripPushedDown(backMid: 239, closed: true, readThisSession: true))
        #expect(!TopBarRoom.stripPushedDown(backMid: 279, closed: true, readThisSession: false))
    }

    @Test func theHeldCountFollowsVorysOwnChangeSinceTheReading() {
        // Unchanged (a content update moves no count): as held.
        #expect(TopBarRoom.pushCount(held: 1, ownNow: 1, ownAtRead: 1) == 1)
        // One of Vory's own ended while typing.
        #expect(TopBarRoom.pushCount(held: 2, ownNow: 0, ownAtRead: 1) == 1)
        // One of Vory's own arrived while typing.
        #expect(TopBarRoom.pushCount(held: 1, ownNow: 1, ownAtRead: 0) == 2)
        // Never below 0.
        #expect(TopBarRoom.pushCount(held: 0, ownNow: 0, ownAtRead: 1) == 0)
    }

    @Test func oneStepStandsMoreAtTheFieldWithBack58Above() {
        #expect(TopBarRoom.column(back: 239, keyboardTop: 374, steps: 1, field: 302) == .pair(back: 244, more: 302))
        // 58 exactly below Back's marker still fits.
        #expect(TopBarRoom.column(back: 244, keyboardTop: 374, steps: 1, field: 302) == .pair(back: 244, more: 302))
    }

    @Test func oneStepMergesWhereThePairDoesNotFitUnderBack() {
        // The field's middle less than 58 below Back's marker: merged, on Back's marker.
        #expect(TopBarRoom.column(back: 245, keyboardTop: 374, steps: 1, field: 302) == .merged(more: 245))
        #expect(TopBarRoom.column(back: 279, keyboardTop: 374, steps: 1, field: 302) == .merged(more: 279))
    }

    @Test func oneStepWithNoFieldLevelMerges() {
        #expect(TopBarRoom.column(back: 239, keyboardTop: 374, steps: 1, field: nil) == .merged(more: 239))
    }

    @Test func twoStepsMergeOnBacksMarkerOrTheLine() {
        #expect(TopBarRoom.column(back: 319, keyboardTop: 374, steps: 2, field: 302) == .merged(more: 319))
        #expect(TopBarRoom.column(back: 359, keyboardTop: 374, steps: 2, field: 302) == .merged(more: 342))
        #expect(TopBarRoom.column(back: 359, keyboardTop: 374, steps: 3, field: nil) == .merged(more: 342))
    }

    @Test func zeroStepsIsTheFitAsBefore() {
        for back in stride(from: CGFloat(150), through: 400, by: 7) {
            for top in stride(from: CGFloat(300), through: 500, by: 13) {
                #expect(TopBarRoom.column(back: back, keyboardTop: top, steps: 0, field: 302) == TopBarRoom.columnFit(back: back, keyboardTop: top))
            }
        }
    }

    @Test func keyboardDownIsThePairAtAnyStep() {
        for s in 0...3 {
            #expect(TopBarRoom.column(back: 279, keyboardTop: nil, steps: s, field: 302) == .pair(back: 279, more: 339))
            #expect(TopBarRoom.column(back: 359, keyboardTop: nil, steps: s, field: nil) == .pair(back: 359, more: 419))
        }
    }

    @Test func theMergedMenusFirstItemReadsChats() {
        #expect(TopBarRoom.mergedBackTitle == "Chats")
    }
}
