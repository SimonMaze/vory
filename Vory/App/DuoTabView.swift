import CoreGraphics
import Foundation
import Observation
import SwiftUI
import VoryCore
#if os(iOS)
import UIKit
#endif

/// Pure, platform-independent rules for the iPhone Duo's stock navigation bars and `TabView`
/// (CODE-STOCKTABS). Compiled on both iOS and macOS so unit tests share it cleanly.
enum DuoPoseRules {
    /// Whether this window belongs to an iPhone Duo in any pose:
    /// - Closed (`466×678`) and open on its side / book (`951×669`): `barsVertical` or `statusStrip`.
    /// - Open upright / laptop (`669×951`): `hasFold`, `statusInCorner`, or `remembered` from an earlier Duo pose.
    /// Every non-Duo iPhone (`402×874`, `375×667`) and iPad (`820×1180`) has all five false.
    nonisolated static func isDuo(
        barsVertical: Bool,
        statusStrip: Bool,
        hasFold: Bool,
        statusInCorner: Bool,
        remembered: Bool
    ) -> Bool {
        barsVertical || statusStrip || hasFold || statusInCorner || remembered
    }

    /// A window shape key (size + top/trailing safe insets), matching `HomeLaunchFold`.
    nonisolated static func shapeKey(size: CGSize, safeTop: CGFloat, safeTrailing: CGFloat) -> String {
        String(format: "%.0fx%.0f t%.0f r%.0f", size.width, size.height, safeTop, safeTrailing)
    }

    /// Canonical top-to-bottom order of navigation items in the Duo's vertical side strip
    /// above Apple's stock `TabView` at the foot.
    nonisolated static let verticalStripOrder: [String] = [
        "chats.search",
        "chats.profile",
        "chats.new",
    ]
}

/// Shared stock styling rules for the Duo's vertical strip toolbar items.
/// Search, Compose, and Chat options (`chat.more`) use `.primary` (black in light mode, white in
/// dark mode) instead of the app accent tint; stock Back uses UIKit's label color and Filter keeps
/// its stock look.
enum DuoStripStyle {
    nonisolated static let actionTint: Color = .primary

    nonisolated static func usesPrimaryTint(for id: String) -> Bool {
        id == "chats.search" || id == "chats.new" || id == "chat.more"
    }
}

/// Stable `ToolbarItem(id:)` identifiers shared across Duo root pages and open chats so UIKit's
/// `UIBarButtonItem.identifier` transition matcher morphs items symmetrically on both push and pop
/// (including interactive swipe back).
enum DuoStripItemID {
    nonisolated static let search = "duo.strip.search"
    nonisolated static let leading = "duo.strip.leading"
    nonisolated static let trailing = "duo.strip.trailing"
    nonisolated static let chatsFilter = "duo.chats.filter"
}

/// Pure presentation model for the Duo's stock Compose toolbar button and its Tap Default setting.
enum DuoComposeMenuModel {
    struct State: Equatable, Sendable {
        var tapAction: ComposeAction
        var skipMenu: Bool
        var symbol: String
        var accessibilityLabel: String
        var accessibilityHint: String
        /// With the standalone mic button removed on the Duo, Voice mode stays reachable from Compose
        /// whenever the press-and-hold menu is enabled or Voice mode is selected as the tap default.
        var voiceModeReachableFromCompose: Bool
    }

    nonisolated static func state(tapRaw: String?, skipMenu: Bool, botName: String) -> State {
        let tap = ComposeAction.duoTap(tapRaw)
        let symbol = tap == .voice ? "waveform.badge.mic" : "square.and.pencil"
        let hint = skipMenu
            ? "Tap to \(tap.spoken)"
            : "Tap to \(tap.spoken); press and hold for options"
        return State(
            tapAction: tap,
            skipMenu: skipMenu,
            symbol: symbol,
            accessibilityLabel: "New Chat",
            accessibilityHint: hint,
            voiceModeReachableFromCompose: !skipMenu || tap == .voice
        )
    }

    /// Reads whether Settings › Appearance › New Chat button › Compose menu is turned on.
    nonisolated static func isMenuEnabled(defaults: UserDefaults = .standard) -> Bool {
        !defaults.bool(forKey: ComposeAction.duoSkipMenuKey)
    }

