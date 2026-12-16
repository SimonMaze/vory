import Foundation
import Testing
@testable import Vory
@testable import VoryCore

/// The thread's rows as the view compares them: a token landing in the reply at the end must
/// leave the older rows, and everything they are drawn with, equal to what they were (that
/// equality is what keeps a long history from being re-evaluated on every token).
@Suite struct TranscriptRowsTests {
    private func items(_ n: Int, tail: String) -> [TranscriptItem] {
        var out: [TranscriptItem] = []
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for i in 0..<n {
            let ts = start.addingTimeInterval(Double(i) * 30)
            out.append(TranscriptItem(id: "u\(i)", kind: .user(text: "question \(i)", attachments: []), timestamp: ts, rowID: i * 2))
            out.append(TranscriptItem(id: "a\(i)", kind: .assistant(text: i == n - 1 ? tail : "answer \(i)", reasoning: nil, streaming: i == n - 1), timestamp: ts.addingTimeInterval(5), rowID: i * 2 + 1))
        }
        return out
    }

    @MainActor @Test func aTokenInTheLastReplyLeavesTheOlderRowsAndTheirContextEqual() {
        let before = TranscriptRowModel.build(items(40, tail: "The disk is"), now: Date(timeIntervalSince1970: 1_800_010_000))
        let after = TranscriptRowModel.build(items(40, tail: "The disk is full"), now: Date(timeIntervalSince1970: 1_800_010_000))
        #expect(before.count == 80 && after.count == 80)
        let split = TranscriptRowModel.split(count: before.count, tailFrom: nil)
        #expect(split > 0 && split < before.count, "a thread this long has lazy rows and a tail")
        #expect(Array(before[..<split]) == Array(after[..<split]), "the older rows are what they were")
        #expect(before[split...].map(\.id) == after[split...].map(\.id))
        #expect(before.last != after.last, "the reply at the end did change")

        // The context, with the actions object kept for the view's life: equal across the token.
        let actions = RowActions()
        func context(lastID: String?) -> RowContext {
            RowContext(profile: "ops", bot: "ops", typingTool: nil, showReasoning: true, currentStepOnly: false, showStats: false, interruptCause: nil, lastID: lastID,
                       openReasoning: [], openTools: ["t1"], showToolOutput: true, compactTools: false, wide: false, maxBubble: 320, actions: actions)
        }
        #expect(context(lastID: "a39") == context(lastID: "a39"))
        #expect(context(lastID: "a39") != context(lastID: "a40"), "a new row at the end is a change (the bot sits beside the last one)")
        // A fresh actions object makes the context unequal: that is why the view keeps one.
        var other = context(lastID: "a39")
        other.actions = RowActions()
        #expect(other != context(lastID: "a39"))
    }

    #if os(iOS)
    @Test func theTailIsExactRowsAndTheThreadsOwnBoundaryStandsWhileItLeavesAtLeastThat() {
        let tail = TranscriptRowModel.tailRows
        #expect(TranscriptRowModel.tailStart(tail - 1) == 0)
        #expect(TranscriptRowModel.tailStart(tail * 2) == tail)
        #expect(TranscriptRowModel.tailStart(tail * 2 + 5) == tail + 5)
        // The thread's own boundary holds however many rows come after it: they cross into the lazy stack out of sight
        // or at the backstop, at rest (`settleTail`), not here (#704).
        #expect(TranscriptRowModel.split(count: tail * 3, tailFrom: tail) == tail)
        #expect(TranscriptRowModel.split(count: tail + TranscriptRowModel.backstop + 1, tailFrom: tail) == tail)
        // A boundary past where the tail would start is not honoured.
        #expect(TranscriptRowModel.split(count: tail * 4, tailFrom: tail * 3 + 2) == TranscriptRowModel.tailStart(tail * 4))
        // A long turn of tool calls (sixty rows) streams without moving the boundary: rows that
        // crossed mid-turn were laid out from the lazy stack's guesses, over their neighbours.
        #expect(TranscriptRowModel.split(count: tail + 60, tailFrom: tail) == tail)
    }
    #else
    /// The Mac keeps the tail as before the fix (`ThreadFix`): whole blocks, and the cap.
    @Test func theTailBoundaryMovesByWholeBlocksAndTheThreadsOwnStandsWhileItIsSensible() {
        let block = TranscriptRowModel.tailBlock
        #expect(TranscriptRowModel.tailStart(block - 1) == 0)
        #expect(TranscriptRowModel.tailStart(block * 2) == block)
        #expect(TranscriptRowModel.tailStart(block * 2 + 5) == block)
        // The thread's own boundary holds while the tail it leaves is within the cap.
        #expect(TranscriptRowModel.split(count: block * 3, tailFrom: block) == block)
        // Too many rows piled up past it: the blocks take over, a few screens from the end (#410).
        let cap = TranscriptRowModel.tailCap
        #expect(TranscriptRowModel.split(count: block + cap + 1, tailFrom: block) == TranscriptRowModel.blockStart(block + cap + 1, keep: TranscriptRowModel.tailKeep))
        // A boundary past where the blocks would start is not honoured either.
        #expect(TranscriptRowModel.split(count: block * 4, tailFrom: block * 3 + 2) == TranscriptRowModel.tailStart(block * 4))
        // A long turn of tool calls (sixty rows) streams without moving the boundary: rows that
        // crossed mid-turn were laid out from the lazy stack's guesses, over their neighbours.
        #expect(TranscriptRowModel.split(count: block + 60, tailFrom: block) == block)
    }
    #endif

