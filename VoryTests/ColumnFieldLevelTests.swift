#if os(iOS)
import CoreGraphics
import Foundation
import Testing
@testable import Vory

/// #789: the message field's level with the keyboard up (`ColumnFieldLevel`). The composer reports the field's frame and
/// the keyboard's top in either order, and the level is noted whichever comes last (`ColumnFieldLevel.Reports`). A rise
/// that starts with no level keeps none until the keyboard falls, so the closed column stays merged for that whole rise;
/// the rises after it have the level. The numbers are the closed Duo simulator's: the keyboard's top 374, the field
/// 291 to 313 with it up (its middle 302), 302 to 324 down at the window's foot below the keyboard's top.
@MainActor @Suite struct ColumnFieldLevelTests {
    private let key = ColumnFieldLevel.key(shape: "test", typeSize: "large")
    private let fieldUp = CGRect(x: 26, y: 291, width: 330, height: 22)
    private let fieldDown = CGRect(x: 26, y: 640, width: 330, height: 22)

    /// A level on its own defaults, emptied after.
    private func level(_ body: (ColumnFieldLevel, UserDefaults) -> Void) {
        let name = "ColumnFieldLevelTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        body(ColumnFieldLevel(defaults: defaults), defaults)
    }

    /// No pair to note (a tuple isn't Equatable, so not `== nil` inside `#expect`).
    private func none(_ pair: (fieldMid: CGFloat, keyboardTop: CGFloat)?) -> Bool { pair == nil }

    private func note(_ level: ColumnFieldLevel, _ pair: (fieldMid: CGFloat, keyboardTop: CGFloat)?) {
        guard let pair else { return }
        level.note(fieldMid: pair.fieldMid, keyboardTop: pair.keyboardTop, key: key)
    }

    @Test func theFieldFirstThenTheKeyboard() {
        level { level, _ in
            var reports = ColumnFieldLevel.Reports()
            // The field settles at its keyboard-up place before the keyboard's overlap is reported: nothing yet.
            #expect(none(reports.field(fieldUp)))
            let pair = reports.keyboard(top: 374)
            #expect(pair?.fieldMid == 302)
            #expect(pair?.keyboardTop == 374)
            note(level, pair)
            level.keyboardFell()
            #expect(level.lift(for: key) == 72)
        }
    }

    @Test func theKeyboardFirstThenTheField() {
        level { level, _ in
            var reports = ColumnFieldLevel.Reports()
            #expect(none(reports.field(fieldDown)))
            // The keyboard's overlap first, with the field still at its keyboard-down place: below the keyboard's top,
            // no level.
            note(level, reports.keyboard(top: 374))
            level.keyboardFell()
            #expect(level.lift(for: key) == nil)
            // Then the field at its keyboard-up place.
            let pair = reports.field(fieldUp)
            #expect(pair?.fieldMid == 302)
            note(level, pair)
            level.keyboardFell()
            #expect(level.lift(for: key) == 72)
        }
    }

    @Test func nothingWithTheKeyboardDownOrAnEmptyField() {
        var reports = ColumnFieldLevel.Reports()
        #expect(none(reports.keyboard(top: nil)))
        #expect(none(reports.field(fieldUp)))
        #expect(none(reports.field(CGRect(x: 26, y: 291, width: 330, height: 0))))
        #expect(none(reports.keyboard(top: 374)))
    }

    @Test func aFirstRiseHoldsItsLevelUntilTheKeyboardFalls() {
        level { level, defaults in
            level.note(fieldMid: 302, keyboardTop: 374, key: key)
            // Noted and stored, not shown: the rise that began with no level keeps none.
            #expect(level.lift(for: key) == nil)
            #expect(level.isHeld(key))
            #expect(ColumnFieldLevel(defaults: defaults).lift(for: key) == 72)
            // A later note in the same rise is held too.
            level.note(fieldMid: 301, keyboardTop: 374, key: key)
            #expect(level.lift(for: key) == nil)
            level.keyboardFell()
            #expect(level.lift(for: key) == 73)
            #expect(!level.isHeld(key))
        }
    }

    @Test func aShownLevelMovesWhileTheKeyboardStays() {
        level { level, _ in
            level.note(fieldMid: 302, keyboardTop: 374, key: key)
            level.keyboardFell()
            level.note(fieldMid: 280, keyboardTop: 374, key: key)
            #expect(level.lift(for: key) == 94)
            #expect(!level.isHeld(key))
        }
    }

    @Test func aRiseWithNoLevelMergesAtBacksPlace() {
        // 1 step, Back's marker 239, the keyboard's top 374: with no level the one More stands at Back's marker; with the
        // level noted on that rise, the next rise has the pair at the field.
        level { level, _ in
            let top: CGFloat = 374
            let field = { level.lift(for: key).map { top - $0 } }
            #expect(TopBarRoom.column(back: 239, keyboardTop: top, steps: 1, field: field()) == .merged(more: 239))
            level.note(fieldMid: 302, keyboardTop: top, key: key)
            #expect(TopBarRoom.column(back: 239, keyboardTop: top, steps: 1, field: field()) == .merged(more: 239))
            level.keyboardFell()
            #expect(TopBarRoom.column(back: 239, keyboardTop: top, steps: 1, field: field()) == .pair(back: 302 - TopBarRoom.columnSide - TopBarRoom.stripGroupGap, more: 302))
        }
    }
}
#endif
