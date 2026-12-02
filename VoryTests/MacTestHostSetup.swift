#if os(macOS)
import Foundation
import Testing
@testable import VoryCore

/// The Mac test bundle's principal class (VoryMacTests' NSPrincipalClass). XCTest makes one when it loads the bundle,
/// before any test runs, and it points the Keychain at its in-memory store for the whole run (#803). The Mac test host
/// is built without the Keychain entitlement, so every real call fails with errSecMissingEntitlement (-34018), and a
/// test that saves a gateway then reads the saved list as unreadable. A host signed with the entitlement would share
/// the installed Mac app's group, so a test's gateways would land in the saved list on that Mac. The iOS tests keep
/// the simulator's Keychain.
@objc(MacTestHostSetup) final class MacTestHostSetup: NSObject {
    override init() {
        Keychain.memoryOnly = true
        super.init()
    }
}

/// The setup ran before the tests. A run where the principal class wasn't made fails here, by name.
@Suite struct MacTestHostSetupTests {
    @Test func theMacTestHostKeepsTheKeychainInMemory() {
        #expect(Keychain.memoryOnly)
    }
}
#endif