    /// Writes the Settings › Appearance › New Chat button › Compose menu row (`true` turns the menu back on
    /// after `Skip menu (tap only)` turned it off).
    nonisolated static func setMenuEnabled(_ enabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(!enabled, forKey: ComposeAction.duoSkipMenuKey)
    }

    /// Reads both the stored Tap Default and Compose menu setting from `defaults`.
    nonisolated static func state(defaults: UserDefaults = .standard, botName: String) -> State {
        state(
            tapRaw: defaults.string(forKey: ComposeAction.tapKey),
            skipMenu: !isMenuEnabled(defaults: defaults),
            botName: botName
        )
    }
}

/// Observable Duo-only state shared across root views without adding iOS-only stored fields to `AppModel`.
@MainActor @Observable final class DuoState {
    static let shared = DuoState()
    /// True once this device is recognized as an iPhone Duo (seeded from `DuoDeviceMemory` on cold launch
    /// and latched across all poses so stock `TabView` and its vertical strip mount from frame 0 without
    /// flipping after first layout). Always false on non-Duo iPhones, iPads and macOS.
    var isDuo: Bool = {
        #if os(iOS)
        DuoDeviceMemory.shared.isRemembered
        #else
        false
        #endif
    }()
    /// Raised when the user taps Search in the Duo vertical strip on a tab with its own search bar (Bots, Settings).
    struct TabSearchRequest: Equatable {
        let tab: AppModel.AppTab
        let id = UUID()
    }
    var tabSearchRequest: TabSearchRequest?
}

extension AppModel {
    /// Whether this device runs Apple's stock Duo tab bar and navigation bars (`DuoState.shared.isDuo`).
    var isDuo: Bool { DuoState.shared.isDuo }

    /// Navigates to Chats (recording `composeReturnTab` when leaving another tab) and starts a fresh chat.
    func duoStartNewChat() {
        if selectedTab != .bots || composeProfile == nil {
            duoLeaveForChats()
        }
        newChatRequest = UUID()
    }

    /// Opens the full New Message compose sheet (bots, project, first message, files).
    func duoStartNewChatSheet() {
        duoLeaveForChats()
        newChatSheetRequest = UUID()
    }

    /// Starts a fresh voice chat with `profile` (or the current/front bot when nil).
    func duoStartVoiceChat(_ profile: String? = nil) {
        let front = selectedTab == .bots ? composeProfile : nil
        duoLeaveForChats()
        voiceChatRequest = VoiceChatRequest(profile: profile ?? front)
    }

    /// Triggers search from the Duo vertical strip's Search button:
    /// - On Bots or Settings: activates that tab's own native `.searchable` bar.
    /// - On Chats, Home, or any other tab: switches to Chats (if needed) and focuses Chats' native search bar.
    func duoTriggerSearch(from tab: AppModel.AppTab) {
        switch tab {
        case .bots, .settings:
            DuoState.shared.tabSearchRequest = DuoState.TabSearchRequest(tab: tab)
        case .chats:
            focusSearchRequest = UUID()
        default:
            composeReturnTab = nil
            selectedTab = .chats
            focusSearchRequest = UUID()
        }
    }

    private func duoLeaveForChats() {
        composeReturnTab = selectedTab == .chats ? nil : selectedTab
        selectedTab = .chats
    }
}

