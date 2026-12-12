//
//  MainView.swift
//  Schwarznote
//

import SwiftUI

/// Native macOS app shell: NavigationSplitView sidebar on the left, persistent pages on the right.
/// Browsing works without logging in, like on the web.
struct MainView: View {
    enum TabID: String, CaseIterable, Identifiable {
        case explore, live, publish, search, messages, settings, me

        var id: String { rawValue }

        var title: String {
            switch self {
            case .explore: "发现"
            case .live: "直播"
            case .publish: "发布"
            case .search: "搜索"
            case .messages: "消息"
            case .settings: "设置"
            case .me: "我"
            }
        }

        var systemImage: String {
            switch self {
            case .explore: "sparkles"
            case .live: "dot.radiowaves.left.and.right"
            case .publish: "square.and.pencil"
            case .search: "magnifyingglass"
            case .messages: "bubble.left.and.bubble.right"
            case .settings: "gearshape"
            case .me: "person.crop.circle"
            }
        }
    }

    private enum SidebarItem: Hashable {
        case exploreChannel(Channel)
        case liveCategory(LiveCategory)
        case tab(TabID)
    }

    @Environment(AuthModel.self) private var auth
    @Environment(AppNavigation.self) private var navigation
    @Environment(AppearanceSettings.self) private var appearance
    /// Pages are created on first visit and then kept, so each keeps its scroll position and state.
    @State private var visited: Set<TabID> = []
    @State private var exploreExpanded = false
    @State private var liveExpanded = false

    var body: some View {
        @Bindable var navigation = navigation

        NavigationSplitView {
            sidebar(selection: $navigation.selection)
                .navigationSplitViewColumnWidth(min: 190, ideal: 216, max: 260)
        } detail: {
            pages
                .background(appearance.backgroundColor.ignoresSafeArea())
                .hideWindowTitle()
        }
        .hideWindowTitle()
        .onChange(of: navigation.selection, initial: true) { _, tab in
            visited.insert(tab)
        }
        .task(id: auth.contentKey) {
            guard auth.contentKey != nil else { return }
            if let loaded = try? await auth.client.liveCategories(), !loaded.isEmpty {
                navigation.liveCategories = loaded
                if !loaded.contains(navigation.liveCategory) {
                    navigation.liveCategory = loaded[0]
                }
            }
        }
    }

