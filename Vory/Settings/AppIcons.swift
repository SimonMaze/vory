import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Home Screen icons. Blue is the icon the app ships with (`Shared/AppIcon.icon`); every other
/// choice is an alternate icon whose name is its `.icon` file, listed in the iOS target's
/// `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`. The light stops are the cloud's SVG gradient
/// and the dark stops are the icon's dark-appearance fill, so the preview matches the icon.
/// The Mac has no alternate icons, so the setting is on iPhone and iPad only.
enum AppIcons {
    static let storageKey = "app.icon"
    static let primaryID = "blue"

    struct Option: Identifiable, Equatable {
        var id: String
        var name: String
        /// Passed to `setAlternateIconName`. Nil is the primary icon.
        var alternateName: String?
        /// Cloud gradient in light appearance, top to bottom, as `#rrggbb`.
        var lightHex: [String]
        /// Cloud gradient in dark appearance, top to bottom, as `r,g,b` in sRGB.
        var darkSRGB: [String]

        var light: [Color] { lightHex.compactMap { Color(hex: $0) } }
        var dark: [Color] {
            darkSRGB.compactMap { stop in
                let c = stop.split(separator: ",").compactMap { Double($0) }
                guard c.count == 3 else { return nil }
                return Color(red: c[0], green: c[1], blue: c[2])
            }
        }
    }

    static let options: [Option] = [
        Option(id: "blue", name: "Blue", alternateName: nil,
               lightHex: ["#3ec4ee", "#1f86c6", "#0b2868"],
               darkSRGB: ["0.5800,0.8900,1.0000", "0.2000,0.6000,0.9200"]),
        Option(id: "indigo", name: "Indigo", alternateName: "AppIconIndigo",
               lightHex: ["#c7d2fe", "#6366f1", "#312e81"],
               darkSRGB: ["0.7800,0.8200,1.0000", "0.3900,0.3600,0.9100"]),
        Option(id: "teal", name: "Teal", alternateName: "AppIconTeal",
               lightHex: ["#99f6e4", "#14b8a6", "#115e59"],
               darkSRGB: ["0.6000,0.9600,0.9000", "0.0800,0.6200,0.5800"]),
        Option(id: "green", name: "Green", alternateName: "AppIconGreen",
               lightHex: ["#bbf7d0", "#22c55e", "#166534"],
               darkSRGB: ["0.7300,0.9800,0.8000", "0.1300,0.7200,0.4000"]),
        Option(id: "orange", name: "Orange", alternateName: "AppIconOrange",
               lightHex: ["#fed7aa", "#f97316", "#9a3412"],
               darkSRGB: ["1.0000,0.8200,0.5500", "0.9000,0.4500,0.1200"]),
        Option(id: "pink", name: "Pink", alternateName: "AppIconPink",
               lightHex: ["#fbcfe8", "#ec4899", "#9d174d"],
               darkSRGB: ["1.0000,0.7500,0.8600", "0.8600,0.2500,0.5000"]),
        Option(id: "purple", name: "Purple", alternateName: "AppIconPurple",
               lightHex: ["#e9d5ff", "#a855f7", "#6b21a8"],
               darkSRGB: ["0.9100,0.7800,1.0000", "0.5800,0.2800,0.8800"]),
        Option(id: "graphite", name: "Graphite", alternateName: "AppIconGraphite",
               lightHex: ["#e4e4e7", "#71717a", "#3f3f46"],
               darkSRGB: ["0.9000,0.9000,0.9300", "0.5500,0.5500,0.6000"]),
    ]

    static var primary: Option { options[0] }

    static func option(id: String) -> Option { options.first { $0.id == id } ?? primary }

    static func option(alternateName: String?) -> Option { options.first { $0.alternateName == alternateName } ?? primary }

    #if os(iOS)
    /// Asks iOS to show this icon. The system confirms it with the person; a failure leaves the
    /// icon where it was.
    @MainActor
    static func apply(_ option: Option) async throws {
        guard UIApplication.shared.supportsAlternateIcons else { throw ChangeError.unsupported }
        let name = option.alternateName
        if UIApplication.shared.alternateIconName == name { return }
        try await UIApplication.shared.setAlternateIconName(name)
    }