extension ToolbarContent {
    /// Keeps a stock toolbar item in the horizontal top bar on iOS 27.1+ Duo poses (never moved into the
    /// vertical side strip). No-op on non-Duo devices, older iOS, and macOS.
    @ToolbarContentBuilder
    func duoAxisHorizontalOnly(_ active: Bool) -> some ToolbarContent {
        #if os(iOS)
        if #available(iOS 27.1, *), active {
            self.axisBehavior(.horizontalOnly)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Prefers placing a stock toolbar item in the vertical side strip on iOS 27.1+ Duo vertical poses.
    /// No-op on non-Duo devices, older iOS, and macOS.
    @ToolbarContentBuilder
    func duoAxisVerticalPreferred(_ active: Bool) -> some ToolbarContent {
        #if os(iOS)
        if #available(iOS 27.1, *), active {
            self.axisBehavior(.verticalPreferred)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

#if os(iOS)
/// Persists Duo device recognition and the last settled window geometry so cold launches on an open
/// Duo upright start in stock `TabView` from the first frame before reserved regions settle.
@MainActor final class DuoDeviceMemory {
    static let shared = DuoDeviceMemory()
    static let detectedKey = "vory.duo.detected"
    static let windowKey = "vory.duo.lastWindow"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isRemembered: Bool { defaults.bool(forKey: Self.detectedKey) }

    func markDuo() {
        if !defaults.bool(forKey: Self.detectedKey) {
            defaults.set(true, forKey: Self.detectedKey)
        }
    }

    func noteWindow(bounds: CGRect, safeArea: EdgeInsets) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let values: [Double] = [
            Double(bounds.width), Double(bounds.height),
            Double(safeArea.top), Double(safeArea.leading),
            Double(safeArea.bottom), Double(safeArea.trailing),
        ]
        defaults.set(values, forKey: Self.windowKey)
    }

    /// Seeds `RootView`'s initial `WindowGeometry` from the last settled Duo window; empty on non-Duo devices.
    func launchGeometry() -> WindowGeometry {
        let g = WindowGeometry()
        guard isRemembered,
              let v = defaults.array(forKey: Self.windowKey) as? [Double],
              v.count == 6, v[0] > 0, v[1] > 0 else {
            return g
        }
        g.bounds = CGRect(x: 0, y: 0, width: v[0], height: v[1])
        g.safeArea = EdgeInsets(top: v[2], leading: v[3], bottom: v[4], trailing: v[5])
        g.seeded = true
        return g
    }
}

/// Stock tab label used by `DuoTabView`: uses the custom asset-catalog symbol `"vory.bot"`
/// (`Vory/Resources/Assets.xcassets/vory.bot.symbolset`) for Bots and standard SF Symbols for
/// every other tab, applying per-tab `UIImage.SymbolConfiguration` point sizes on the Duo so all
/// 12 tabs render with equal ink size (mean of ink width and height within 3% of the 12-tab median).
///
/// Why per-tab sizes are needed: the tab icons should look the same size, and SF Symbols are balanced by Apple, not equal.
///
/// Duo only: non-Duo iPhones (`VoryTabBar`), macOS (`MacRootView`), and Settings (`GatewayTile`)
/// keep `VoryOutlineIcon` and unadjusted `AppTab.symbol` untouched.
struct DuoTabLabel: View {
    nonisolated static let botsSymbolName = "vory.bot"

    enum IconSource: Equatable, Sendable {
        case customSymbol(String)
        case systemSymbol(String)
    }

    let tab: AppModel.AppTab

    nonisolated static func iconSource(for tab: AppModel.AppTab) -> IconSource {
        tab == .bots ? .customSymbol(botsSymbolName) : .systemSymbol(tab.symbol)
    }

    /// Stock tab bar symbol name, applying `.fill` where SF Symbols defines a `.fill` variant
    /// (matching Apple's stock iOS tab bar `.symbolVariant(.fill)` resolution).
    nonisolated static func tabBarSymbolName(for tab: AppModel.AppTab) -> String {
        switch tab {
        case .chats: return "bubble.left.and.bubble.right.fill"
        case .dashboard: return "house.fill"
        case .bots: return botsSymbolName
        case .files: return "folder.fill"
        case .sessions: return "list.bullet.rectangle.fill"
        case .cron: return "calendar.badge.clock"
        case .kanban: return "rectangle.split.3x1.fill"
        case .approvals: return "checkmark.shield.fill"
        case .system: return "server.rack"
        case .projects: return "folder.fill"
        case .status: return "waveform.path.ecg"
        case .settings: return "gear"
        }
    }

    /// Per-tab point size (`weight: .regular, scale: .medium`) targeting a uniform 25.0 pt
    /// mean(ink width, ink height) across all 12 tabs on the Duo without redrawing any icon.
    nonisolated static func pointSize(for tab: AppModel.AppTab) -> CGFloat {
        switch tab {
        case .chats: return 19.3
        case .dashboard: return 22.7
        case .bots: return 18.2
        case .files: return 24.6
        case .sessions: return 24.0
        case .cron: return 22.4
        case .kanban: return 24.0
        case .approvals: return 27.9
        case .system: return 24.0
        case .projects: return 24.6
        case .status: return 24.7
        case .settings: return 22.1
        }
    }

    nonisolated static func symbolConfiguration(for tab: AppModel.AppTab) -> UIImage.SymbolConfiguration {
        UIImage.SymbolConfiguration(pointSize: pointSize(for: tab), weight: .regular, scale: .medium)
    }

    /// Returns the exact stock symbol `UIImage` the Duo tab bar receives for `tab`.
    @MainActor static func tabImage(for tab: AppModel.AppTab, compatibleWith traits: UITraitCollection? = nil) -> UIImage? {
        let baseConfig = symbolConfiguration(for: tab)
        let config: UIImage.Configuration = traits.map { baseConfig.withTraitCollection($0) } ?? baseConfig
        let raw: UIImage?
        switch iconSource(for: tab) {
        case .customSymbol(let name):
            raw = UIImage(named: name, in: .main, with: config)
        case .systemSymbol:
            raw = UIImage(systemName: tabBarSymbolName(for: tab), withConfiguration: config)
        }
        return raw?.withRenderingMode(.alwaysTemplate)
    }

    @MainActor static func tabSwiftUIImage(for tab: AppModel.AppTab) -> Image {
        if let image = tabImage(for: tab) {
            return Image(uiImage: image).renderingMode(.template)
        }
        switch iconSource(for: tab) {
        case .customSymbol(let name):
            return Image(name)
        case .systemSymbol(let name):
            return Image(systemName: name)
        }
    }

    var iconSource: IconSource {
        Self.iconSource(for: tab)
    }

    var body: some View {
        Label {
            Text(tab.title)
        } icon: {
            Self.tabSwiftUIImage(for: tab)
        }
    }
}

/// Apple's stock `TabView` host for the iPhone Duo in every pose:
/// - Closed (`466×678`) and open on its side / book (`951×669`): UIKit renders a vertical tab strip at the foot.
/// - Open upright (`669×951`): UIKit renders a standard bottom tab bar.
/// Mounted once and kept alive across all pose transitions so open chats and stacks survive folds.
struct DuoTabView<Content: View>: View {
    @Environment(AppModel.self) private var model
    var tabs: [AppModel.AppTab]
    @ViewBuilder var content: (AppModel.AppTab) -> Content

    private var selection: Binding<AppModel.AppTab> {
        Binding(
            get: { model.selectedTab },
            set: { newTab in
                if model.composeReturnTab != nil { model.composeReturnTab = nil }
                if newTab == model.selectedTab {
                    if model.tabAtRoot[newTab] == false {
                        model.popToRoot[newTab, default: 0] += 1
                    }
                    model.tabReselected[newTab, default: 0] += 1
                } else {
                    model.selectedTab = newTab
                }
            }
        )
    }

    var body: some View {
        TabView(selection: selection) {
            ForEach(tabs, id: \.self) { tab in
                Tab(value: tab) {
                    content(tab)
                        .environment(\.botsLive, model.selectedTab == tab)
                } label: {
                    tabLabel(for: tab)
                }
                .badge(badgeCount(for: tab))
            }
        }
        .tabBarMinimizeBehavior(.automatic)
        #if DEBUG
        .overlay(alignment: .topLeading) {
            if DuoStripImageProbe.isOn {
                DuoStripImageProbe.Readout()
                    .frame(width: 1, height: 1)
                    .allowsHitTesting(false)
            }
        }
        #endif
    }

    func tabLabel(for tab: AppModel.AppTab) -> DuoTabLabel {
        DuoTabLabel(tab: tab)
    }

    private func badgeCount(for tab: AppModel.AppTab) -> Int {
        switch tab {
        case .chats:
            return model.runtime?.needsAttention.count ?? 0
        case .settings:
            if model.runtime?.restartRequired != nil { return 1 }
            return model.companionUpdateAvailable ? 1 : 0
        default:
            return 0
        }
    }
}

/// Stock bot-picker menu button for the Duo strip (and Duo Chats bar).
/// Uses a stock `Label<Text, Image>` whose icon is the current bot's rendered `.alwaysOriginal`
/// `UIImage` (26 pt, preserving the bot's own picture, colors, and glass finish) and whose title
/// is `"Bot: <name>"`, so UIKit creates a native `UIBarButtonItem(title:image:menu:)` (never a
/// hosted `customView`) that opens `ChatListProfileItems()` on one tap and morphs cleanly across
/// navigation transitions.
struct DuoProfileMenuButton: View {
    static let avatarSize: CGFloat = 26

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    private var prefs: ChatListPrefs { ChatListPrefs.shared }

    private var currentProfile: String {
        model.listChipProfile ?? "?"
    }

    private var currentBotLabel: String {
        guard let rt = model.runtime else { return "none" }
        let name = model.listChipProfile ?? rt.selectedProfile ?? ""
        if name.isEmpty { return "none" }
        return rt.profiles.first { $0.name == name }?.label ?? name
    }

    nonisolated static func accessibilityLabel(for botName: String) -> String {
        "Bot: \(botName)"
    }

    @MainActor static func avatarImage(profile: String, scheme: ColorScheme) -> UIImage {
        BotAvatarImage.cached(profile: profile, size: avatarSize, scheme: scheme)
            .withRenderingMode(.alwaysOriginal)
    }

    /// Stock `Label<Text, Image>` for the `Menu` label so SwiftUI lowers it directly to a stock
    /// image-and-title `UIBarButtonItem` (zero `customView`).
    @MainActor static func menuLabel(profile: String, botName: String, scheme: ColorScheme) -> Label<Text, Image> {
        Label {
            Text(accessibilityLabel(for: botName))
        } icon: {
            Image(uiImage: avatarImage(profile: profile, scheme: scheme))
                .renderingMode(.original)
        }
    }

    var body: some View {
        let spoken = Self.accessibilityLabel(for: currentBotLabel)
        Menu {
            ChatListProfileItems()
        } label: {
            Self.menuLabel(profile: currentProfile, botName: currentBotLabel, scheme: colorScheme)
        }
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("chats.profile")
        .id("\(prefs.botColorsRaw)|\(prefs.botAvatarsRaw)|\(prefs.glassAll)|\(colorScheme == .light)")
    }
}

/// Stock Search toolbar button for the Duo vertical strip, tinted `.primary` (black in light mode,
/// white in dark mode) instead of the app accent blue.
struct DuoSearchToolbarButton: View {
    var tint: Color = DuoStripStyle.actionTint
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Search", systemImage: "magnifyingglass")
                .foregroundStyle(tint)
        }
        .tint(tint)
        .accessibilityLabel("Search")
        .accessibilityIdentifier("chats.search")
    }
}

