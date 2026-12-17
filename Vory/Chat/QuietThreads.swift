import Foundation
import VoryCore

/// Threads the gateway's reading tagged as not needing the person (`<push>/quiet-threads.json`).
/// The chat list leaves them out. A pinned chat, one that needs them, and a search still show the thread.
enum QuietThreads {
    /// The session ids in the gateway file. An empty object, or a file that is not one, hides nothing.
    static func ids(in json: JSONValue) -> Set<String> {
        guard let obj = json["ids"]?.objectValue else { return [] }
        return Set(obj.keys.filter { !$0.isEmpty })
    }

    /// Whether this chat stays in the list. `revealed` is a search, or the filter that shows quiet chats.
    static func shows(_ session: StoredSession, quiet: Set<String>, revealed: Bool, needsYou: Bool) -> Bool {
        if revealed || needsYou || session.pinned == true { return true }
        return !quiet.contains(session.id)
    }

    /// The tags on this gateway, or none when the file is not there yet. A failure hides nothing.
    @MainActor
    static func fetch(_ runtime: GatewayRuntime) async -> Set<String> {
        guard !runtime.isEphemeral, let home = runtime.profileHome else { return [] }
        do {
            let r: JSONValue = try await runtime.api.get("/api/files/read", query: [URLQueryItem(name: "path", value: "\(home)/push/quiet-threads.json")])
            guard let url = r["data_url"]?.stringValue, let comma = url.firstIndex(of: ","),
                  let data = Data(base64Encoded: String(url[url.index(after: comma)...])),
                  let text = String(data: data, encoding: .utf8),
                  let parsed = try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) else { return [] }
            return ids(in: parsed)
        } catch {
            return []
        }
    }
}
