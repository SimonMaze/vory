import CoreGraphics
import Foundation
import Testing
@testable import Vory
#if os(iOS)
import SwiftUI
import UIKit
#endif

/// Unit tests for CODE-STOCKTABS: Duo pose detection (`DuoPoseRules`), strip ordering,
/// `ComposeAction` (including `.voice` and Duo Tap Default), `DuoComposeMenuModel`,
/// `DuoDeviceMemory` persistence, and `MorphTopBar.active(_:)` gating.
@Suite(.serialized) struct DuoStockTabsTests {
    // MARK: - DuoPoseRules

    @Test func detectsDuoAcrossAllThreePoses() {
        // Closed Duo (466×678): vertical bars + side status strip.
        #expect(DuoPoseRules.isDuo(barsVertical: true, statusStrip: true, hasFold: false, statusInCorner: false, remembered: false))
        // Closed Duo on frame 1 before toolbarVerticalEdge arrives (statusStrip already present).
        #expect(DuoPoseRules.isDuo(barsVertical: false, statusStrip: true, hasFold: false, statusInCorner: false, remembered: false))
        // Open Duo on its side / book (951×669): vertical bars + status strip + vertical fold.
        #expect(DuoPoseRules.isDuo(barsVertical: true, statusStrip: true, hasFold: true, statusInCorner: false, remembered: false))
        // Open Duo upright / laptop (669×951): horizontal bars, fold across window.
        #expect(DuoPoseRules.isDuo(barsVertical: false, statusStrip: false, hasFold: true, statusInCorner: false, remembered: false))
        // Open Duo upright when status sits in a top corner.
        #expect(DuoPoseRules.isDuo(barsVertical: false, statusStrip: false, hasFold: false, statusInCorner: true, remembered: false))
        // Cold launch on open Duo upright before regions arrive: remembered flag latches stock TabView on frame 1.
        #expect(DuoPoseRules.isDuo(barsVertical: false, statusStrip: false, hasFold: false, statusInCorner: false, remembered: true))
    }

    @Test func neverFlagsStandardPhonesOrIPadAsDuo() {
        #expect(!DuoPoseRules.isDuo(barsVertical: false, statusStrip: false, hasFold: false, statusInCorner: false, remembered: false))
    }

    @Test func shapeKeyMatchesPoseMetrics() {
        #expect(DuoPoseRules.shapeKey(size: CGSize(width: 466, height: 678), safeTop: 0, safeTrailing: 84) == "466x678 t0 r84")
        #expect(DuoPoseRules.shapeKey(size: CGSize(width: 669, height: 951), safeTop: 82, safeTrailing: 0) == "669x951 t82 r0")
        #expect(DuoPoseRules.shapeKey(size: CGSize(width: 951, height: 669), safeTop: 0, safeTrailing: 84) == "951x669 t0 r84")
    }

    @Test func canonicalVerticalStripOrderIsSearchBotCompose() throws {
        let order = DuoPoseRules.verticalStripOrder
        try #require(order.count == 3)
        #expect(order[0] == "chats.search")
        #expect(order[1] == "chats.profile")
        #expect(order[2] == "chats.new")
    }

    // MARK: - ComposeAction & DuoComposeMenuModel

    @Test func nonDuoTapChoicesRemainQuickAndSheetOnly() {
        #expect(ComposeAction.tapChoices == [.quick, .sheet])
        #expect(ComposeAction.tap(nil) == .quick)
        #expect(ComposeAction.tap("quick") == .quick)
        #expect(ComposeAction.tap("sheet") == .sheet)
        // Non-Duo phones keep the separate mic button; `.voice` and `.none` fall back to `.quick`.
        #expect(ComposeAction.tap("voice") == .quick)
        #expect(ComposeAction.tap("none") == .quick)
        #expect(ComposeAction.tap("unknown") == .quick)
    }

    @Test func duoTapChoicesIncludeVoiceModeAndDefaultToQuick() {
        #expect(ComposeAction.duoTapChoices == [.quick, .voice, .sheet])
        #expect(ComposeAction.duoTap(nil) == .quick)
        #expect(ComposeAction.duoTap("quick") == .quick)
        #expect(ComposeAction.duoTap("voice") == .voice)
        #expect(ComposeAction.duoTap("sheet") == .sheet)
        #expect(ComposeAction.duoTap("none") == .quick)
        #expect(ComposeAction.duoTap("bogus") == .quick)
    }