/// Stock Chat options (`chat.more`) toolbar menu for the Duo, tinted `.primary` (black in light
/// mode, white in dark mode) via the same mechanism as `DuoSearchToolbarButton` and
/// `DuoComposeToolbarButton`.
struct DuoMoreToolbarButton<MenuContent: View>: View {
    var tint: Color = DuoStripStyle.actionTint
    var disabled: Bool = false
    @ViewBuilder var menuContent: () -> MenuContent

    var body: some View {
        Menu {
            menuContent()
        } label: {
            Label("Chat options", systemImage: "ellipsis")
                .foregroundStyle(tint)
        }
        .tint(tint)
        .disabled(disabled)
        .accessibilityLabel("Chat options")
        .accessibilityIdentifier("chat.more")
    }
}

/// Stock Compose button for the Duo strip and horizontal navigation bar:
/// - Tap runs Tap Default (`New chat with <bot>`, `Voice mode`, or `New chat with options…`).
/// - Long-press opens the stock menu (`New chat with <bot>`, `Voice mode`, `New chat with options…`, `Tap Default`).
/// - When `Skip menu (tap only)` is chosen, renders a plain stock button running Tap Default.
/// - Tinted `.primary` (black in light mode, white in dark mode) instead of the app accent blue.
struct DuoComposeToolbarButton: View {
    var tint: Color = DuoStripStyle.actionTint
    @Environment(AppModel.self) private var model
    @AppStorage(ComposeAction.tapKey) private var tapRaw = ComposeAction.tapDefault.rawValue
    @AppStorage(ComposeAction.duoSkipMenuKey) private var skipMenu = false