    private enum ChangeError: LocalizedError {
        case unsupported
        var errorDescription: String? { "This device can't change its app icon." }
    }
    #endif
}

#if os(iOS)
struct AppIconView: View {
    var body: some View {
        SettingsList {
            SettingsHeaderSection(title: "App Icon", symbol: "app.fill", color: .blue,
                                  description: "The same cloud, in a different colour, on the Home Screen, in the App Library and in Spotlight.")
            Section {
                AppIconPicker()
            } footer: {
                Text("iOS asks you to confirm before the icon changes.")
            }
        }
    }
}

private struct AppIconPicker: View {
    @AppStorage(AppIcons.storageKey) private var appIconID = AppIcons.primaryID
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var busy = false
    @State private var failure: String?

    private var perRow: Int { typeSize.isAccessibilitySize ? 2 : 4 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            let rows = stride(from: 0, to: AppIcons.options.count, by: perRow).map { start in
                Array(AppIcons.options[start..<min(start + perRow, AppIcons.options.count)])
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: 4) {
                    ForEach(row) { option in
                        iconButton(option)
                    }
                    if row.count < perRow {
                        ForEach(0..<(perRow - row.count), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity).accessibilityHidden(true)
                        }
                    }
                }
            }
            if let failure {
                Text(failure).font(.footnote).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("settings.appIcon")
        .onAppear {
            // SpringBoard is the truth: a stored choice the system does not have falls back to Blue.
            // Left alone while a change is in flight, or the check would put the old icon back.
            guard !busy else { return }
            let live = AppIcons.option(alternateName: UIApplication.shared.alternateIconName).id
            if appIconID != live { appIconID = live }
        }
    }

    private func iconButton(_ option: AppIcons.Option) -> some View {
        let chosen = appIconID == option.id
        return Button { select(option) } label: {
            VStack(spacing: 6) {
                AppIconBadge(option: option, selected: chosen)
                Text(option.name)
                    .font(.caption)
                    .foregroundStyle(chosen ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderless)
        .disabled(busy)
        .accessibilityLabel(option.name)
        .accessibilityHint("Sets the Home Screen icon")
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("settings.appIcon.\(option.id)")
    }

    private func select(_ option: AppIcons.Option) {
        guard !busy, option.id != appIconID else { return }
        let previous = appIconID
        appIconID = option.id
        busy = true
        failure = nil
        Task {
            do {
                try await AppIcons.apply(option)
            } catch {
                appIconID = previous
                failure = error.localizedDescription
            }
            busy = false
        }
    }
}

/// A small drawing of an icon: the white (or night) tile, the cloud in that colour, the two eyes.
private struct AppIconBadge: View {
    var option: AppIcons.Option
    var selected: Bool
    @Environment(\.colorScheme) private var colorScheme

    private let side: CGFloat = 60

    var body: some View {
        let dark = colorScheme == .dark
        let radius = side * 0.2237
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(dark ? Color(red: 0.05, green: 0.055, blue: 0.08) : Color.white)
            AppIconCloud(colors: dark ? option.dark : option.light)
                .padding(side * 0.15)
                .rotationEffect(.degrees(-8))
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.primary.opacity(dark ? 0.22 : 0.14), lineWidth: 1)
        }
        .overlay {
            RoundedRectangle(cornerRadius: radius + 3, style: .continuous)
                .strokeBorder(selected ? Color.vory : Color.clear, lineWidth: 2.5)
                .padding(-4)
        }
        .padding(5)
        .accessibilityHidden(true)
    }
}

private struct AppIconCloud: View {
    var colors: [Color]

    var body: some View {
        Canvas { context, size in
            let box = CGRect(origin: .zero, size: size)
            context.fill(BotFace.bodyPath("cloud", in: box, time: 0, active: false), with: .linearGradient(
                Gradient(colors: colors),
                startPoint: CGPoint(x: size.width / 2, y: 0),
                endPoint: CGPoint(x: size.width / 2, y: size.height)))
            let eyes = BotFace.eyePaths(BotLookSpec(shape: "cloud", eyes: "classic", hex: "#0D0D12"), size: size, time: 0, active: false)
            context.fill(eyes.path, with: .color(Color(red: 0.051, green: 0.051, blue: 0.071)))
        }
    }
}
#endif
