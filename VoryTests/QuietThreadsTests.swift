import Testing
import VoryCore
@testable import Vory

/// A thread the gateway tagged as not needing the person is left out of the chat list. A pinned one, one that
/// needs them, and a search still show it.
struct QuietThreadsTests {
    private func chat(_ id: String, pinned: Bool = false) -> StoredSession {
        StoredSession(id: id, title: id, pinned: pinned)
    }

    @Test func theFileNamesTheThreadsItTagged() {
        let json: JSONValue = .object(["ids": .object(["chat-1": .number(1), "chat-2": .number(2), "": .number(3)])])
        #expect(QuietThreads.ids(in: json) == ["chat-1", "chat-2"])
        #expect(QuietThreads.ids(in: .object([:])).isEmpty)
        #expect(QuietThreads.ids(in: .array([.string("chat-1")])).isEmpty)
    }

    @Test func aQuietThreadLeavesTheListAndComesBackWhenItNeedsThem() {
        let rows = [chat("keep"), chat("quiet"), chat("pinned", pinned: true), chat("waiting")]
        let quiet: Set<String> = ["quiet", "pinned", "waiting"]
        let shown = rows.filter { QuietThreads.shows($0, quiet: quiet, revealed: false, needsYou: $0.id == "waiting") }
        #expect(shown.map(\.id) == ["keep", "pinned", "waiting"])
        let searching = rows.filter { QuietThreads.shows($0, quiet: quiet, revealed: true, needsYou: false) }
        #expect(searching.map(\.id) == ["keep", "quiet", "pinned", "waiting"])
    }
}
