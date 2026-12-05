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

/// What happens after the first message (or voice mode) is started from the stock New Message
/// compose sheet: close the sheet, wait for dismissal to finish, and push the new chat onto the
/// current tab's own navigation stack without switching tabs.
enum ComposeSheetCompletion: Equatable, Sendable {
    case closeAndPushOnCurrentTab
}

enum DuoComposeSheetBehavior {
    nonisolated static let afterFirstMessage: ComposeSheetCompletion = .closeAndPushOnCurrentTab
}

/// Request identifying an active stock New Message sheet presented over the current tab
/// without ever changing `AppModel.selectedTab`.
struct DuoComposeSheetRequest: Identifiable, Equatable, Sendable {
    enum Mode: Equatable, Sendable {
        case quick
        case voice
        case options
    }
    let id: UUID
    let mode: Mode
    let initialProfile: String?
    let sourceTab: AppModel.AppTab

    nonisolated init(
        id: UUID = UUID(),
        mode: Mode,
        initialProfile: String? = nil,
        sourceTab: AppModel.AppTab = .chats
    ) {
        self.id = id
        self.mode = mode
        self.initialProfile = initialProfile
        self.sourceTab = sourceTab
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
    /// Active stock New Message sheet presented over whichever tab is currently selected (never switches tabs).
    var composeSheet: DuoComposeSheetRequest?
    /// A started chat or group chat waiting to push onto the originating tab's navigation stack.
    enum ComposedDestination: Hashable {
        case chat(ChatRoute)
        case group(RoomRoute)
    }
    /// Concrete push route wrappers for Duo non-Chats `NavigationStack` destinations so each
    /// `.navigationDestination(for:)` builds `ConversationView` / `RoomView` directly without a
    /// `switch` (`_ConditionalContent`) wrapper or colliding with tab-local `ChatRoute` destinations.
    struct ComposedChatRoute: Hashable {
        let route: ChatRoute
    }
    struct ComposedRoomRoute: Hashable {
        let route: RoomRoute
    }
    struct PendingComposePush: Equatable {
        let tab: AppModel.AppTab
        let destination: ComposedDestination
    }
    /// Staged by `NewChatSheet` on send / voice start and consumed in `.sheet(onDismiss:)` after the
    /// sheet's dismissal transition finishes so modal dismissal and navigation push never overlap.
    var pendingComposePush: PendingComposePush?
    /// Active composed chat/group pushed onto each non-Chats tab's own `NavigationStack`.
    var composedPushByTab: [AppModel.AppTab: ComposedDestination] = [:]
    /// Per-tab `NavigationPath` container so mutating one tab's path never invalidates other tabs.
    @MainActor @Observable final class TabPathBox {
        var path = NavigationPath()
    }
    @ObservationIgnored private var tabPathBoxes: [AppModel.AppTab: TabPathBox] = [:]
    @ObservationIgnored private var tabComposedDepth: [AppModel.AppTab: Int] = [:]

    func pathBox(for tab: AppModel.AppTab) -> TabPathBox {
        if let existing = tabPathBoxes[tab] { return existing }
        let box = TabPathBox()
        tabPathBoxes[tab] = box
        return box
    }

    func pathBinding(for tab: AppModel.AppTab) -> Binding<NavigationPath> {
        let box = pathBox(for: tab)
        return Binding(
            get: { box.path },
            set: { newValue in
                box.path = newValue
                if let depth = self.tabComposedDepth[tab], newValue.count < depth {
                    self.tabComposedDepth.removeValue(forKey: tab)
                    self.composedPushByTab.removeValue(forKey: tab)
                }
            }
        )
    }

    func appendComposed(_ destination: ComposedDestination, on tab: AppModel.AppTab) {
        let box = pathBox(for: tab)
        switch destination {
        case .chat(let route):
            box.path.append(ComposedChatRoute(route: route))
        case .group(let route):
            box.path.append(ComposedRoomRoute(route: route))
        }
        tabComposedDepth[tab] = box.path.count
    }

    func isAtRoot(tab: AppModel.AppTab) -> Bool {
        pathBox(for: tab).path.isEmpty
    }
}

extension AppModel {
    /// Whether this device runs Apple's stock Duo tab bar and navigation bars (`DuoState.shared.isDuo`).
    var isDuo: Bool { DuoState.shared.isDuo }

    private var activeComposeBot: String? {
        let front = selectedTab == .bots ? composeProfile : nil
        let candidate = front ?? runtime?.selectedProfile ?? listChipProfile
        guard let candidate, !candidate.isEmpty else { return nil }
        return candidate
    }

    /// Presents the stock New Message sheet directly over the current tab without changing `selectedTab`.
    func presentComposeSheet(mode: DuoComposeSheetRequest.Mode, initialProfile: String? = nil) {
        DuoState.shared.pendingComposePush = nil
        DuoState.shared.composeSheet = DuoComposeSheetRequest(
            mode: mode,
            initialProfile: initialProfile,
            sourceTab: selectedTab
        )
    }

    /// Opens the stock New Message sheet pre-addressed to the active bot over the current tab (never switches tabs).
    func duoStartNewChat() {
        presentComposeSheet(mode: .quick, initialProfile: activeComposeBot)
    }

    /// Opens the full New Message compose sheet (bots, project, first message, files) over the current tab.
    func duoStartNewChatSheet() {
        presentComposeSheet(mode: .options, initialProfile: nil)
    }

    /// Opens the stock New Message sheet in voice mode over the current tab (never switches tabs).
    func duoStartVoiceChat(_ profile: String? = nil) {
        let target = profile ?? activeComposeBot
        presentComposeSheet(mode: .voice, initialProfile: target)
    }

    /// Non-Duo `VoryTabBar` quick-compose action: keeps non-Duo iPhones' quick-chat circle behavior unchanged.
    func nonDuoStartNewChat() {
        if selectedTab != .bots || composeProfile == nil {
            duoLeaveForChats()
        }
        newChatRequest = UUID()
    }