    /// Two items with one id (a tool call the gateway sent twice) never become two rows with that
    /// id: rows that share an id can be laid out one over the other. Consecutive calls are one
    /// accordion. A reply between them keeps two rows, and the second id is made distinct.
    @Test func rowsNeverShareAnID() {
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        let tool = ToolActivity(id: "x", name: "read_file", status: .done)
        let together = [TranscriptItem(id: "u1", kind: .user(text: "go", attachments: []), timestamp: at),
                        TranscriptItem(id: "tool-x", kind: .tool(tool), timestamp: at),
                        TranscriptItem(id: "tool-x", kind: .tool(tool), timestamp: at),
                        TranscriptItem(id: "a1", kind: .assistant(text: "done", reasoning: nil, streaming: false), timestamp: at)]
        let folded = TranscriptRowModel.build(together, now: at)
        #expect(folded.map(\.id) == ["u1", "tool-x", "a1"])
        #expect(Set(folded.map(\.id)).count == folded.count)
        #expect(folded[1].steps?.count == 2)

        let apart = [TranscriptItem(id: "u1", kind: .user(text: "go", attachments: []), timestamp: at),
                     TranscriptItem(id: "tool-x", kind: .tool(tool), timestamp: at),
                     TranscriptItem(id: "a1", kind: .assistant(text: "halfway", reasoning: nil, streaming: false), timestamp: at),
                     TranscriptItem(id: "tool-x", kind: .tool(tool), timestamp: at),
                     TranscriptItem(id: "a2", kind: .assistant(text: "done", reasoning: nil, streaming: false), timestamp: at)]
        let rows = TranscriptRowModel.build(apart, now: at)
        #expect(rows.count == 5)
        #expect(Set(rows.map(\.id)).count == 5, "every row has its own id")
        #expect(rows[1].id == "tool-x", "the first keeps its id")
        #expect(rows[3].id != "tool-x")
        #expect(rows.map(\.kindTag) == ["user", "steps", "reply", "steps", "reply"])
    }

    private func term(_ id: String, _ command: String, name: String = "terminal", at: Date, status: ToolActivity.Status = .done) -> TranscriptItem {
        TranscriptItem(id: id, kind: .tool(ToolActivity(id: id, name: name, context: command, status: status, resultText: command + " ok", durationSeconds: 0.4)), timestamp: at)
    }

    private func thought(_ id: String, at: Date) -> TranscriptItem {
        TranscriptItem(id: id, kind: .assistant(text: "", reasoning: "Step \(id).", streaming: false), timestamp: at)
    }