    private var botLabel: String {
        guard let rt = model.runtime else { return "bot" }
        let name = (model.selectedTab == .bots ? model.composeProfile : nil) ?? rt.selectedProfile ?? ""
        return rt.profiles.first { $0.name == name }?.label ?? (name.isEmpty ? "bot" : name)
    }

    private func run(_ action: ComposeAction) {
        switch action {
        case .quick: model.duoStartNewChat()
        case .voice: model.duoStartVoiceChat()
        case .sheet: model.duoStartNewChatSheet()
        case .none: break
        }
    }

    var body: some View {
        let state = DuoComposeMenuModel.state(tapRaw: tapRaw, skipMenu: skipMenu, botName: botLabel)
        Group {
            if state.skipMenu {
                Button {
                    run(state.tapAction)
                } label: {
                    Label("New Chat", systemImage: state.symbol)
                        .foregroundStyle(tint)
                }
            } else {
                Menu {
                    Button {
                        model.duoStartNewChat()
                    } label: {
                        Label("New chat with \(botLabel)", systemImage: "square.and.pencil")
                    }
                    Button {
                        model.duoStartVoiceChat()
                    } label: {
                        Label("Voice mode", systemImage: "waveform.badge.mic")
                    }
                    Button {
                        model.duoStartNewChatSheet()
                    } label: {
                        Label("New chat with options…", systemImage: "slider.horizontal.3")
                    }
                    Divider()
                    Menu {
                        Button {
                            tapRaw = ComposeAction.quick.rawValue
                        } label: {
                            Label("New chat with \(botLabel)", systemImage: state.tapAction == .quick ? "checkmark" : "square.and.pencil")
                        }
                        Button {
                            tapRaw = ComposeAction.voice.rawValue
                        } label: {
                            Label("Voice mode", systemImage: state.tapAction == .voice ? "checkmark" : "waveform.badge.mic")
                        }
                        Button {
                            tapRaw = ComposeAction.sheet.rawValue
                        } label: {
                            Label("New chat with options…", systemImage: state.tapAction == .sheet ? "checkmark" : "slider.horizontal.3")
                        }
                        Divider()
                        Button {
                            skipMenu = true
                        } label: {
                            Label("Skip menu (tap only)", systemImage: "hand.tap")
                        }
                    } label: {
                        Label("Tap Default", systemImage: "hand.tap")
                    }
                } label: {
                    Label("New Chat", systemImage: state.symbol)
                        .foregroundStyle(tint)
                } primaryAction: {
                    run(state.tapAction)
                }
            }
        }
        .tint(tint)
        .disabled(model.runtime == nil)
        .accessibilityLabel(state.accessibilityLabel)
        .accessibilityHint(state.accessibilityHint)
        .accessibilityIdentifier("chats.new")
    }
}

