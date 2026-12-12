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
    var selection: MainView.TabID = UserDefaults.standard.string(forKey: "selectedTab")
        .flatMap(MainView.TabID.init(rawValue:)) ?? .explore
    var exploreChannel: Channel = .recommend
    var liveCategories: [LiveCategory] = LiveCategory.fallbackCategories
    var liveCategory: LiveCategory = .recommend
    var publishSection: PublishSection = .imageText
    var pendingDraftToEdit: PublishDraft?
}

@main
struct SchwarznoteApp: App {
    @State private var auth = AuthModel()
    @State private var shortcuts = ShortcutCenter()
    @State private var navigation = AppNavigation()
    @State private var layoutSettings = NoteLayoutSettings()
    @State private var appearance = AppearanceSettings()

    var body: some Scene {
        WindowGroup("") {
            ContentView()
                .frame(minWidth: 960, minHeight: 640)
                .environment(auth)
                .environment(shortcuts)
                .environment(navigation)
                .environment(layoutSettings)
                .environment(appearance)
                .environment(\.font, appearance.font(.body))
                .background(PressMonitor(center: shortcuts))
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandMenu("导航") {
                Button("发现") { navigation.selection = .explore }
                    .keyboardShortcut("1", modifiers: .command)
                Button("直播") { navigation.selection = .live }
                    .keyboardShortcut("2", modifiers: .command)
                Button("发布") { navigation.selection = .publish }
                    .keyboardShortcut("3", modifiers: .command)
                Button("搜索") { navigation.selection = .search }
                    .keyboardShortcut("4", modifiers: .command)
                Button("消息") { navigation.selection = .messages }
                    .keyboardShortcut("5", modifiers: .command)
                Button("我") { navigation.selection = .me }
                    .keyboardShortcut("6", modifiers: .command)
                Divider()
                Button("设置") { navigation.selection = .settings }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
