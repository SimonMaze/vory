import Foundation
import Testing
@testable import Vory

/// Which addresses in a message become a Messages-style card.
@Suite struct LinkPreviewTests {
    @Test func aBareAddressAndAMarkdownLinkAreBothCards() {
        let urls = LinkPreviews.urls(in: "See [Apple](https://www.apple.com/iphone) and https://example.com/docs.")
        #expect(urls.map(\.absoluteString) == ["https://www.apple.com/iphone", "https://example.com/docs"])
    }

    @Test func aRepeatedAddressIsOneCard() {
        let urls = LinkPreviews.urls(in: "https://example.com/a and again https://example.com/a")
        #expect(urls.map(\.absoluteString) == ["https://example.com/a"])
    }

    @Test func codeDoesNotBecomeACard() {
        let text = """
        The page is https://kept.example/real.

        ```
        curl https://secret.example/in-a-fence
        ```

        The sample is `https://secret.example/inline`.
        """
        let urls = LinkPreviews.urls(in: text)
        #expect(urls.compactMap { $0.host() } == ["kept.example"])
    }

    @Test func aPictureIsNotACardAndTheLinkAroundItIs() {
        let urls = LinkPreviews.urls(in: "[![chart](https://cdn.example/chart.png)](https://example.com/report)")
        #expect(urls.map(\.absoluteString) == ["https://example.com/report"])
    }

    @Test func onlyWebAddressesAndOnlyThree() {
        let text = """
        file:///tmp/a https://one.example https://two.example
        https://three.example https://four.example
        """
        let urls = LinkPreviews.urls(in: text)
        #expect(urls.compactMap { $0.host() } == ["one.example", "two.example", "three.example"])
        #expect(LinkPreviews.urls(in: "not a link").isEmpty)
    }
}