/// Attaches the Duo's stock strip items to any root tab (Home, Bots, Settings, etc. and empty split detail):
/// - Vertical strip poses (`model.tabBarVertical`): Search (`.topBarPinnedTrailing`), Bot (`.topBarLeading`),
///   Compose (`.topBarTrailing`, `.verticalPreferred`), sitting top-to-bottom above Apple's stock `TabView`.
/// - Open Duo upright (`!model.tabBarVertical`): Compose in the horizontal top bar.
struct DuoRootToolbar: ViewModifier {
    @Environment(AppModel.self) private var model
    var tab: AppModel.AppTab
    var includeLeadingBot: Bool = true

    func body(content: Content) -> some View {
        content.toolbar {
            if model.isDuo {
                if #available(iOS 27.1, *), model.tabBarVertical {
                    ToolbarItem(id: DuoStripItemID.search, placement: .topBarPinnedTrailing) {
                        DuoSearchToolbarButton {
                            model.duoTriggerSearch(from: tab)
                        }
                    }
                    .axisBehavior(.verticalPreferred)
                }
                if model.tabBarVertical, includeLeadingBot {
                    ToolbarItem(id: DuoStripItemID.leading, placement: .topBarLeading) {
                        DuoProfileMenuButton()
                    }
                    .duoAxisVerticalPreferred(true)
                }
                ToolbarItem(id: DuoStripItemID.trailing, placement: .topBarTrailing) {
                    DuoComposeToolbarButton()
                }
                .duoAxisVerticalPreferred(model.tabBarVertical)
            }
        }
    }
}

extension View {
    func duoRootToolbar(tab: AppModel.AppTab, includeLeadingBot: Bool = true) -> some View {
        modifier(DuoRootToolbar(tab: tab, includeLeadingBot: includeLeadingBot))
    }
}

/// Compact bot identity button for `ToolbarItem(placement: .principal)` in Open Duo Upright's stock horizontal
/// navigation bar (`ConversationView`), replacing the custom `MorphTopBar` chat header there.
struct DuoChatPrincipalHeader: View {
    @Bindable var chat: ChatSession
    var onProfile: () -> Void
    var onRename: () -> Void
    @AppStorage(ChatStyle.headerShowsTitle) private var headerShowsTitle = false
    @AppStorage(BotNames.storageKey) private var namesRaw = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    private var botLabel: String {
        _ = namesRaw
        return chat.runtime.profiles.first { $0.name == chat.profileName }?.label ?? chat.profileName
    }