    /// Non-Duo `VoryTabBar` standalone mic-circle action: keeps non-Duo iPhones' voice circle behavior unchanged.
    func nonDuoStartVoiceChat(_ profile: String? = nil) {
        let front = selectedTab == .bots ? composeProfile : nil
        duoLeaveForChats()
        voiceChatRequest = VoiceChatRequest(profile: profile ?? front)
    }

    /// Stages the chat or group chat started from the New Message sheet so it pushes onto `tab`'s
    /// own navigation stack once the sheet finishes dismissing (never changing `selectedTab`).
    func stageComposedStart(_ start: NewChatSheet.Start, on tab: AppModel.AppTab) {
        let destination: DuoState.ComposedDestination
        switch start {
        case .chat(let profile, let text, let attachments, let cwd, let voice, let initialModel, let initialReasoning):
            destination = .chat(ChatRoute(
                storedID: nil,
                title: nil,
                profile: profile,
                initialText: text,
                initialAttachments: attachments,
                cwd: cwd,
                token: UUID(),
                startVoice: voice,
                initialModel: initialModel,
                initialReasoning: initialReasoning
            ))
        case .group(let room, let text):
            destination = .group(RoomRoute(room: room, initialText: text))
        }
        DuoState.shared.pendingComposePush = DuoState.PendingComposePush(tab: tab, destination: destination)
    }

    /// Runs after the New Message sheet finishes dismissing: pushes the staged chat or group onto
    /// the originating tab's own navigation stack without changing `selectedTab`. On Chats, pushes
    /// onto `chatPath` (or selects into the detail column in wide layout); on every other tab, pushes
    /// onto that tab's stack via `DuoState.shared.composedPushByTab`.
    func consumePendingComposePush() {
        guard let pending = DuoState.shared.pendingComposePush else { return }
        DuoState.shared.pendingComposePush = nil
        if pending.tab == .chats {
            switch pending.destination {
            case .chat(let route):
                if wideLayout {
                    ChatNavigation.select(route, in: &chatPath)
                    chatSelectionID = ChatNavigation.selectionID(of: route)
                } else {
                    ChatNavigation.push(route, onto: &chatPath)
                }
            case .group(let route):
                if wideLayout {
                    ChatNavigation.select(route, in: &chatPath)
                    chatSelectionID = ChatNavigation.selectionID(of: route)
                } else {
                    ChatNavigation.push(route, onto: &chatPath)
                }
                NotificationCenter.default.post(name: .hermesSessionsChanged, object: nil)
            }
        } else {
            DuoState.shared.composedPushByTab[pending.tab] = pending.destination
            #if os(iOS)
            if isDuo {
                DuoState.shared.appendComposed(pending.destination, on: pending.tab)
            }
            #endif
            if case .group = pending.destination {
                NotificationCenter.default.post(name: .hermesSessionsChanged, object: nil)
            }
        }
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

/// Wraps a non-Chats tab's root stack: on iPhone Duo (`model.isDuo`), binds `NavigationStack(path:)`
/// to `DuoState.shared.pathBinding(for: tab)` so composed chats push via stock `.navigationDestination(for:)`
/// (matching Chats' stack push/pop lifecycle). Everywhere else (other iPhones, iPad, macOS), renders plain
/// `NavigationStack` unchanged.
struct DuoTabNavigationStack<Content: View>: View {
    @Environment(AppModel.self) private var model
    var tab: AppModel.AppTab
    @ViewBuilder var content: () -> Content

    var body: some View {
        #if os(iOS)
        if model.isDuo {
            NavigationStack(path: DuoState.shared.pathBinding(for: tab)) {
                content()
                    .navigationDestination(for: DuoState.ComposedChatRoute.self) { composed in
                        ConversationView(route: composed.route)
                    }
                    .navigationDestination(for: DuoState.ComposedRoomRoute.self) { composed in
                        RoomView(room: composed.route.room, initialText: composed.route.initialText)
                    }
            }
        } else {
            NavigationStack {
                content()
            }
        }
        #else
        NavigationStack {
            content()
        }
        #endif
    }
}

/// Pauses root-page bot animations (`\.botsLive`) on iPhone Duo while a destination is pushed
/// over `tab`'s root stack, without affecting pushed destinations or invalidating the outer
/// `NavigationStack` / toolbar modifiers. No-op on non-Duo iPhones, iPad, and macOS.
struct DuoRootLiveScope: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.botsLive) private var tabLive
    var tab: AppModel.AppTab

