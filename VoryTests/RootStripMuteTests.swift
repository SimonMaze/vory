#if os(iOS)
import Testing
import UIKit
@testable import Vory

/// #799: the root reader's accessibility guard. An empty element list goes only on views
/// of ours under an invisible root; anything else is refused and nothing is set. And the controller the root reader mounts
/// mutes exactly its own view and its root Reader's view, at alpha 0, with nothing of ours drawn in the Reader.
@MainActor @Suite struct RootStripMuteTests {
    @Test func aRootAtAlphaZeroAndItsChildAreBothMuted() {
        let root = UIView(), child = UIView()
        root.addSubview(child)
        root.alpha = 0
        #expect(RootStripReader.muteAccessibility([root, child], under: root, stopsInDebug: false))
        #expect(root.accessibilityElements?.isEmpty == true)
        #expect(child.accessibilityElements?.isEmpty == true)
    }

    @Test func aVisibleRootWithContentIsRefused() {
        let root = UIView(), label = UILabel()
        label.text = "Visible"
        root.addSubview(label)
        root.alpha = 1
        #expect(!RootStripReader.muteAccessibility([root, label], under: root, stopsInDebug: false))
        #expect(root.accessibilityElements == nil)
        #expect(label.accessibilityElements == nil)
    }

    @Test func aViewOutsideTheRootIsRefused() {
        let root = UIView(), outside = UIView()
        root.alpha = 0
        #expect(!RootStripReader.muteAccessibility([root, outside], under: root, stopsInDebug: false))
        #expect(root.accessibilityElements == nil)
        #expect(outside.accessibilityElements == nil)
    }

    @Test func theControllerMutesExactlyItsViewAndItsReadersView() throws {
        let nav = RootStripReader.makeController(geometry: nil)
        // In a window on the test host's scene, so UIKit puts the Reader's view inside the controller's and lays it out.
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 466, height: 678)
        window.rootViewController = nav
        window.isHidden = false
        window.layoutIfNeeded()
        defer { window.isHidden = true }
        let reader = nav.viewControllers.first
        #expect(reader is StripMarkerReader.Reader)
        #expect(nav.view.alpha == 0)
        #expect(!nav.view.isUserInteractionEnabled)
        #expect(nav.view.accessibilityElements?.isEmpty == true)
        #expect(reader?.view.accessibilityElements?.isEmpty == true)
        // Nothing else of the controller's is muted: its bar keeps its own.
        #expect(nav.navigationBar.accessibilityElements == nil)
        // The Reader draws nothing of its own.
        #expect(reader?.view.subviews.isEmpty == true)
    }
}
#endif