    /// Thinking and tool calls between replies are one accordion, at the first step, and that row
    /// keeps its id when a later step joins. A reply or a message to another bot ends the run.
    @Test func workBetweenRepliesIsOneAccordion() {
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        let early = [thought("r1", at: at), term("t1", "df -h", at: at), thought("r2", at: at)]
        let later = early + [term("t2", "free -h", name: "bash", at: at), thought("r3", at: at), term("t3", "uptime", at: at),
                             TranscriptItem(id: "a1", kind: .assistant(text: "Done.", reasoning: nil, streaming: false), timestamp: at)]
        let before = TranscriptRowModel.build(early, now: at)
        #expect(before.map(\.id) == ["r1"])
        #expect(before[0].steps?.map(\.id) == ["r1", "t1", "r2"])
        #expect(before[0].kindTag == "steps")

        let rows = TranscriptRowModel.build(later, now: at)
        #expect(rows.map(\.id) == ["r1", "a1"], "later steps join the first row")
        #expect(rows[0].steps?.map(\.id) == ["r1", "t1", "r2", "t2", "r3", "t3"])
        #expect(rows.map(\.id).filter { $0 == "r1" }.count == 1)
        let summary = WorkStepSummary.make(rows[0].steps ?? [])
        #expect(summary.title == "6 steps")
        #expect(summary.detail == "terminal · bash")
        #expect(summary.spoken == "6 steps, done. terminal · bash")

        // A reply, then more commands: a new accordion.
        let split = later + [term("t4", "ls", at: at), term("t5", "pwd", at: at)]
        let again = TranscriptRowModel.build(split, now: at)
        #expect(again.map(\.id) == ["r1", "a1", "t4"])
        #expect(again[2].steps?.map(\.id) == ["t4", "t5"])
        #expect(WorkStepSummary.make(again[2].steps ?? []).title == "2 steps")

        // One command is still the accordion, titled with the tool.
        let alone = TranscriptRowModel.build([term("t1", "df -h", at: at)], now: at)
        #expect(alone.map(\.id) == ["t1"])
        #expect(alone[0].steps?.count == 1)
        #expect(WorkStepSummary.make(alone[0].steps ?? []).title == "terminal")

        // A tool still running reads as Working, not as a finished count.
        let live = WorkStepSummary.make([thought("r1", at: at), term("t1", "df -h", at: at, status: .running)])
        #expect(live.title == "Working")
        #expect(live.detail == "terminal")
        #expect(live.spoken == "Working. terminal")

        // Another tool between commands stays in the same accordion: it is a step too.
        let other = ToolActivity(id: "read", name: "read_file", context: "/etc/hosts", status: .done)
        let together = [term("t1", "df -h", at: at),
                        TranscriptItem(id: "read", kind: .tool(other), timestamp: at),
                        term("t2", "free -h", at: at)]
        let parts = TranscriptRowModel.build(together, now: at)
        #expect(parts.map(\.id) == ["t1"])
        #expect(parts[0].steps?.map(\.id) == ["t1", "read", "t2"])

        // A terminal call that messages another bot is not a step to fold in.
        let sent = ToolActivity(id: "dm", name: "terminal", context: "hermes -p work chat -q \"Message from 🤖 default: hold the export\"")
        #expect(sent.delivery != nil)
        let withNote = [term("t1", "df -h", at: at),
                        TranscriptItem(id: "dm", kind: .tool(sent), timestamp: at),
                        term("t2", "free -h", at: at)]
        let noted = TranscriptRowModel.build(withNote, now: at)
        #expect(noted.map(\.id) == ["t1", "dm", "t2"])
        #expect(noted.map(\.kindTag) == ["steps", "tool", "steps"])

        // Only thoughts: one Reasoning accordion, and it is not a reply.
        let thoughts = TranscriptRowModel.build([thought("r1", at: at), thought("r2", at: at)], now: at)
        #expect(thoughts.map(\.kindTag) == ["steps"])
        #expect(WorkStepSummary.make(thoughts[0].steps ?? []).title == "Reasoning · 2")
        #expect(thoughts[0].lastOfRun == false)
    }

    /// Only the newest row fades in, and only once the chat has opened; an empty reply never
    /// does (it takes over the typing bubble on the same spot), and nothing at all while a
    /// history is arriving.
    @MainActor @Test func onlyTheNewestRowFadesIn() {
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        func rows(_ last: TranscriptItem.Kind) -> [TranscriptRowModel] {
            TranscriptRowModel.build([TranscriptItem(id: "u1", kind: .user(text: "go", attachments: []), timestamp: at),
                                      TranscriptItem(id: "last", kind: last, timestamp: at)], now: at)
        }
        #expect(TranscriptView.enteringRowID(rows(.tool(ToolActivity(id: "t", name: "terminal"))), opening: false) == "last")
        #expect(TranscriptView.enteringRowID(rows(.assistant(text: "Hi", reasoning: nil, streaming: true)), opening: false) == "last")
        #expect(TranscriptView.enteringRowID(rows(.assistant(text: "", reasoning: nil, streaming: true)), opening: false) == nil)
        #expect(TranscriptView.enteringRowID(rows(.tool(ToolActivity(id: "t", name: "terminal"))), opening: true) == nil)
        #expect(TranscriptView.enteringRowID([], opening: false) == nil)
    }
}