    func body(content: Content) -> some View {
        #if os(iOS)
        let rootLive = tabLive && (!model.isDuo || DuoState.shared.isAtRoot(tab: tab))
        #else
        let rootLive = tabLive
        #endif
        content
            .environment(\.botsLive, rootLive)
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
/// - For non-Chats tabs on all iPhones (Duo and non-Duo), also hosts the `.navigationDestination(item:)`
///   slot that pushes a chat/group started from the root Compose sheet onto this tab's own `NavigationStack`
///   without changing `model.selectedTab`, plus Duo's pre-configured stock Back item and root bar bridge
///   for clean strip handover and interactive tab-bar return.
struct DuoRootToolbar: ViewModifier {
    @Environment(AppModel.self) private var model
    var tab: AppModel.AppTab
    var includeLeadingBot: Bool = true

    private var composedDestination: Binding<DuoState.ComposedDestination?> {
        Binding(
            get: { DuoState.shared.composedPushByTab[tab] },
            set: { newValue in
                if let newValue {
                    DuoState.shared.composedPushByTab[tab] = newValue
                } else {
                    DuoState.shared.composedPushByTab.removeValue(forKey: tab)
                }
            }
        )
    }

    @MainActor @ToolbarContentBuilder private func stripToolbarItems() -> some ToolbarContent {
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

    @ViewBuilder func body(content: Content) -> some View {
        if tab == .chats {
            content.toolbar { stripToolbarItems() }
        } else if model.isDuo {
            // Match ChatListView's exact modifier order: DuoChatsRootBarBridge, InteractivePopEnabler,
            // then the strip .toolbar (concrete .navigationDestination registrations live outermost on
            // DuoTabNavigationStack, matching ChatsSplitPage).
            content
                .background(DuoChatsRootBarBridge(active: !model.wideLayout, tab: tab))
                .background(InteractivePopEnabler())
                .toolbar { stripToolbarItems() }
        } else {
            content
                .toolbar { stripToolbarItems() }
                .navigationDestination(item: composedDestination) { destination in
                    switch destination {
                    case .chat(let route):
                        ConversationView(route: route).pushedPage()
                    case .group(let route):
                        RoomView(room: route.room, initialText: route.initialText).pushedPage()
                    }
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

/// Stock sheet host presented over `MainTabView` for New Message compose on every tab without ever
/// changing `AppModel.selectedTab`.
/// Closing/canceling without sending leaves the user on the current tab with nothing pushed.
/// Sending the first message (or starting Voice mode) closes the sheet and stages the new chat so
/// `MainTabView`'s `.sheet(onDismiss:)` pushes it onto the current tab's own navigation stack once
/// sheet dismissal finishes.
struct DuoComposeSheetHost: View {
    @Environment(AppModel.self) private var model
    let request: DuoComposeSheetRequest

    private var initialProjectID: String? {
        guard let runtime = model.runtime else { return nil }
        let filter = ChatListPrefs.shared.projectFilter
        return filter.isEmpty || filter == "__none__" ? runtime.projects.activeID : filter
    }

    var body: some View {
        Group {
            if let runtime = model.runtime {
                NewChatSheet(
                    runtime: runtime,
                    initialProjectID: initialProjectID,
                    initialProfile: request.initialProfile,
                    initialVoice: request.mode == .voice
                ) { start in
                    model.stageComposedStart(start, on: request.sourceTab)
                }
            } else {
                ContentUnavailableView("No gateway selected", systemImage: "antenna.radiowaves.left.and.right.slash")
            }
        }
        .sheetFrame()
        .withAppModel()
        #if DEBUG
        .overlay(alignment: .topLeading) {
            if DuoMotionProbe.isOn {
                Color.clear.frame(width: 1, height: 1)
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityIdentifier("debug.motionprobe.tab")
                    .accessibilityValue(model.selectedTab.rawValue)
            }
        }
        #endif
    }
}

/// Uses UIKit's stock `UIViewController.hidesBottomBarWhenPushed` on the pushed chat's navigation stack
/// controller so the Duo's stock tab bar hides with the push and returns interactively alongside the pop
/// (both Back tap and interactive swipe back), instead of SwiftUI's `.toolbar(.hidden, for: .tabBar)`
/// which lags ~400 ms after the pop finishes.
///
/// When SwiftUI attaches this child controller after `UINavigationController.pushViewController` has
/// already begun reading `hidesBottomBarWhenPushed`, a transition-coordinator fallback hides and restores
/// `UITabBarController.setTabBarHidden(_:animated:)` inside `transitionCoordinator.animate(alongsideTransition:)`
/// so both push and interactive swipe-back remain 100% locked to the transition (reverting on canceled swipes).
struct DuoTabBarHider: UIViewControllerRepresentable {
    var active: Bool

    func makeUIViewController(context: Context) -> Controller { Controller(active: active) }
    func updateUIViewController(_ c: Controller, context: Context) { c.setActive(active) }
    static func dismantleUIViewController(_ c: Controller, coordinator: ()) { c.restoreOnDetach() }

    static func nearestNavStackChild(from vc: UIViewController) -> (stackVC: UIViewController, nav: UINavigationController)? {
        var cursor: UIViewController? = vc
        while let current = cursor {
            if let nav = current.parent as? UINavigationController {
                return (current, nav)
            }
            cursor = current.parent
        }
        return nil
    }

    static func tabBarVisiblyOnScreen(_ tbc: UITabBarController) -> Bool {
        if #available(iOS 18.0, *), tbc.isTabBarHidden { return false }
        let bar = tbc.tabBar
        guard let window = bar.window, !bar.isHidden, bar.alpha > 0.01, bar.layer.opacity > 0.01 else { return false }
        let frame = bar.convert(bar.bounds, to: window)
        return !frame.isEmpty && frame.intersects(window.bounds)
    }

    final class Controller: UIViewController {
        private var active: Bool
        private var didCoordinateHide = false
        private var restoreScheduledForCoordinatorID: ObjectIdentifier?
        private weak var coordinatedTBC: UITabBarController?
        private weak var coordinatedNav: UINavigationController?

        init(active: Bool) {
            self.active = active
            super.init(nibName: nil, bundle: nil)
        }
        required init?(coder: NSCoder) { nil }

        override func loadView() {
            let v = UIView()
            v.isUserInteractionEnabled = false
            v.isHidden = true
            view = v
        }

        func setActive(_ active: Bool) {
            let wasActive = self.active
            self.active = active
            applyHidesBottomBar()
            if wasActive, !active, didCoordinateHide {
                restoreTabBarImmediately()
            }
        }

        override func willMove(toParent parent: UIViewController?) {
            super.willMove(toParent: parent)
            if let parent {
                applyHidesBottomBar(startingFrom: parent)
            } else {
                restoreOnDetach()
            }
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            applyHidesBottomBar()
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            applyHidesBottomBar()
            guard active, let pair = DuoTabBarHider.nearestNavStackChild(from: self),
                  pair.stackVC !== pair.nav.viewControllers.first,
                  let tbc = pair.nav.tabBarController else { return }
            coordinatedTBC = tbc
            coordinatedNav = pair.nav
            restoreScheduledForCoordinatorID = nil
            if #available(iOS 18.0, *) {
                let tc = pair.stackVC.transitionCoordinator ?? pair.nav.transitionCoordinator
                let scheduled = tc?.animate(alongsideTransition: { [weak self, weak tbc] _ in
                    guard let self, self.active, let tbc else { return }
                    if DuoTabBarHider.tabBarVisiblyOnScreen(tbc),
                       (tbc.tabBar.layer.animationKeys()?.isEmpty ?? true) {
                        tbc.setTabBarHidden(true, animated: false)
                        self.didCoordinateHide = true
                    }
                }, completion: { [weak self, weak tbc] ctx in
                    if ctx.isCancelled, let self, self.didCoordinateHide {
                        if let tbc, tbc.isTabBarHidden {
                            tbc.setTabBarHidden(false, animated: false)
                        }
                        self.didCoordinateHide = false
                    }
                }) ?? false
                if !scheduled, DuoTabBarHider.tabBarVisiblyOnScreen(tbc) {
                    tbc.setTabBarHidden(true, animated: false)
                    didCoordinateHide = true
                }
            }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            applyHidesBottomBar()
            guard active, !didCoordinateHide,
                  let pair = DuoTabBarHider.nearestNavStackChild(from: self),
                  pair.stackVC !== pair.nav.viewControllers.first,
                  let tbc = pair.nav.tabBarController else { return }
            coordinatedTBC = tbc
            coordinatedNav = pair.nav
            if #available(iOS 18.0, *), DuoTabBarHider.tabBarVisiblyOnScreen(tbc) {
                tbc.setTabBarHidden(true, animated: false)
                didCoordinateHide = true
            }
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard didCoordinateHide else { return }
            let pair = DuoTabBarHider.nearestNavStackChild(from: self)
            let nav = pair?.nav ?? navigationController ?? coordinatedNav
            let tbc = nav?.tabBarController ?? coordinatedTBC
            let popping: Bool = {
                if let pair {
                    if pair.stackVC.isMovingFromParent { return true }
                    if !pair.nav.viewControllers.contains(where: { $0 === pair.stackVC }) { return true }
                    if pair.nav.viewControllers.count <= 1 { return true }
                }
                return isMovingFromParent || parent == nil
            }()
            guard popping, let tbc else { return }
            restoreTabBar(using: tbc, tc: pair?.stackVC.transitionCoordinator ?? nav?.transitionCoordinator)
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            guard didCoordinateHide else { return }
            let pair = DuoTabBarHider.nearestNavStackChild(from: self)
            let stillInStack = pair.map { p in p.nav.viewControllers.contains(where: { $0 === p.stackVC }) } ?? false
            if !stillInStack {
                restoreTabBarImmediately()
            }
        }

        func restoreOnDetach() {
            guard didCoordinateHide else { return }
            let pair = DuoTabBarHider.nearestNavStackChild(from: self)
            if let pair,
               !pair.stackVC.isMovingFromParent,
               pair.nav.viewControllers.contains(where: { $0 === pair.stackVC }) {
                return
            }
            let nav = pair?.nav ?? navigationController ?? coordinatedNav
            let tbc = nav?.tabBarController ?? coordinatedTBC
            guard let tbc else {
                didCoordinateHide = false
                restoreScheduledForCoordinatorID = nil
                return
            }
            let tc = pair?.stackVC.transitionCoordinator ?? nav?.transitionCoordinator
            if tc == nil, restoreScheduledForCoordinatorID != nil {
                return
            }
            restoreTabBar(using: tbc, tc: tc)
        }

        private func restoreTabBar(using tbc: UITabBarController, tc: (any UIViewControllerTransitionCoordinator)?) {
            if #available(iOS 18.0, *) {
                if let tc {
                    let cid = ObjectIdentifier(tc)
                    if restoreScheduledForCoordinatorID == cid { return }
                    restoreScheduledForCoordinatorID = cid
                    let scheduled = tc.animate(alongsideTransition: { [weak tbc] _ in
                        if let tbc, tbc.isTabBarHidden {
                            tbc.setTabBarHidden(false, animated: false)
                        }
                    }, completion: { [weak self, weak tbc] ctx in
                        if self?.restoreScheduledForCoordinatorID == cid {
                            self?.restoreScheduledForCoordinatorID = nil
                        }
                        if ctx.isCancelled {
                            if let tbc, !tbc.isTabBarHidden {
                                tbc.setTabBarHidden(true, animated: false)
                            }
                        } else {
                            self?.didCoordinateHide = false
                        }
                    })
                    if scheduled { return }
                }
                if tbc.isTabBarHidden {
                    tbc.setTabBarHidden(false, animated: false)
                }
                didCoordinateHide = false
                restoreScheduledForCoordinatorID = nil
            } else {
                didCoordinateHide = false
                restoreScheduledForCoordinatorID = nil
            }
        }

        private func restoreTabBarImmediately() {
            if #available(iOS 18.0, *),
               let tbc = coordinatedTBC ?? navigationController?.tabBarController ?? coordinatedNav?.tabBarController {
                if tbc.isTabBarHidden {
                    tbc.setTabBarHidden(false, animated: false)
                }
            }
            didCoordinateHide = false
            restoreScheduledForCoordinatorID = nil
        }

        private func applyHidesBottomBar(startingFrom vc: UIViewController? = nil) {
            guard let pair = DuoTabBarHider.nearestNavStackChild(from: vc ?? self),
                  pair.stackVC !== pair.nav.viewControllers.first else { return }
            if pair.stackVC.hidesBottomBarWhenPushed != active {
                pair.stackVC.hidesBottomBarWhenPushed = active
            }
        }
    }
}

/// Attached to the Chats root view (and non-Chats Duo tab roots when pushing a composed chat) so
/// pushing a chat on single-column Duo immediately marks the pushed destination with
/// `hidesBottomBarWhenPushed = true`, restores the stock tab bar alongside pop transitions if the
/// fallback hid `UITabBarController.isTabBarHidden`, and (in DEBUG when `-vory-motion-probe` is on)
/// hooks the navigation controller's push and pop transition coordinators for `DuoMotionProbe`.
struct DuoChatsRootBarBridge: UIViewControllerRepresentable {
    var active: Bool
    /// When set (non-Chats tabs), activates only while a composed chat/group is pushed on `tab`
    /// so ordinary tab pushes (e.g. Settings rows, Bot detail) keep the stock tab bar visible.
    var tab: AppModel.AppTab? = nil

    func makeUIViewController(context: Context) -> Controller { Controller(active: active, tab: tab) }
    func updateUIViewController(_ c: Controller, context: Context) {
        c.active = active
        c.appTab = tab
    }

    final class Controller: UIViewController {
        var active: Bool
        var appTab: AppModel.AppTab?
        private var sawPushedChild = false

        init(active: Bool, tab: AppModel.AppTab? = nil) {
            self.active = active
            self.appTab = tab
            super.init(nibName: nil, bundle: nil)
        }
        required init?(coder: NSCoder) { nil }

        override func loadView() {
            let v = UIView()
            v.isUserInteractionEnabled = false
            v.isHidden = true
            view = v
        }

        private func handlesCurrentPush() -> Bool {
            guard active else { return false }
            if let appTab {
                return DuoState.shared.composedPushByTab[appTab] != nil
            }
            return true
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard handlesCurrentPush(), let pair = DuoTabBarHider.nearestNavStackChild(from: self) else { return }
            let nav = pair.nav
            guard nav.viewControllers.count > 1, let pushed = nav.topViewController, pushed !== pair.stackVC else { return }
            sawPushedChild = true
            if !pushed.hidesBottomBarWhenPushed {
                pushed.hidesBottomBarWhenPushed = true
            }
            #if DEBUG
            if DuoMotionProbe.isOn {
                DuoMotionProbe.beginTransition(
                    direction: .push,
                    nav: nav,
                    tbc: nav.tabBarController,
                    window: view.window ?? nav.viewIfLoaded?.window
                )
            }
            #endif
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            guard active || DuoState.shared.isDuo,
                  let pair = DuoTabBarHider.nearestNavStackChild(from: self) else { return }
            let nav = pair.nav
            let returningToRoot = nav.viewControllers.count <= 1 || nav.topViewController === pair.stackVC
            guard returningToRoot else { return }

            if pair.stackVC.hidesBottomBarWhenPushed {
                pair.stackVC.hidesBottomBarWhenPushed = false
            }

            let tc = pair.stackVC.transitionCoordinator ?? nav.transitionCoordinator
            if #available(iOS 18.0, *), let tbc = nav.tabBarController, tbc.isTabBarHidden {
                let scheduled = tc?.animate(alongsideTransition: { [weak tbc] _ in
                    if let tbc, tbc.isTabBarHidden {
                        tbc.setTabBarHidden(false, animated: false)
                    }
                }, completion: { [weak tbc] ctx in
                    if ctx.isCancelled, let tbc, !tbc.isTabBarHidden {
                        tbc.setTabBarHidden(true, animated: false)
                    }
                }) ?? false
                if !scheduled, tbc.isTabBarHidden {
                    tbc.setTabBarHidden(false, animated: false)
                }
            }

            guard sawPushedChild else { return }
            let resetScheduled = tc?.animate(alongsideTransition: nil) { [weak self] ctx in
                if !ctx.isCancelled {
                    self?.sawPushedChild = false
                }
            } ?? false
            if !resetScheduled {
                sawPushedChild = false
            }
            #if DEBUG
            if DuoMotionProbe.isOn {
                DuoMotionProbe.beginTransition(
                    direction: .pop,
                    nav: nav,
                    tbc: nav.tabBarController,
                    window: view.window ?? nav.viewIfLoaded?.window
                )
            }
            #endif
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard active || DuoState.shared.isDuo,
                  let pair = DuoTabBarHider.nearestNavStackChild(from: self) else { return }
            let nav = pair.nav
            guard nav.transitionCoordinator == nil,
                  nav.viewControllers.count <= 1 || nav.topViewController === pair.stackVC else { return }
            if pair.stackVC.hidesBottomBarWhenPushed {
                pair.stackVC.hidesBottomBarWhenPushed = false
            }
            if #available(iOS 18.0, *), let tbc = nav.tabBarController, tbc.isTabBarHidden {
                tbc.setTabBarHidden(false, animated: false)
            }
            if let appTab, AppModel.shared.tabAtRoot[appTab] != true {
                AppModel.shared.tabAtRoot[appTab] = true
            }
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            guard let appTab, DuoState.shared.isDuo,
                  let pair = DuoTabBarHider.nearestNavStackChild(from: self) else { return }
            let nav = pair.nav
            if nav.transitionCoordinator == nil, nav.viewControllers.count > 1,
               AppModel.shared.tabAtRoot[appTab] != false {
                AppModel.shared.tabAtRoot[appTab] = false
            }
        }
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

/// DEBUG-only transition and keyboard-expansion timing probe (`-vory-motion-probe`).
/// Records:
/// 1. For push and pop (Back tap and interactive swipe) on closed Duo: transition `start` and `end`,
///    plus the first timestamp when destination strip items and (for pop) the stock tab bar are visible.
///    Exposed on a 1 pt accessibility readout (`debug.motionprobe`).
/// 2. For reply bar expansion: keyboard notification start/duration/curve alongside the bar's own
///    expansion animation start/duration/curve and pill/card heights.
///    Exposed on a 1 pt accessibility readout (`debug.kbexpand`).
/// Completely excluded from Release builds (`relgrep` verifies zero hits).
@MainActor enum DuoMotionProbe {
    nonisolated static let isOn = ProcessInfo.processInfo.arguments.contains("-vory-motion-probe")

    enum Direction: Sendable {
        case push
        case pop
    }

    struct MotionRecord: Equatable, Sendable {
        var caseName: String
        var start: TimeInterval
        var end: TimeInterval
        var firstItems: TimeInterval?
        var firstTabBar: TimeInterval?
        var tabBarExpected: Bool
        var cancelled: Bool

        nonisolated var formatted: String {
            let relEnd = max(0, end - start)
            let itemsStr = firstItems.map { String(format: "%.3f", max(0, $0 - start)) } ?? "missing"
            let tabBarStr: String
            if tabBarExpected {
                tabBarStr = firstTabBar.map { String(format: "%.3f", max(0, $0 - start)) } ?? "missing"
            } else {
                tabBarStr = firstTabBar.map { String(format: "%.3f", max(0, $0 - start)) } ?? "hidden"
            }
            return String(
                format: "%@|start=0.000|end=%.3f|items=%@|tabbar=%@|canceled=%@",
                caseName,
                relEnd,
                itemsStr,
                tabBarStr,
                cancelled ? "true" : "false"
            )
        }
    }

    struct PushDetailRecord: Equatable, Sendable {
        var start: TimeInterval
        var firstNavItemSet: TimeInterval?
        var firstBarLayout: TimeInterval?

        nonisolated var formatted: String {
            let navSetStr = firstNavItemSet.map { String(format: "%.3f", max(0, $0 - start)) } ?? "missing"
            let barLayoutStr = firstBarLayout.map { String(format: "%.3f", max(0, $0 - start)) } ?? "missing"
            return "push-detail|navItemSet=\(navSetStr)|barLayout=\(barLayoutStr)"
        }
    }

    struct KeyboardExpandRecord: Equatable, Sendable {
        var seq: Int = 0
        var kbStart: TimeInterval = 0
        var kbDuration: TimeInterval = 0
        var kbCurve: Int = -1
        var kbHeight: CGFloat = 0
        var barStart: TimeInterval = 0
        var barDuration: TimeInterval = 0
        var barCurve: Int = -1
        var pillHeight: CGFloat = 0
        var cardHeight: CGFloat = 0

        nonisolated var deltaMs: Double {
            abs(barStart - kbStart) * 1000.0
        }

        nonisolated var formatted: String {
            guard seq > 0 else { return "none" }
            return String(
                format: "seq=%d|kbStart=%.4f|kbDur=%.4f|kbCurve=%d|barStart=%.4f|barDur=%.4f|barCurve=%d|deltaMs=%.2f|pillH=%.1f|cardH=%.1f|kbH=%.1f",
                seq,
                kbStart,
                kbDuration,
                kbCurve,
                barStart,
                barDuration,
                barCurve,
                deltaMs,
                Double(pillHeight),
                Double(cardHeight),
                Double(kbHeight)
            )
        }
    }

    @MainActor private final class DisplayLinkProxy: NSObject {
        weak var owner: TransitionTracker?
        init(owner: TransitionTracker) { self.owner = owner }
        @objc func tick(_ link: CADisplayLink) {
            owner?.sample(now: CACurrentMediaTime())
        }
    }

    @MainActor private final class TransitionTracker {
        let direction: Direction
        var caseName: String
        let startTime: TimeInterval
        var endTime: TimeInterval?
        var firstItemsTime: TimeInterval?
        var firstTabBarTime: TimeInterval?
        var firstNavItemSetTime: TimeInterval?
        var firstBarLayoutTime: TimeInterval?
        var cancelled = false
        weak var window: UIWindow?
        weak var tbc: UITabBarController?
        weak var nav: UINavigationController?
        weak var destinationVC: UIViewController?
        private var displayLink: CADisplayLink?
        private let postEndTail: TimeInterval = 1.0

        init(
            direction: Direction,
            caseName: String,
            startTime: TimeInterval,
            window: UIWindow?,
            tbc: UITabBarController?,
            nav: UINavigationController?
        ) {
            self.direction = direction
            self.caseName = caseName
            self.startTime = startTime
            self.window = window
            self.tbc = tbc
            self.nav = nav
            if direction == .push, let nav, nav.viewControllers.count > 1 {
                self.destinationVC = nav.topViewController
            }
            let proxy = DisplayLinkProxy(owner: self)
            let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick(_:)))
            link.add(to: .main, forMode: .common)
            self.displayLink = link
        }

        func sample(now: TimeInterval) {
            guard let window else {
                stop()
                return
            }
            let scan = StripItemsFinder.scanStrip(in: window)
            if direction == .push {
                if destinationVC == nil, let nav, nav.viewControllers.count > 1 {
                    destinationVC = nav.topViewController
                }
                if firstNavItemSetTime == nil,
                   DuoMotionProbe.destinationTrailingItemsSet(on: nav, destinationVC: destinationVC) {
                    firstNavItemSetTime = now
                }
                if firstBarLayoutTime == nil,
                   DuoMotionProbe.navigationBarLaidOutTrailing(in: nav?.navigationBar, controls: scan.controls) {
                    firstBarLayoutTime = now
                }
            }
            if firstItemsTime == nil, DuoMotionProbe.destinationItemsPresent(direction: direction, controls: scan.controls) {
                firstItemsTime = now
            }
            if direction == .pop, firstTabBarTime == nil, DuoMotionProbe.tabBarPresent(in: window, tbc: tbc, controls: scan.controls) {
                firstTabBarTime = now
            }
            publish()
            if let end = endTime {
                let doneItems = firstItemsTime != nil
                let doneTabBar = (direction == .push) || (firstTabBarTime != nil)
                let doneDetail = (direction != .push) || (firstNavItemSetTime != nil && firstBarLayoutTime != nil)
                if (doneItems && doneTabBar && doneDetail) || (now - end >= postEndTail) {
                    stop()
                }
            }
        }

        func finish(cancelled: Bool) {
            self.cancelled = cancelled
            let now = CACurrentMediaTime()
            // Sample synchronously right at transition end before stamping endTime so controls
            // already present when the transition finishes record `<= end`.
            if !cancelled {
                sample(now: now)
                if direction == .pop {
                    DuoMotionProbe.recordsByCase.removeValue(forKey: "push")
                    DuoMotionProbe.pushDetail = nil
                }
            }
            endTime = max(now, startTime)
            publish()
            let doneItems = cancelled || firstItemsTime != nil
            let doneTabBar = cancelled || (direction == .push) || (firstTabBarTime != nil)
            let doneDetail = cancelled || (direction != .push) || (firstNavItemSetTime != nil && firstBarLayoutTime != nil)
            if doneItems && doneTabBar && doneDetail {
                stop()
            }
        }

        func publish() {
            let record = MotionRecord(
                caseName: caseName,
                start: startTime,
                end: endTime ?? CACurrentMediaTime(),
                firstItems: firstItemsTime,
                firstTabBar: firstTabBarTime,
                tabBarExpected: direction == .pop,
                cancelled: cancelled
            )
            DuoMotionProbe.recordsByCase[caseName] = record
            if direction == .push {
                DuoMotionProbe.pushDetail = PushDetailRecord(
                    start: startTime,
                    firstNavItemSet: firstNavItemSetTime,
                    firstBarLayout: firstBarLayoutTime
                )
            }
        }

        func stop() {
            displayLink?.invalidate()
            displayLink = nil
            if DuoMotionProbe.activeTracker === self {
                DuoMotionProbe.activeTracker = nil
            }
        }
    }

    private static var recordsByCase: [String: MotionRecord] = [:]
    private static var pushDetail: PushDetailRecord?
    private static var activeTracker: TransitionTracker?
    private static var trackedCoordinatorID: ObjectIdentifier?
    private static var keyboardRecord = KeyboardExpandRecord()

    static func reset() {
        activeTracker?.stop()
        activeTracker = nil
        trackedCoordinatorID = nil
        recordsByCase.removeAll()
        pushDetail = nil
        keyboardRecord = KeyboardExpandRecord()
    }

    static func beginTransition(
        direction: Direction,
        nav: UINavigationController?,
        tbc: UITabBarController?,
        window: UIWindow?
    ) {
        guard isOn else { return }
        let tc = nav?.transitionCoordinator ?? nav?.topViewController?.transitionCoordinator
        if let tc {
            let oid = ObjectIdentifier(tc)
            if trackedCoordinatorID == oid { return }
            trackedCoordinatorID = oid
        }
        activeTracker?.stop()

        let resolvedWindow = window ?? nav?.viewIfLoaded?.window ?? tbc?.viewIfLoaded?.window
        let resolvedTBC = tbc ?? nav?.tabBarController ?? resolvedWindow.flatMap { findTabBarController(in: $0) }
        let interactive = tc?.initiallyInteractive ?? tc?.isInteractive ?? false
        let caseName: String
        switch direction {
        case .push:
            caseName = "push"
            pushDetail = nil
            recordsByCase.removeValue(forKey: "pop-back")
            recordsByCase.removeValue(forKey: "pop-swipe")
        case .pop:
            caseName = interactive ? "pop-swipe" : "pop-back"
        }

        let start = CACurrentMediaTime()
        let tracker = TransitionTracker(
            direction: direction,
            caseName: caseName,
            startTime: start,
            window: resolvedWindow,
            tbc: resolvedTBC,
            nav: nav
        )
        activeTracker = tracker
        tracker.sample(now: start)

        if let tc {
            tc.animate(alongsideTransition: { _ in
                if direction == .pop, tc.isInteractive || tc.initiallyInteractive, tracker.caseName != "pop-swipe" {
                    tracker.caseName = "pop-swipe"
                }
                tracker.sample(now: CACurrentMediaTime())
            }, completion: { ctx in
                if direction == .pop, ctx.initiallyInteractive, tracker.caseName != "pop-swipe" {
                    tracker.caseName = "pop-swipe"
                }
                tracker.finish(cancelled: ctx.isCancelled)
                if let oid = trackedCoordinatorID, oid == ObjectIdentifier(tc) {
                    trackedCoordinatorID = nil
                }
            })
        } else {
            tracker.finish(cancelled: false)
        }
    }

    static func recordKeyboardExpand(
        kbStart: TimeInterval,
        kbDuration: TimeInterval,
        kbCurve: Int,
        kbHeight: CGFloat,
        barStart: TimeInterval,
        barDuration: TimeInterval,
        barCurve: Int
    ) {
        guard isOn else { return }
        keyboardRecord.seq += 1
        keyboardRecord.kbStart = kbStart
        keyboardRecord.kbDuration = kbDuration
        keyboardRecord.kbCurve = kbCurve
        keyboardRecord.kbHeight = kbHeight
        keyboardRecord.barStart = barStart
        keyboardRecord.barDuration = barDuration
        keyboardRecord.barCurve = barCurve
    }

    static func recordComposerHeight(_ height: CGFloat, collapsed: Bool) {
        guard isOn, height > 0 else { return }
        if collapsed {
            keyboardRecord.pillHeight = height
        } else {
            keyboardRecord.cardHeight = max(keyboardRecord.cardHeight, height)
        }
    }

    static func motionReadout() -> String {
        let order = ["push", "pop-back", "pop-swipe"]
        var lines: [String] = []
        for key in order {
            if let rec = recordsByCase[key] {
                lines.append(rec.formatted)
            }
        }
        for (key, rec) in recordsByCase where !order.contains(key) {
            lines.append(rec.formatted)
        }
        if let pushDetail {
            lines.append(pushDetail.formatted)
        }
        return lines.isEmpty ? "none" : lines.joined(separator: "\n")
    }

    static func keyboardReadout() -> String {
        keyboardRecord.formatted
    }

    private static func destinationTrailingItemsSet(
        on nav: UINavigationController?,
        destinationVC: UIViewController?
    ) -> Bool {
        let target: UIViewController?
        if let destinationVC {
            target = destinationVC
        } else if let nav, nav.viewControllers.count > 1 {
            target = nav.topViewController
        } else {
            target = nil
        }
        guard let item = target?.navigationItem else { return false }
        if let right = item.rightBarButtonItems, !right.isEmpty { return true }
        if item.trailingItemGroups.contains(where: { !$0.barButtonItems.isEmpty }) { return true }
        if let pinned = item.pinnedTrailingGroup, !pinned.barButtonItems.isEmpty { return true }
        return false
    }

    private static func navigationBarLaidOutTrailing(
        in navBar: UINavigationBar?,
        controls: [StripItemsFinder.FoundControl]
    ) -> Bool {
        if controls.contains(where: { $0.item.id == "chat.more" || $0.item.label == "Chat options" }) {
            return true
        }
        guard let navBar else { return false }
        return viewTreeHasLaidOutMore(navBar, depth: 0)
    }

    private static func viewTreeHasLaidOutMore(_ view: UIView, depth: Int) -> Bool {
        guard depth < 20, !view.isHidden else { return false }
        let id = (view.accessibilityIdentifier ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let label = (view.accessibilityLabel ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if (id == "chat.more" || label == "Chat options"),
           view.bounds.width >= 10, view.bounds.height >= 10 {
            return true
        }
        for sub in view.subviews {
            if viewTreeHasLaidOutMore(sub, depth: depth + 1) { return true }
        }
        return false
    }

    private static func destinationItemsPresent(direction: Direction, controls: [StripItemsFinder.FoundControl]) -> Bool {
        let items = controls.map(\.item)
        switch direction {
        case .push:
            let hasBack = items.contains {
                $0.id == "BackButton" || $0.id == "chat.back" || $0.label == "Back"
            }
            let hasMore = items.contains {
                $0.id == "chat.more" || $0.label == "Chat options"
            }
            return hasBack && hasMore
        case .pop:
            let hasSearch = items.contains { $0.id == "chats.search" || $0.label == "Search" }
            let hasBot = items.contains { $0.id == "chats.profile" || $0.label.hasPrefix("Bot:") }
            let hasCompose = items.contains { $0.id == "chats.new" || $0.label == "New Chat" }
            return hasSearch && hasBot && hasCompose
        }
    }

    private static func tabBarPresent(
        in window: UIWindow,
        tbc: UITabBarController?,
        controls: [StripItemsFinder.FoundControl]
    ) -> Bool {
        guard let tbc = tbc ?? findTabBarController(in: window) else { return false }
        guard DuoTabBarHider.tabBarVisiblyOnScreen(tbc) else { return false }
        let titles: Set<String> = ["Home", "Chats", "Bots", "Settings", "Files", "Sessions", "Tasks", "Board", "Approvals", "System", "Projects", "Status"]
        let tabHits = controls.filter { titles.contains($0.item.label) }
        return tabHits.count >= 2
    }

    private static func findTabBarController(in window: UIWindow) -> UITabBarController? {
        guard let root = window.rootViewController else { return nil }
        var queue: [UIViewController] = [root]
        var seen = 0
        while !queue.isEmpty, seen < 64 {
            seen += 1
            let vc = queue.removeFirst()
            if let tbc = vc as? UITabBarController { return tbc }
            queue.append(contentsOf: vc.children)
        }
        return nil
    }

    /// Attached to `ConversationView` only when `-vory-motion-probe` is enabled so both push and pop
    /// transitions are hooked directly from the pushed view controller's transition coordinator.
    struct DestinationObserver: UIViewControllerRepresentable {
        func makeUIViewController(context: Context) -> Controller { Controller() }
        func updateUIViewController(_ uiViewController: Controller, context: Context) {}

        final class Controller: UIViewController {
            override func loadView() {
                let v = UIView()
                v.isUserInteractionEnabled = false
                v.isHidden = true
                view = v
            }

            override func viewWillAppear(_ animated: Bool) {
                super.viewWillAppear(animated)
                guard let pair = DuoTabBarHider.nearestNavStackChild(from: self) else { return }
                if pair.nav.viewControllers.count > 1 {
                    DuoMotionProbe.beginTransition(
                        direction: .push,
                        nav: pair.nav,
                        tbc: pair.nav.tabBarController,
                        window: view.window ?? pair.nav.viewIfLoaded?.window
                    )
                }
            }

            override func viewWillDisappear(_ animated: Bool) {
                super.viewWillDisappear(animated)
                guard let pair = DuoTabBarHider.nearestNavStackChild(from: self) else { return }
                let popping = pair.stackVC.isMovingFromParent
                    || !pair.nav.viewControllers.contains(where: { $0 === pair.stackVC })
                    || pair.nav.viewControllers.count <= 1
                if popping {
                    DuoMotionProbe.beginTransition(
                        direction: .pop,
                        nav: pair.nav,
                        tbc: pair.nav.tabBarController,
                        window: view.window ?? pair.nav.viewIfLoaded?.window
                    )
                }
            }
        }
    }

    final class MotionReadoutView: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            accessibilityRespondsToUserInteraction = false
        }
        required init?(coder: NSCoder) { nil }
        override var isAccessibilityElement: Bool { get { true } set {} }
        override var accessibilityIdentifier: String? { get { "debug.motionprobe" } set {} }
        override var accessibilityLabel: String? { get { "Debug motion probe" } set {} }
        override var accessibilityValue: String? {
            get { DuoMotionProbe.motionReadout() }
            set {}
        }
    }

    struct MotionReadout: UIViewRepresentable {
        func makeUIView(context: Context) -> MotionReadoutView { MotionReadoutView() }
        func updateUIView(_ uiView: MotionReadoutView, context: Context) {}
    }

    final class KeyboardReadoutView: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            accessibilityRespondsToUserInteraction = false
        }
        required init?(coder: NSCoder) { nil }
        override var isAccessibilityElement: Bool { get { true } set {} }
        override var accessibilityIdentifier: String? { get { "debug.kbexpand" } set {} }
        override var accessibilityLabel: String? { get { "Debug keyboard expand probe" } set {} }
        override var accessibilityValue: String? {
            get { DuoMotionProbe.keyboardReadout() }
            set {}
        }
    }

    struct KeyboardReadout: UIViewRepresentable {
        func makeUIView(context: Context) -> KeyboardReadoutView { KeyboardReadoutView() }
        func updateUIView(_ uiView: KeyboardReadoutView, context: Context) {}
    }

    final class TabReadoutView: UIView {
        var tabRaw: String = ""
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            accessibilityRespondsToUserInteraction = false
        }
        required init?(coder: NSCoder) { nil }
        override var isAccessibilityElement: Bool { get { true } set {} }
        override var accessibilityIdentifier: String? { get { "debug.motionprobe.tab" } set {} }
        override var accessibilityLabel: String? { get { "Debug selected tab" } set {} }
        override var accessibilityValue: String? {
            get { tabRaw }
            set {}
        }
    }

    struct TabReadout: UIViewRepresentable {
        var tab: AppModel.AppTab
        func makeUIView(context: Context) -> TabReadoutView {
            let v = TabReadoutView()
            v.tabRaw = tab.rawValue
            return v
        }
        func updateUIView(_ uiView: TabReadoutView, context: Context) {
            uiView.tabRaw = tab.rawValue
        }
    }
}
#endif
#endif
