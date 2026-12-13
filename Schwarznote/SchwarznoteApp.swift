//
//  SchwarznoteApp.swift
//  Schwarznote
//
//  Created by C0herENce on 13/11/2026.
//

import Observation
import SwiftUI

/// Shared top-level tab navigation so menu commands and child views (e.g. "去登录") can switch tabs.
@Observable
final class AppNavigation {
    var selection: MainView.TabID = {
        let saved = UserDefaults.standard.string(forKey: "selectedTab")
            .flatMap(MainView.TabID.init(rawValue:)) ?? .explore
        switch saved {
        case .explore, .live, .messages, .publish: return saved
        case .search, .settings, .me: return .explore
        }
    }()
    var publishSection: PublishSection = .imageText
    var pendingDraftToEdit: PublishDraft?
    /// Tracks active secondary pages so the top navigation bar hides cleanly when pushed.
    var secondaryPageDepth = 0
    var isInSecondaryPage: Bool { secondaryPageDepth > 0 }
    /// Presents "我的账号主页" as a full-window secondary page when clicking "我" (or ⌘5).
    var showingAccountPage = false
    /// Incremented by ⌘F to focus the active page's top search bar.
    var focusSearchNonce = 0
    /// Shared search bar state rendered in the single top navigation row for 发现 and 直播.
    var exploreSearchText = ""
    var exploreSearchSubmitNonce = 0
    var liveSearchText = ""
    var liveSearchSubmitNonce = 0
    /// Triggered by tapping the active tab or bottom-right controls.
    var scrollToTopNonce = 0
    var refreshNonce = 0
    /// Live top-of-scroll state per tab so tapping an active tab refreshes when already at top,
    /// or scrolls to top first when scrolled down.
    var isExploreAtTop = true
    var isLiveAtTop = true
    var isMessagesAtTop = true
}

@main
struct SchwarznoteApp: App {
    @State private var auth = AuthModel()
    @State private var shortcuts = ShortcutCenter()
    @State private var navigation = AppNavigation()
    @State private var layoutSettings = NoteLayoutSettings()
    @State private var appearance = AppearanceSettings()
    @State private var privacy = PrivacySettings()

    var body: some Scene {
        WindowGroup("") {
            ContentView()
                .frame(minWidth: 960, minHeight: 640)
                .environment(auth)
                .environment(shortcuts)
                .environment(navigation)
                .environment(layoutSettings)
                .environment(appearance)
                .environment(privacy)
                .environment(\.font, appearance.font(.body))
                .background(PressMonitor(center: shortcuts))
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandMenu("导航") {
                Button("主页") {
                    navigation.showingAccountPage = false
                    navigation.selection = .explore
                }
                .keyboardShortcut("1", modifiers: .command)
                Button("直播") {
                    navigation.showingAccountPage = false
                    navigation.selection = .live
                }
                .keyboardShortcut("2", modifiers: .command)
                Button("消息") {
                    navigation.showingAccountPage = false
                    navigation.selection = .messages
                }
                .keyboardShortcut("3", modifiers: .command)
                Button("发布") {
                    navigation.showingAccountPage = false
                    navigation.selection = .publish
                }
                .keyboardShortcut("4", modifiers: .command)
                Button("我的主页") {
                    navigation.showingAccountPage.toggle()
                }
                .keyboardShortcut("5", modifiers: .command)
                Divider()
                Button("搜索") {
                    navigation.showingAccountPage = false
                    if navigation.selection != .explore && navigation.selection != .live {
                        navigation.selection = .explore
                    }
                    navigation.focusSearchNonce += 1
                }
                .keyboardShortcut("f", modifiers: .command)
            }
        }

        Settings {
            SettingsView()
                .frame(minWidth: 820, idealWidth: 900, minHeight: 640, idealHeight: 720)
                .environment(auth)
                .environment(shortcuts)
                .environment(navigation)
                .environment(layoutSettings)
                .environment(appearance)
                .environment(privacy)
                .environment(\.font, appearance.font(.body))
                .background(appearance.backgroundColor)
        }
    }
}
