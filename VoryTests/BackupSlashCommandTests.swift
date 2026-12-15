import Foundation
import Testing
@testable import Vory
@testable import VoryCore

/// Unit tests for `/backup snapshot restore` 4018 fallback and `desktop_subcommands`
/// filtering in both `SlashMenu` and `ChatSession`.
@MainActor @Suite struct BackupSlashCommandTests {
    private func makeChat() throws -> ChatSession {
        let conn = GatewayConnection(name: "unit", gateway: try GatewayURL.normalize("https://127.0.0.1:1"), authMode: .sessionToken)
        let rt = GatewayRuntime(connection: conn, store: ConnectionStore())
        return ChatSession(runtime: rt, storedID: "s1", title: nil)
    }

    // MARK: 4018 restore fallback

    @Test func fallbackPredicateMatchesNewBackupAndOldSnapshotRestore() {
        #expect(ChatSession.shouldFallbackToCommandDispatch(
            RPCError(code: 4018, message: "snapshot restore mutates live config/state; use command.dispatch for /backup snapshot restore")))
        #expect(ChatSession.shouldFallbackToCommandDispatch(
            RPCError(code: 4018, message: "snapshot restore mutates live config/state; use command.dispatch for /snapshot restore")))
        #expect(ChatSession.shouldFallbackToCommandDispatch(
            RPCError(code: 4018, message: "skill command: use command.dispatch for /code-review")))
        #expect(!ChatSession.shouldFallbackToCommandDispatch(
            RPCError(code: 4018, message: "/backup snapshot is not available in the desktop app")))
        #expect(!ChatSession.shouldFallbackToCommandDispatch(
            RPCError(code: 4004, message: "use command.dispatch for /backup snapshot restore")))
    }

    @Test func backupSnapshotRestoreFallsBackToCommandDispatchOn4018() async throws {
        let c = try makeChat()
        var calls: [(String, [String: JSONValue])] = []
        c.gatewayStandIn = { method, params in
            calls.append((method, params))
            if method == "slash.exec" {
                throw RPCError(code: 4018, message: "snapshot restore mutates live config/state; use command.dispatch for /backup snapshot restore")
            }
            return .object(["type": .string("exec"), "output": .string("Run /backup snapshot restore in the CLI.")])
        }

        _ = await c.send("/backup snapshot restore snap-1")
        #expect(calls.map(\.0) == ["slash.exec", "command.dispatch"])
        #expect(calls[1].1["name"]?.stringValue == "backup")
        #expect(calls[1].1["arg"]?.stringValue == "snapshot restore snap-1")
        guard case .system(let text, _)? = c.items.last?.kind else {
            Issue.record("Expected system output from command.dispatch fallback")
            return
        }
        #expect(text == "Run /backup snapshot restore in the CLI.")
    }

    @Test func legacySnapshotRestoreStillFallsBackToCommandDispatchOn4018() async throws {
        let c = try makeChat()
        var calls: [(String, [String: JSONValue])] = []
        c.gatewayStandIn = { method, params in
            calls.append((method, params))
            if method == "slash.exec" {
                throw RPCError(code: 4018, message: "snapshot restore mutates live config/state; use command.dispatch for /snapshot restore")
            }
            return .object(["type": .string("exec"), "output": .string("Run /snapshot restore in the CLI.")])
        }

        _ = await c.send("/snapshot restore snap-1")
        #expect(calls.map(\.0) == ["slash.exec", "command.dispatch"])
        #expect(calls[1].1["name"]?.stringValue == "snapshot")
        #expect(calls[1].1["arg"]?.stringValue == "restore snap-1")
    }

    // MARK: desktop_subcommands decoding and SlashMenu

    @Test func catalogDecodesDesktopSubcommandsAndLeavesNilWhenAbsent() throws {
        let json = """
        {"pairs": [["/backup", "State snapshots and shareable profile archives (snapshot, export, import)"],
                   ["/status", "Show session status"],
                   ["/cron", "Manage scheduled jobs"]],
         "commands": {"/backup": {"argument_mode": "mixed", "desktop": null, "desktop_subcommands": ["export", "import"]},
                      "/status": {"argument_mode": null, "desktop": null},
                      "/cron": {"argument_mode": "text", "desktop": "terminal"}}}
        """
        let catalog = try JSONCoding.decoder.decode(CommandsCatalog.self, from: Data(json.utf8))
        #expect(catalog.commands?["/backup"]?.desktopSubcommands == ["export", "import"])
        #expect(catalog.commands?["/status"]?.desktopSubcommands == nil)
        #expect(catalog.commands?["/cron"]?.desktopSubcommands == nil)
    }

    @Test func slashMenuOffersOnlyListedDesktopSubcommandsAndKeepsOldBehaviorWhenAbsent() throws {
        let catalog = CommandsCatalog(
            pairs: [
                ["/backup", "State snapshots and shareable profile archives (snapshot, export, import)"],
                ["/skills", "Search, install, inspect, or manage skills"],
                ["/status", "Show session status"],
                ["/cron", "Manage scheduled jobs"],
                ["/empty", "Command with no desktop subcommands"],
            ],
            canon: ["/bk": "/backup"],
            commands: [
                "/backup": .init(argumentMode: "mixed", desktop: nil, desktopSubcommands: ["export", "import"]),
                "/skills": .init(argumentMode: "options", desktop: nil, desktopSubcommands: ["pending", "approve"]),
                "/status": .init(argumentMode: nil, desktop: nil, desktopSubcommands: nil),
                "/cron": .init(argumentMode: "text", desktop: "terminal", desktopSubcommands: nil),
                "/empty": .init(argumentMode: "options", desktop: nil, desktopSubcommands: []),
            ]
        )

        let bare = SlashMenu.commandItems(catalog, query: "")
        #expect(bare.map(\.name) == ["backup export", "backup import", "skills approve", "skills pending", "status"])
        // Never lists bare /backup, /backup snapshot, /cron, or empty desktop_subcommands.
        #expect(!bare.contains { $0.name == "backup" || $0.name == "backup snapshot" || $0.name == "cron" || $0.name == "empty" })
        // Subcommand entries stay in the field so arguments can be added before sending.
        let exportItem = try #require(bare.first { $0.name == "backup export" })
        #expect(!exportItem.runsOnPick)
        #expect(SlashMenu.outcome(of: exportItem, in: "/ba", wholeText: true, completing: false, canRun: true) == .fill("/backup export "))
        // Command without desktop_subcommands keeps old runsOnPick behavior.
        #expect(bare.first { $0.name == "status" }?.runsOnPick == true)
        // Alias resolves to the command's allowed subcommands.
        #expect(SlashMenu.commandItems(catalog, query: "bk").map(\.name) == ["backup export", "backup import"])
    }

    // MARK: Local refusal honoring desktop_subcommands

    @Test func localRefusalAllowsListedSubcommandsAndRefusesOthersLikeTerminalOnly() {
        let backupMeta = CommandsCatalog.Meta(argumentMode: "mixed", desktop: nil, desktopSubcommands: ["export", "import"])
        #expect(ChatSession.localRefusalReason(name: "backup", arg: "export", meta: backupMeta) == nil)
        #expect(ChatSession.localRefusalReason(name: "backup", arg: "EXPORT profile -o out.tar.gz", meta: backupMeta) == nil)
        #expect(ChatSession.localRefusalReason(name: "backup", arg: "import archive.tar.gz", meta: backupMeta) == nil)
        #expect(ChatSession.localRefusalReason(name: "backup", arg: "snapshot restore abc", meta: backupMeta) == "/backup snapshot: it needs the terminal.")
        #expect(ChatSession.localRefusalReason(name: "backup", arg: "snapshot list", meta: backupMeta) == "/backup snapshot: it needs the terminal.")
        #expect(ChatSession.localRefusalReason(name: "backup", arg: nil, meta: backupMeta) == "/backup: it needs the terminal.")
        #expect(ChatSession.localRefusalReason(name: "backup", arg: "   ", meta: backupMeta) == "/backup: it needs the terminal.")

        // Absent desktop_subcommands keeps old behavior.
        let unrestricted = CommandsCatalog.Meta(argumentMode: "text", desktop: nil, desktopSubcommands: nil)
        #expect(ChatSession.localRefusalReason(name: "compress", arg: "anything", meta: unrestricted) == nil)
        let terminal = CommandsCatalog.Meta(argumentMode: "text", desktop: "terminal", desktopSubcommands: nil)
        #expect(ChatSession.localRefusalReason(name: "cron", arg: "list", meta: terminal) == "/cron: it needs the terminal.")
    }

    @Test func chatSessionRefusesUnlistedSubcommandLocallyAndRunsListedSubcommand() async throws {
        let c = try makeChat()
        var calls: [(String, [String: JSONValue])] = []
        c.gatewayStandIn = { method, params in
            calls.append((method, params))
            if method == "commands.catalog" {
                return .object([
                    "pairs": .array([.array([.string("/backup"), .string("Backups")])]),
                    "commands": .object([
                        "/backup": .object([
                            "argument_mode": .string("mixed"),
                            "desktop": .null,
                            "desktop_subcommands": .array([.string("export"), .string("import")]),
                        ]),
                    ]),
                ])
            }
            return .object(["output": .string("Exported profile.")])
        }

        _ = await c.commandsCatalog()
        #expect(c.catalogCache?.commands?["/backup"]?.desktopSubcommands == ["export", "import"])

        // Unlisted subcommand is refused locally without calling slash.exec.
        _ = await c.send("/backup snapshot list")
        #expect(calls.map(\.0) == ["commands.catalog"])
        guard case .system(let refused, let symbol)? = c.items.last?.kind else {
            Issue.record("Expected local refusal system line")
            return
        }
        #expect(refused == "/backup snapshot: it needs the terminal.")
        #expect(symbol == "info.circle")

        // Listed subcommand runs via slash.exec.
        _ = await c.send("/backup export")
        #expect(calls.map(\.0) == ["commands.catalog", "slash.exec"])
        guard case .system(let okText, _)? = c.items.last?.kind else {
            Issue.record("Expected slash.exec output")
            return
        }
        #expect(okText == "Exported profile.")
    }
}