    private var headline: String { headerShowsTitle ? chat.title : botLabel }

    private var statusLine: String {
        let goal = chat.isRunning ? ChatGoals.shared.goal(for: chat.storedID) : nil
        let idle = headerShowsTitle ? chat.subtitle : (chat.title.count > 30 ? String(chat.title.prefix(29)) + "…" : chat.title)
        return chat.isRunning ? (goal ?? chat.statusLine ?? "Thinking…") : (chat.showsSyncing ? "Syncing…" : idle)
    }

    var body: some View {
        let open = {
            BotAmbient.shared.tap(profile: chat.profileName, session: chat.storedID)
            BotAmbient.shared.markArrival(profile: chat.profileName)
            onProfile()
        }
        Button(action: open) {
            HStack(spacing: 8) {
                BotAvatar(
                    profile: chat.profileName,
                    size: 32,
                    active: chat.isRunning,
                    mood: BotFaceView.Mood(session: chat.storedID, state: chat.botState)
                )
                .allowsHitTesting(false)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 3) {
                        Text(headline.count > 26 ? String(headline.prefix(25)) + "…" : headline)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.tertiary)
                    }
                    if typeSize < .xxxLarge {
                        Text(statusLine.count > 36 ? String(statusLine.prefix(35)) + "…" : statusLine)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .contextMenu {
            Button(action: onRename) { Label("Rename chat", systemImage: "pencil") }
            Button(action: onProfile) { Label("Bot info", systemImage: "person.text.rectangle") }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Chat info: \(chat.title), \(chat.subtitle)")
        .accessibilityAddTraits([.isButton, .isHeader])
        .accessibilityAction { open() }
        .accessibilityAction(named: "Rename chat", onRename)
        .accessibilityAction(named: "Bot info", onProfile)
        .accessibilityIdentifier("chat.titlePill")
    }
}

#if DEBUG
/// DEBUG-only readout (`-vory-strip-image-probe`) reporting whether each UIKit strip control displays
/// an avatar bitmap image (`avatar` / `avatar-layer` / `avatar-hosted` / `bitmap`) or a system symbol (`symbol`).
/// Format per line: `id|label|kind|w,h`, or `none: <reason>`. Verified absent from Release builds by `relgrep`.
@MainActor enum DuoStripImageProbe {
    nonisolated static let isOn = ProcessInfo.processInfo.arguments.contains("-vory-strip-image-probe")

    static func readout(in window: UIWindow, safeArea overrideSafe: EdgeInsets? = nil) -> String {
        let scan = StripItemsFinder.scanStrip(in: window, safeArea: overrideSafe)
        guard !scan.controls.isEmpty else {
            return scan.emptyReason ?? "none: 0 controls"
        }

        var lines: [String] = []
        for found in scan.controls {
            let (kind, size) = classifyControl(found, in: window)
            let id = clean(found.item.id)
            let label = clean(found.item.label)
            let dims = String(format: "%.1f,%.1f", Double(size.width), Double(size.height))
            lines.append("\(id.isEmpty ? "-" : id)|\(label.isEmpty ? "-" : label)|\(kind)|\(dims)")
        }
        return lines.isEmpty ? "none: 0 classified controls" : lines.joined(separator: "\n")
    }

    private static func classifyControl(_ found: StripItemsFinder.FoundControl, in window: UIWindow) -> (kind: String, size: CGSize) {
        if let view = found.view {
            let direct = classify(in: view)
            if direct.kind != "none" { return direct }
            if let owner = found.ownerView, owner !== view {
                let fromOwner = classify(in: owner, window: window, targetFrame: found.item.frame)
                if fromOwner.kind != "none" { return fromOwner }
            }
            if let parent = (found.ownerView ?? view).superview, parent !== window {
                let fromParent = classify(in: parent, window: window, targetFrame: found.item.frame)
                if fromParent.kind != "none" { return fromParent }
            }
            return direct
        }
        if let owner = found.ownerView {
            let fromOwner = classify(in: owner, window: window, targetFrame: found.item.frame)
            if fromOwner.kind != "none" { return fromOwner }
            if let parent = owner.superview, parent !== window {
                let fromParent = classify(in: parent, window: window, targetFrame: found.item.frame)
                if fromParent.kind != "none" { return fromParent }
            }
        }
        return ("none", .zero)
    }

    static func classify(in control: UIView, window: UIWindow? = nil, targetFrame: CGRect? = nil) -> (kind: String, size: CGSize) {
        let matchBand = targetFrame?.insetBy(dx: -4, dy: -4)

        func viewMatchesBand(_ v: UIView) -> Bool {
            guard let window, let matchBand else { return true }
            let vf = v.convert(v.bounds, to: window)
            return !vf.isEmpty && vf.intersects(matchBand)
        }

        var images: [UIImage] = []
        func collectImages(_ v: UIView, _ depth: Int) {
            guard !v.isHidden, v.alpha > 0.01, v.layer.opacity > 0.01, !(v is ReadoutView) else { return }
            if viewMatchesBand(v) {
                if let btn = v as? UIButton {
                    if let img = btn.currentImage { images.append(img) }
                    if let cfgImg = btn.configuration?.image { images.append(cfgImg) }
                }
                if let iv = v as? UIImageView, let img = iv.image {
                    images.append(img)
                }
            }
            guard depth < 16 else { return }
            for sub in v.subviews { collectImages(sub, depth + 1) }
        }
        collectImages(control, 0)

        if let avatar = images.first(where: { !$0.isSymbolImage && $0.renderingMode == .alwaysOriginal && $0.size.width >= 10 && $0.size.height >= 10 }) {
            return ("avatar", avatar.size)
        }
        if let bitmap = images.first(where: { !$0.isSymbolImage && $0.size.width >= 10 && $0.size.height >= 10 }) {
            return ("bitmap", bitmap.size)
        }
        if let symbol = images.first(where: { $0.isSymbolImage }) {
            return ("symbol", symbol.size)
        }
        if let layerSize = cgImageLayerSize(in: control.layer, window: window, matchBand: matchBand, depth: 0) {
            return ("avatar-layer", layerSize)
        }
        if let hostedSize = hostingViewSize(in: control, window: window, matchBand: matchBand, depth: 0) {
            return ("avatar-hosted", hostedSize)
        }
        return ("none", .zero)
    }

    private static func hostingViewSize(in view: UIView, window: UIWindow?, matchBand: CGRect?, depth: Int) -> CGSize? {
        guard !view.isHidden, view.alpha > 0.01, view.layer.opacity > 0.01, !(view is ReadoutView) else { return nil }
        let name = String(describing: type(of: view))
        if name.contains("Hosting"), view.bounds.width >= 10, view.bounds.height >= 10 {
            if let window, let matchBand {
                let vf = view.convert(view.bounds, to: window)
                if vf.intersects(matchBand) { return view.bounds.size }
            } else {
                return view.bounds.size
            }
        }
        guard depth < 16 else { return nil }
        for sub in view.subviews {
            if let found = hostingViewSize(in: sub, window: window, matchBand: matchBand, depth: depth + 1) { return found }
        }
        return nil
    }

    private static func cgImageLayerSize(in layer: CALayer, window: UIWindow?, matchBand: CGRect?, depth: Int) -> CGSize? {
        guard !layer.isHidden, layer.opacity > 0.01 else { return nil }
        if let contents = layer.contents, CFGetTypeID(contents as AnyObject) == CGImage.typeID,
           layer.bounds.width >= 10, layer.bounds.height >= 10 {
            if let window, let matchBand {
                let lf = layer.convert(layer.bounds, to: window.layer)
                if lf.intersects(matchBand) { return layer.bounds.size }
            } else {
                return layer.bounds.size
            }
        }
        guard depth < 14, let subs = layer.sublayers else { return nil }
        for sub in subs {
            if let found = cgImageLayerSize(in: sub, window: window, matchBand: matchBand, depth: depth + 1) { return found }
        }
        return nil
    }

    private static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "|", with: " ").replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    final class ReadoutView: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            accessibilityRespondsToUserInteraction = false
        }
        required init?(coder: NSCoder) { nil }
        override var isAccessibilityElement: Bool { get { true } set {} }
        override var accessibilityIdentifier: String? { get { "debug.stripitems.images" } set {} }
        override var accessibilityLabel: String? { get { "Debug strip images" } set {} }
        override var accessibilityValue: String? {
            get { window.map { DuoStripImageProbe.readout(in: $0) } ?? "none: no window" }
            set {}
        }
    }

    struct Readout: UIViewRepresentable {
        func makeUIView(context: Context) -> ReadoutView { ReadoutView() }
        func updateUIView(_ uiView: ReadoutView, context: Context) {}
    }
}
#endif
#endif