    @Test func holdChoicesRemainUnchanged() {
        #expect(ComposeAction.holdChoices == [.sheet, .quick, .none])
        #expect(ComposeAction.hold(nil) == .sheet)
        #expect(ComposeAction.hold("quick") == .quick)
        #expect(ComposeAction.hold("none") == .none)
        #expect(ComposeAction.hold("voice") == .sheet)
    }

    @Test func duoComposeMenuModelReflectsTapDefaultAndSkipMenu() {
        let quick = DuoComposeMenuModel.state(tapRaw: ComposeAction.quick.rawValue, skipMenu: false, botName: "Hermes")
        #expect(quick.tapAction == .quick)
        #expect(quick.symbol == "square.and.pencil")
        #expect(quick.accessibilityLabel == "New Chat")
        #expect(quick.accessibilityHint.contains("press and hold"))
        #expect(!quick.skipMenu)

        let voice = DuoComposeMenuModel.state(tapRaw: ComposeAction.voice.rawValue, skipMenu: false, botName: "Hermes")
        #expect(voice.tapAction == .voice)
        #expect(voice.symbol == "waveform.badge.mic")
        #expect(voice.accessibilityHint.contains("voice chat"))

        let skip = DuoComposeMenuModel.state(tapRaw: ComposeAction.sheet.rawValue, skipMenu: true, botName: "Hermes")
        #expect(skip.tapAction == .sheet)
        #expect(skip.symbol == "square.and.pencil")
        #expect(skip.skipMenu)
        #expect(!skip.accessibilityHint.contains("press and hold"))
        #expect(!skip.voiceModeReachableFromCompose)
    }

    @Test func settingsRowTurnsComposeMenuBackOn() throws {
        let suite = "dev.vory.tests.composemenu." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        // Default state: Compose menu is on and Voice mode is reachable through it.
        #expect(DuoComposeMenuModel.isMenuEnabled(defaults: defaults))
        let initial = DuoComposeMenuModel.state(defaults: defaults, botName: "Hermes")
        #expect(!initial.skipMenu)
        #expect(initial.voiceModeReachableFromCompose)

        // User chooses "Skip menu (tap only)" from Compose › Tap Default: menu turns off.
        defaults.set(true, forKey: ComposeAction.duoSkipMenuKey)
        #expect(!DuoComposeMenuModel.isMenuEnabled(defaults: defaults))
        let skipped = DuoComposeMenuModel.state(defaults: defaults, botName: "Hermes")
        #expect(skipped.skipMenu)
        #expect(!skipped.accessibilityHint.contains("press and hold"))

        // Settings › Appearance › New Chat button › "Compose menu" turns the menu back on.
        DuoComposeMenuModel.setMenuEnabled(true, defaults: defaults)
        #expect(!defaults.bool(forKey: ComposeAction.duoSkipMenuKey))
        #expect(DuoComposeMenuModel.isMenuEnabled(defaults: defaults))
        let restored = DuoComposeMenuModel.state(defaults: defaults, botName: "Hermes")
        #expect(!restored.skipMenu)
        #expect(restored.accessibilityHint.contains("press and hold"))
        #expect(restored.voiceModeReachableFromCompose)
    }

