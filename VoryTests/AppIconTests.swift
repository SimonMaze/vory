import Foundation
import Testing
@testable import Vory

/// The icon choices and the Icon Composer files are one list: Blue is the icon the app ships
/// with, and every other name is an alternate icon on disk.
@Suite struct AppIconTests {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    @Test func blueIsTheIconTheAppShipsWith() {
        #expect(AppIcons.primary.id == "blue")
        #expect(AppIcons.primary.alternateName == nil)
        #expect(AppIcons.options.first?.id == "blue")
    }

    @Test func theOtherIconsEachHaveTheirOwnName() {
        let names = AppIcons.options.compactMap(\.alternateName)
        #expect(names.count == AppIcons.options.count - 1)
        #expect(Set(names).count == names.count)
        #expect(Set(AppIcons.options.map(\.id)).count == AppIcons.options.count)
    }

    @Test func anIconTheAppDoesNotHaveIsBlue() {
        #expect(AppIcons.option(id: "missing").id == "blue")
        #expect(AppIcons.option(alternateName: "AppIconMissing").id == "blue")
        #expect(AppIcons.option(alternateName: nil).id == "blue")
        #expect(AppIcons.option(alternateName: "AppIconTeal").id == "teal")
    }

    @Test func eachChoiceIsTheIconFileItNames() throws {
        for option in AppIcons.options {
            let folder = option.alternateName.map { "Vory/AppIcons/\($0).icon" } ?? "Shared/AppIcon.icon"
            let icon = repoRoot.appendingPathComponent(folder)
            let svg = try String(contentsOf: icon.appendingPathComponent("Assets/Cloud.svg"), encoding: .utf8)
            for hex in option.lightHex {
                #expect(svg.contains("stop-color=\"\(hex)\""), "\(option.name) is missing \(hex)")
            }
            let json = try String(contentsOf: icon.appendingPathComponent("icon.json"), encoding: .utf8)
            for stop in option.darkSRGB {
                #expect(json.contains("srgb:\(stop),1"), "\(option.name) is missing \(stop)")
            }
        }
    }

    #if os(iOS)
    @Test func theBuiltAppOffersEveryAlternateIcon() throws {
        // The raw plist, so the iPad key is still there when the test runs on an iPhone.
        let url = Bundle.main.bundleURL.appendingPathComponent("Info.plist")
        let raw = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        let info = try #require(raw as? [String: Any])
        let expected = Set(AppIcons.options.compactMap(\.alternateName))
        for key in ["CFBundleIcons", "CFBundleIcons~ipad"] {
            let icons = try #require(info[key] as? [String: Any], "\(key) missing from the built app")
            let alternates = try #require(icons["CFBundleAlternateIcons"] as? [String: Any], "\(key) has no alternate icons")
            #expect(Set(alternates.keys) == expected)
        }
    }
    #endif
}