    private func sidebar(selection: Binding<TabID>) -> some View {
        let listSelection = Binding<SidebarItem?>(
            get: {
                switch selection.wrappedValue {
                case .explore: .exploreChannel(navigation.exploreChannel)
                case .live: .liveCategory(navigation.liveCategory)
                case .messages, .publish, .search, .settings, .me: nil
                }
            },
            set: { item in
                guard let item else { return }
                switch item {
                case .exploreChannel(let channel):
                    navigation.exploreChannel = channel
                    selection.wrappedValue = .explore
                case .liveCategory(let category):
                    navigation.liveCategory = category
                    selection.wrappedValue = .live
                case .tab(let tab):
                    selection.wrappedValue = tab
                }
            }
        )

        return VStack(spacing: 0) {
            List(selection: listSelection) {
                // 一级：发现（默认折叠，点右侧小三角展开）
                collapsibleGroupHeader(
                    tab: .explore,
                    isExpanded: $exploreExpanded,
                    isSelected: selection.wrappedValue == .explore || selection.wrappedValue == .live
                ) {
                    selection.wrappedValue = .explore
                }

                if exploreExpanded {
                    // 二级：发现频道（纯文字、12pt、与「发现」文字左边缘对齐）
                    ForEach(Channel.allCases) { channel in
                        let isSelected = selection.wrappedValue == .explore && navigation.exploreChannel == channel
                        sidebarSubItem(channel.rawValue, isSelected: isSelected)
                            .tag(SidebarItem.exploreChannel(channel))
                    }

                    // 二级：直播（带小三角，点击展开三级直播分类）
                    HStack(spacing: 4) {
                        Button {
                            selection.wrappedValue = .live
                        } label: {
                            let isLiveActive = selection.wrappedValue == .live
                            Text(TabID.live.title)
                                .appFont(.custom(size: 12, bold: isLiveActive))
                                .foregroundStyle(isLiveActive ? .primary : .secondary)
                                .padding(.leading, 26)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            withAnimation(.snappy(duration: 0.22)) {
                                liveExpanded.toggle()
                            }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .rotationEffect(.degrees(liveExpanded ? 90 : 0))
                                .frame(width: 20, height: 20)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(liveExpanded ? "收起直播分类" : "展开直播分类")
                    }

                    if liveExpanded {
                        // 三级：直播分类（纯文字、更小缩进与字号）
                        ForEach(navigation.liveCategories) { category in
                            let isSelected = selection.wrappedValue == .live && navigation.liveCategory == category
                            sidebarThirdItem(category.name, isSelected: isSelected)
                                .tag(SidebarItem.liveCategory(category))
                        }
                    }
                }

                // 一级：消息（与「发现」保持完全一致的选中高亮效果，不让系统底色盖住图标）
                Button {
                    selection.wrappedValue = .messages
                } label: {
                    sidebarPrimaryLabel(tab: .messages, isSelected: selection.wrappedValue == .messages)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 2)
            }
            .listStyle(.sidebar)

            Divider()

            // 底部快捷行：左侧系统主题色「发布」，右侧「搜索」
            bottomActionRow(selection: selection)

            // 底部账号行：左侧账号控件，右侧「设置」按钮
            bottomAccountAndSettingsRow(selection: selection)
        }
        .hideWindowTitle()
    }

    private func sidebarPrimaryLabel(tab: TabID, isSelected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: tab.systemImage)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isSelected ? Color(nsColor: .controlAccentColor) : .primary)
                .frame(width: 18, alignment: .center)
            Text(tab.title)
                .appFont(.custom(size: 14, bold: false))
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
        }
    }

    private func collapsibleGroupHeader(
        tab: TabID,
        isExpanded: Binding<Bool>,
        isSelected: Bool,
        onSelect: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 4) {
            Button(action: onSelect) {
                sidebarPrimaryLabel(tab: tab, isSelected: isSelected)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    isExpanded.wrappedValue.toggle()
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded.wrappedValue ? 90 : 0))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isExpanded.wrappedValue ? "收起" : "展开")
        }
        .padding(.vertical, 2)
    }

    /// Level-2 sidebar item: text only, smaller font, aligned with the level-1 title text (26pt).
    private func sidebarSubItem(_ title: String, isSelected: Bool) -> some View {
        Text(title)
            .appFont(.custom(size: 12, bold: isSelected))
            .foregroundStyle(isSelected ? .primary : .secondary)
            .padding(.leading, 26)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Level-3 sidebar item (live categories under 发现 → 直播): text only, deeper indent.
    private func sidebarThirdItem(_ title: String, isSelected: Bool) -> some View {
        Text(title)
            .appFont(.custom(size: 11.5, bold: isSelected))
            .foregroundStyle(isSelected ? .primary : .secondary)
            .padding(.leading, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Directly above the account card: left half is system-accent colored 发布, right half is 搜索.
    private func bottomActionRow(selection: Binding<TabID>) -> some View {
        let accent = Color(nsColor: .controlAccentColor)
        let isPublishSelected = selection.wrappedValue == .publish
        let isSearchSelected = selection.wrappedValue == .search

        return GlassContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    selection.wrappedValue = .publish
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 13, weight: .semibold))
                        Text("发布")
                            .font(.callout.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .liquidGlass(
                        RoundedRectangle(cornerRadius: 10, style: .continuous),
                        tint: accent,
                        interactive: true
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(isPublishSelected ? 0.45 : 0), lineWidth: 1.2)
                    )
                }
                .buttonStyle(.plain)
                .help("发布笔记 (⌘3)")

                Button {
                    selection.wrappedValue = .search
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13, weight: .medium))
                        Text("搜索")
                            .font(.callout.weight(isSearchSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSearchSelected ? accent : .primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .liquidGlass(
                        RoundedRectangle(cornerRadius: 10, style: .continuous),
                        tint: isSearchSelected ? accent.opacity(0.22) : nil,
                        interactive: true
                    )
                }
                .buttonStyle(.plain)
                .help("搜索 (⌘4)")
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
    }

    /// Bottom row: account control on the left, settings button on its right.
    private func bottomAccountAndSettingsRow(selection: Binding<TabID>) -> some View {
        let accent = Color(nsColor: .controlAccentColor)
        let isMeSelected = selection.wrappedValue == .me
        let isSettingsSelected = selection.wrappedValue == .settings

        return GlassContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    selection.wrappedValue = .me
                } label: {
                    HStack(spacing: 9) {
                        accountAvatar
                        VStack(alignment: .leading, spacing: 2) {
                            Text(accountTitle)
                                .font(.callout.weight(.medium))
                                .lineLimit(1)
                            Text(auth.isLoggedIn ? "小红书账号" : "点击登录")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .liquidGlass(
                        RoundedRectangle(cornerRadius: 12, style: .continuous),
                        tint: isMeSelected ? accent.opacity(0.24) : nil,
                        interactive: true
                    )
                }
                .buttonStyle(.plain)

                Button {
                    selection.wrappedValue = .settings
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isSettingsSelected ? accent : .primary)
                        .frame(width: 40, height: 46)
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .liquidGlass(
                            RoundedRectangle(cornerRadius: 12, style: .continuous),
                            tint: isSettingsSelected ? accent.opacity(0.24) : nil,
                            interactive: true
                        )
                }
                .buttonStyle(.plain)
                .help("设置 (⌘,)")
            }
        }
        .padding(10)
    }

    private var accountTitle: String {
        switch auth.state {
        case .restoring: "恢复登录…"
        case .loggedOut: "登录账号"
        case .loggedIn(let user): user?.nickname ?? "已登录"
        }
    }

    @ViewBuilder
    private var accountAvatar: some View {
        if let user = auth.currentUser {
            AvatarView(
                author: Author(id: user.userId ?? "", nickname: user.nickname ?? "我",
                               avatarURL: URL(webImage: user.avatarURL)),
                size: 32
            )
        } else {
            Image(systemName: "person.crop.circle.fill")
                .resizable()
                .frame(width: 32, height: 32)
                .foregroundStyle(.secondary)
        }
    }

    private var pages: some View {
        ZStack {
            ForEach(TabID.allCases) { tab in
                if visited.contains(tab) {
                    page(tab)
                        .opacity(tab == navigation.selection ? 1 : 0)
                        .allowsHitTesting(tab == navigation.selection)
                        .accessibilityHidden(tab != navigation.selection)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func page(_ tab: TabID) -> some View {
        switch tab {
        case .explore: ExploreView(isActive: navigation.selection == .explore)
        case .live: LiveView(isActive: navigation.selection == .live)
        case .publish: PublishView()
        case .search: SearchView(isActive: navigation.selection == .search)
        case .messages: MessagesView(isActive: navigation.selection == .messages)
        case .settings: SettingsView()
        case .me: ProfileView()
        }
    }
}

/// Shown for features that need an account.
struct LoginRequiredView: View {
    let feature: String
    @Environment(AppNavigation.self) private var navigation

    var body: some View {
        ContentUnavailableView {
            Label("登录后查看\(feature)", systemImage: "lock")
        } description: {
            Text("请在“我”页面通过浏览器登录小红书账号")
        } actions: {
            Button("前往登录") {
                navigation.selection = .me
            }
            .liquidGlassButton(prominent: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 我: profile when logged in, QR login otherwise.
struct ProfileView: View {
    @Environment(AuthModel.self) private var auth

    var body: some View {
        Group {
            switch auth.state {
            case .restoring:
                ProgressView("正在恢复登录状态…")
            case .loggedOut:
                LoginView()
            case .loggedIn(let user):
                HomeView(user: user)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
