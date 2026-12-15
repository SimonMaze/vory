import Foundation
import LinkPresentation
import SwiftUI
import VoryCore

// A link in a conversation, the way Messages shows one: the words stay as written, and under
// them a Link Presentation card (title, picture, site) for each http(s) link. Code is not a
// link the person is being offered, so a URL in a fence or in `ticks` does not get a card.
// The card loads when the message is on screen. A fetch that fails leaves the text, which
// already has the address.

enum LinkPreviews {
    /// How many cards one message will draw. A reply that is a list of addresses stays a list.
    static let limit = 3

    /// http(s) links in the prose of `text`, in the order they appear, without duplicates.
    static func urls(in text: String, limit: Int = LinkPreviews.limit) -> [URL] {
        let prose = prose(in: text)
        guard !prose.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else { return [] }
        let range = NSRange(prose.startIndex..., in: prose)
        var seen = Set<String>()
        var urls: [URL] = []
        detector.enumerateMatches(in: prose, range: range) { match, _, stop in
            guard let raw = match?.url, let url = webURL(raw) else { return }
            guard seen.insert(url.absoluteString).inserted else { return }
            urls.append(url)
            if urls.count >= limit { stop.pointee = true }
        }
        return urls
    }

    /// Paragraphs, headings, quotes, lists, tables, and the link around a picture. Code is left out.
    private static func prose(in text: String) -> String {
        var parts: [String] = []
        for block in MarkdownParser.blocks(from: text) {
            switch block {
            case .paragraph(let body), .heading(_, let body), .quote(let body):
                parts.append(withoutInlineCode(body))
            case .list(let items):
                parts.append(contentsOf: items.map { withoutInlineCode($0.text) })
            case .table(let table):
                parts.append(contentsOf: (table.header + table.rows.flatMap { $0 }).map(withoutInlineCode))
            case .image(_, _, let link):
                if let link { parts.append(link) }
            case .code, .math, .rule:
                break
            }
        }
        return parts.joined(separator: "\n")
    }

    private static func withoutInlineCode(_ text: String) -> String {
        guard text.contains("`"),
              let expression = try? NSRegularExpression(pattern: "`+[^`]*`+")
        else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return expression.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
    }

    /// A page the card can load. Anything else (a file, a gateway path, a bare word) is not one.
    private static func webURL(_ url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        guard let host = url.host(), !host.isEmpty else { return nil }
        return url
    }
}

/// One metadata fetch per address, kept for the rest of the session so a row that scrolls
/// away and back does not load the page again.
@MainActor
final class LinkPreviewLoader {
    static let shared = LinkPreviewLoader()

    private var metadata: [URL: LPLinkMetadata] = [:]
    private var order: [URL] = []
    private var failed = Set<URL>()
    private var inflight: [URL: Holder] = [:]

    func load(_ url: URL) async -> LPLinkMetadata? {
        if let hit = metadata[url] { return hit }
        if failed.contains(url) { return nil }
        if let holder = inflight[url] {
            await holder.wait()
            return metadata[url]
        }
        let holder = Holder()
        inflight[url] = holder
        holder.provider.timeout = 8
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            holder.provider.startFetchingMetadata(for: url) { metadata, _ in
                holder.finish(metadata) { continuation.resume() }
            }
        }
        let value = holder.value
        inflight[url] = nil
        if let value {
            metadata[url] = value
            order.append(url)
            if order.count > 40, let oldest = order.first {
                order.removeFirst()
                metadata[oldest] = nil
            }
        } else {
            failed.insert(url)
        }
        holder.open()
        return value
    }

    /// The in-flight fetch. Metadata is not `Sendable`, so it stays in this box and is read
    /// back on the main actor after the fetch resumes.
    private final class Holder: @unchecked Sendable {
        let provider = LPMetadataProvider()
        var value: LPLinkMetadata?
        private let lock = NSLock()
        private var resumed = false
        private var opened = false
        private var waiters: [CheckedContinuation<Void, Never>] = []

        func finish(_ metadata: LPLinkMetadata?, resume: () -> Void) {
            lock.lock()
            if resumed {
                lock.unlock()
                return
            }
            resumed = true
            value = metadata
            lock.unlock()
            resume()
        }

        func wait() async {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                lock.lock()
                if opened {
                    lock.unlock()
                    continuation.resume()
                } else {
                    waiters.append(continuation)
                    lock.unlock()
                }
            }
        }

        func open() {
            lock.lock()
            opened = true
            let pending = waiters
            waiters.removeAll()
            lock.unlock()
            pending.forEach { $0.resume() }
        }
    }
}

/// The cards under a message. Nothing, when the message has no web link.
struct ConversationLinks: View {
    var text: String

    var body: some View {
        let urls = LinkPreviews.urls(in: text)
        if !urls.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(urls, id: \.absoluteString) { url in
                    ConversationLinkCard(url: url)
                }
            }
            .frame(maxWidth: 320, alignment: .leading)
        }
    }
}

/// One card. While the page is loading, a quiet placeholder holds the height so the thread
/// does not jump when the title arrives. A page that does not answer leaves no card.
private struct ConversationLinkCard: View {
    var url: URL
    @State private var metadata: LPLinkMetadata?
    @State private var failed = false

    var body: some View {
        Group {
            if let metadata {
                LinkCard(metadata: metadata)
                    .clipShape(.rect(cornerRadius: 12))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("link.preview")
                    .accessibilityLabel(metadata.title ?? url.host() ?? url.absoluteString)
            } else if !failed {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(.tertiarySystemFill))
                    .frame(height: 72)
                    .overlay(alignment: .leading) {
                        Text(url.host() ?? url.absoluteString)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                    }
                    .accessibilityLabel("Loading preview of \(url.host() ?? url.absoluteString)")
            }
        }
        .task(id: url) {
            let loaded = await LinkPreviewLoader.shared.load(url)
            metadata = loaded
            failed = loaded == nil
        }
    }
}

#if os(macOS)
private struct LinkCard: NSViewRepresentable {
    var metadata: LPLinkMetadata

    func makeNSView(context: Context) -> LPLinkView {
        LPLinkView(metadata: metadata)
    }

    func updateNSView(_ view: LPLinkView, context: Context) {
        view.metadata = metadata
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: LPLinkView, context: Context) -> CGSize? {
        // Measuring by laying the view out here is illegal: SwiftUI calls this during AppKit's
        // constraint pass, and -layoutSubtreeIfNeeded re-enters that pass until it crashes.
        let width = proposal.width ?? 320
        return CGSize(width: width, height: Self.cardHeight(nsView.intrinsicContentSize.height, nsView.fittingSize.height))
    }

    /// A height the card can use without being laid out. LPLinkView reports nothing useful until
    /// AppKit has sized it once, and the fallback keeps the row steady until then.
    private static func cardHeight(_ intrinsic: CGFloat, _ fitting: CGFloat) -> CGFloat {
        for raw in [intrinsic, fitting] where raw > 24 && raw < 10_000 {
            return min(raw, 360)
        }
        return 168
    }
}
#else
private struct LinkCard: UIViewRepresentable {
    var metadata: LPLinkMetadata

    func makeUIView(context: Context) -> LPLinkView {
        LPLinkView(metadata: metadata)
    }

    func updateUIView(_ view: LPLinkView, context: Context) {
        view.metadata = metadata
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: LPLinkView, context: Context) -> CGSize? {
        let width = proposal.width ?? 320
        let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        let height = fitted.height > 24 && fitted.height < 10_000 ? min(fitted.height, 360) : 168
        return CGSize(width: width, height: height)
    }
}
#endif