    @Test func voiceModeRemainsReachableThroughMenuOrTapDefault() throws {
        let suite = "dev.vory.tests.voicereach." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        // With the menu on, Voice mode is reachable through the Compose menu for every tap default.
        for choice in ComposeAction.duoTapChoices {
            defaults.set(choice.rawValue, forKey: ComposeAction.tapKey)
            DuoComposeMenuModel.setMenuEnabled(true, defaults: defaults)
            let s = DuoComposeMenuModel.state(defaults: defaults, botName: "Hermes")
            #expect(!s.skipMenu)
            #expect(s.voiceModeReachableFromCompose)
        }

        // With Skip menu on and Tap Default set to Voice mode, Voice mode is directly reachable on tap.
        defaults.set(ComposeAction.voice.rawValue, forKey: ComposeAction.tapKey)
        DuoComposeMenuModel.setMenuEnabled(false, defaults: defaults)
        let voiceTap = DuoComposeMenuModel.state(defaults: defaults, botName: "Hermes")
        #expect(voiceTap.skipMenu)
        #expect(voiceTap.tapAction == .voice)
        #expect(voiceTap.symbol == "waveform.badge.mic")
        #expect(voiceTap.voiceModeReachableFromCompose)

        // Switching Tap Default to Start a chat while menu is skipped leaves Voice mode off Compose
        // until Settings turns the Compose menu back on (or Tap Default switches back to Voice mode).
        defaults.set(ComposeAction.quick.rawValue, forKey: ComposeAction.tapKey)
        let quickTapOnly = DuoComposeMenuModel.state(defaults: defaults, botName: "Hermes")
        #expect(!quickTapOnly.voiceModeReachableFromCompose)

        DuoComposeMenuModel.setMenuEnabled(true, defaults: defaults)
        let menuRestored = DuoComposeMenuModel.state(defaults: defaults, botName: "Hermes")
        #expect(menuRestored.voiceModeReachableFromCompose)
    }

    // MARK: - iOS DuoDeviceMemory & MorphTopBar gating

    #if os(iOS)
    @MainActor
    @Test func duoDeviceMemoryPersistsDetectionAndLaunchGeometry() throws {
        let suite = "dev.vory.tests.duomemory." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let memory = DuoDeviceMemory(defaults: defaults)
        #expect(!memory.isRemembered)
        let empty = memory.launchGeometry()
        #expect(empty.bounds == .zero)
        #expect(!empty.seeded)

        memory.markDuo()
        memory.noteWindow(
            bounds: CGRect(x: 0, y: 0, width: 466, height: 678),
            safeArea: EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84)
        )
        #expect(memory.isRemembered)

