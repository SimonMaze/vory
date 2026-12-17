import Foundation
import Testing
import VoryCore
@testable import Vory

/// Settings › Notifications › What reaches you. An approval or a question always notifies. A reply, a scheduled
/// brief, a bot chat and a failed turn are this device's own choice, and they stay on until it says otherwise.
struct NotifyPolicyTests {
    private func defaults() -> UserDefaults {
        let name = "notify-policy-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @Test func anUnsetDeviceIsToldEverything() {
        let d = defaults()
        for kind in ["approval", "clarify", "turn", "cron", "error", "settled", "test"] {
            #expect(NotifyPolicy.allows(kind: kind, defaults: d))
        }
        #expect(NotifyPolicy.allows(kind: "turn", botChat: true, defaults: d))
    }

    @Test func aQuietKindStaysQuietAndAWaitingOneStillArrives() {
        let d = defaults()
        d.set(false, forKey: NotifyPolicy.repliesKey)
        d.set(false, forKey: NotifyPolicy.scheduledKey)
        d.set(false, forKey: NotifyPolicy.botChatsKey)
        d.set(false, forKey: NotifyPolicy.errorsKey)
        #expect(!NotifyPolicy.allows(kind: "turn", defaults: d))
        #expect(!NotifyPolicy.allows(kind: "turn", botChat: true, defaults: d))
        #expect(!NotifyPolicy.allows(kind: "cron", defaults: d))
        #expect(!NotifyPolicy.allows(kind: "error", defaults: d))
        #expect(NotifyPolicy.allows(kind: "approval", defaults: d))
        #expect(NotifyPolicy.allows(kind: "clarify", defaults: d))
        #expect(NotifyPolicy.allows(kind: "settled", defaults: d))
    }

    @Test func aBotChatFollowsItsOwnSwitch() {
        let d = defaults()
        d.set(false, forKey: NotifyPolicy.repliesKey)
        #expect(NotifyPolicy.allows(kind: "turn", botChat: true, defaults: d))
        #expect(!NotifyPolicy.allows(kind: "turn", defaults: d))
        d.set(false, forKey: NotifyPolicy.botChatsKey)
        d.set(true, forKey: NotifyPolicy.repliesKey)
        #expect(!NotifyPolicy.allows(kind: "turn", botChat: true, defaults: d))
        #expect(NotifyPolicy.allows(kind: "turn", defaults: d))
    }

    @Test func aLocalFinishNamesTheChatItCameFrom() {
        func named(_ stored: String, _ title: String, failed: Bool = false) -> (String, Bool) {
            let n = NotifyPolicy.localKind(storedID: stored, title: title, failed: failed)
            return (n.kind, n.botChat)
        }
        #expect(named("chat-1", "Logs") == ("turn", false))
        #expect(named("bot", "Bot Chat") == ("turn", true))
        #expect(named("cron_brief_1", "Morning brief") == ("cron", false))
        #expect(named("cron_brief_1", "Morning brief", failed: true) == ("error", false))
    }

    @Test func theDeviceFileCarriesTheChoiceAndDefaultsToYes() {
        let fresh = NotifyPolicy.deviceFields(defaults: defaults())
        #expect(fresh["notify_replies"] == .bool(true))
        #expect(fresh["notify_scheduled"] == .bool(true))
        #expect(fresh["notify_bot_chats"] == .bool(true))
        #expect(fresh["notify_errors"] == .bool(true))
        #expect(fresh["notify_by_content"] == .bool(false))
        let d = defaults()
        d.set(false, forKey: NotifyPolicy.scheduledKey)
        #expect(NotifyPolicy.deviceFields(defaults: d)["notify_scheduled"] == .bool(false))
        #expect(NotifyPolicy.deviceFields(defaults: d)["notify_replies"] == .bool(true))
    }

    @Test func aReadingIsYesOrNoAndOnlyAClearNoHoldsIt() {
        #expect(NotifyPolicy.verdict("yes") == true)
        #expect(NotifyPolicy.verdict("Yes.") == true)
        #expect(NotifyPolicy.verdict("no") == false)
        #expect(NotifyPolicy.verdict("No, it can wait") == false)
        #expect(NotifyPolicy.verdict("") == nil)
        #expect(NotifyPolicy.verdict("maybe later") == nil)
        #expect(NotifyPolicy.verdict("nothing to report") == nil)
        #expect(NotifyPolicy.judges("turn") && NotifyPolicy.judges("cron") && NotifyPolicy.judges("error"))
        #expect(!NotifyPolicy.judges("approval") && !NotifyPolicy.judges("clarify"))
        let brief = NotifyPolicy.brief(kind: "turn", title: "Logs", body: "Disk is at 94%.", prior: "Anything new?")
        #expect(brief.contains("Kind: reply") && brief.contains("Anything new?") && brief.contains("Disk is at 94%."))
        #expect(NotifyPolicy.brief(kind: "turn", title: "Bot Chat", body: "pong").contains("Kind: bot chat"))
        #expect(!NotifyPolicy.readsContent(defaults: defaults()))
        let on = defaults()
        on.set(true, forKey: NotifyPolicy.contentKey)
        #expect(NotifyPolicy.readsContent(defaults: on))
        #expect(NotifyPolicy.deviceFields(defaults: on)["notify_by_content"] == .bool(true))
    }

    @Test func aGatewayPolicyLandsOnThisDevicesSwitches() {
        let d = defaults()
        d.set(true, forKey: NotifyPolicy.repliesKey)
        d.set(false, forKey: NotifyPolicy.contentKey)
        NotifyPolicy.apply(.object([
            "notify_replies": .bool(false),
            "notify_by_content": .bool(true),
        ]), defaults: d)
        #expect(d.bool(forKey: NotifyPolicy.repliesKey) == false)
        #expect(d.bool(forKey: NotifyPolicy.contentKey) == true)
        #expect(NotifyPolicy.isOn(NotifyPolicy.scheduledKey, defaults: d), "a key the file does not carry stays as it was")
    }
}