        let reloaded = DuoDeviceMemory(defaults: defaults)
        #expect(reloaded.isRemembered)
        let seeded = reloaded.launchGeometry()
        #expect(seeded.seeded)
        #expect(seeded.bounds == CGRect(x: 0, y: 0, width: 466, height: 678))
        #expect(seeded.safeArea.trailing == 84)
        #expect(seeded.safeArea.bottom == 34)
    }

    @MainActor
    @Test func morphTopBarIsOffOnDuoAndOnForStandardNarrowPhone() {
        let previous = DuoState.shared.isDuo
        defer { DuoState.shared.isDuo = previous }

        let model = AppModel()
        model.wideLayout = false

        DuoState.shared.isDuo = true
        #expect(!MorphTopBar.active(model))
        #expect(!model.tabBarReserved)
        #expect(!model.tabBarReservedAtRest)

        DuoState.shared.isDuo = false
        #expect(MorphTopBar.active(model) == MorphTopBar.on)

        model.wideLayout = true
        #expect(!MorphTopBar.active(model))
    }

    // MARK: - Duo Bots tab custom symbol (Round 24) & Strip bot picker avatar (Round 23)

    @MainActor
    @Test func duoBotsTabUsesCustomSymbolFromMainBundle() throws {
        // DuoTabView's Bots tab label uses the custom symbol "vory.bot"; other tabs keep system SF Symbols.
        let tabView = DuoTabView(tabs: [.dashboard, .chats, .bots, .settings]) { _ in EmptyView() }
        let botsLabel = tabView.tabLabel(for: .bots)
        #expect(botsLabel.tab == .bots)
        #expect(botsLabel.iconSource == .customSymbol("vory.bot"))
        #expect(DuoTabLabel.botsSymbolName == "vory.bot")
        #expect(tabView.tabLabel(for: .dashboard).iconSource == .systemSymbol(AppModel.AppTab.dashboard.symbol))
        #expect(tabView.tabLabel(for: .chats).iconSource == .systemSymbol(AppModel.AppTab.chats.symbol))
        #expect(tabView.tabLabel(for: .settings).iconSource == .systemSymbol(AppModel.AppTab.settings.symbol))

        // Confirm "vory.bot" is our custom asset symbol, not a built-in SF Symbol.
        #expect(UIImage(systemName: "vory.bot") == nil)

        // UIImage(named: "vory.bot") loads from the main bundle as a compiled custom symbol image.
        let mainSymbol = try #require(
            UIImage(named: "vory.bot", in: .main, with: nil),
            "Custom symbol 'vory.bot' must load from Bundle.main"
        )
        #expect(mainSymbol.isSymbolImage, "Custom symbol 'vory.bot' must have isSymbolImage == true")
        #expect(mainSymbol.size.width > 0 && mainSymbol.size.height > 0)

        let defaultLoaded = try #require(
            UIImage(named: "vory.bot"),
            "UIImage(named: \"vory.bot\") must load from the main bundle"
        )
        #expect(defaultLoaded.isSymbolImage, "UIImage(named: \"vory.bot\").isSymbolImage must be true")

        // Verify UIKit natively scales the compiled symbol across symbol configurations.
        let smallCfg = UIImage.SymbolConfiguration(pointSize: 16, weight: .regular, scale: .medium)
        let largeCfg = UIImage.SymbolConfiguration(pointSize: 32, weight: .regular, scale: .medium)
        let smallImg = try #require(UIImage(named: "vory.bot", in: .main, with: smallCfg))
        let largeImg = try #require(UIImage(named: "vory.bot", in: .main, with: largeCfg))
        #expect(smallImg.isSymbolImage)
        #expect(largeImg.isSymbolImage)
        #expect(largeImg.size.width > smallImg.size.width)
        #expect(largeImg.size.height > smallImg.size.height)
    }

    @MainActor
    @Test func duoStripBotPickerShowsAvatarImageNotSystemSymbolAndKeepsBotLabel() throws {
        // Accessibility label stays "Bot: <name>".
        #expect(DuoProfileMenuButton.accessibilityLabel(for: "Hermes") == "Bot: Hermes")
        #expect(DuoProfileMenuButton.accessibilityLabel(for: "Sprout") == "Bot: Sprout")
        #expect(DuoProfileMenuButton.avatarSize == 26)

        // Picker avatar keeps the bot's own rendered original image (colors & glass), NOT a system symbol.
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let avatar = DuoProfileMenuButton.avatarImage(profile: "default", scheme: scheme)
            #expect(!avatar.isSymbolImage, "Bot picker must show the bot avatar image, not a system symbol")
            #expect(avatar.renderingMode == .alwaysOriginal, "Bot picker avatar must preserve original colors and glass")
            #expect(avatar.cgImage != nil)
            #expect(avatar.size.width >= 25 && avatar.size.width <= 27)
            #expect(avatar.size.height >= 25 && avatar.size.height <= 27)
        }

        #if DEBUG
        // Positive & negative control for the DEBUG strip image classifier used by DuoStockTabsUITests.
        let avatarBtn = UIButton(type: .custom)
        avatarBtn.setImage(DuoProfileMenuButton.avatarImage(profile: "default", scheme: .light), for: .normal)
        avatarBtn.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        avatarBtn.layoutIfNeeded()
        #expect(DuoStripImageProbe.classify(in: avatarBtn).kind == "avatar")

        let symbolBtn = UIButton(type: .system)
        symbolBtn.setImage(UIImage(systemName: "person.crop.circle"), for: .normal)
        symbolBtn.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        symbolBtn.layoutIfNeeded()
        #expect(DuoStripImageProbe.classify(in: symbolBtn).kind == "symbol")

        // Host the real BarFaceCircle inside a visible scene window and verify it renders a non-symbol avatar.
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 120, height: 120)
        let host = UIHostingController(rootView: BarFaceCircle(profile: "default", size: DuoProfileMenuButton.avatarSize, scheme: .light))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        host.view.frame = window.bounds
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        host.view.layoutIfNeeded()

        let hostedKind = DuoStripImageProbe.classify(in: host.view).kind
        #expect(hostedKind != "symbol", "Hosted BarFaceCircle must never render as a system symbol")
        #expect(hostedKind == "avatar" || hostedKind == "avatar-layer" || hostedKind == "avatar-hosted" || hostedKind == "bitmap",
                "Hosted BarFaceCircle must render an avatar image, got '\(hostedKind)'")
        #endif
    }
    #endif
}
