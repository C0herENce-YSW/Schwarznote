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
            case .live: "直播广场"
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

        static let plainTabs: [TabID] = [.search, .messages, .settings]
    }

    private enum SidebarItem: Hashable {
        case exploreChannel(Channel)
        case liveCategory(LiveCategory)
        case publishSection(PublishSection)
        case tab(TabID)
    }

    @Environment(AuthModel.self) private var auth
    @Environment(AppNavigation.self) private var navigation
    /// Pages are created on first visit and then kept, so each keeps its scroll position and state.
    @State private var visited: Set<TabID> = []
    @State private var exploreExpanded = false
    @State private var liveExpanded = false
    @State private var publishExpanded = false

    var body: some View {
        @Bindable var navigation = navigation

        NavigationSplitView {
            sidebar(selection: $navigation.selection)
                .navigationSplitViewColumnWidth(min: 185, ideal: 210, max: 250)
        } detail: {
            pages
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
                case .publish: .publishSection(navigation.publishSection)
                case .me: nil
                case let other: .tab(other)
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
                case .publishSection(let section):
                    navigation.publishSection = section
                    selection.wrappedValue = .publish
                case .tab(let tab):
                    selection.wrappedValue = tab
                }
            }
        )

        return VStack(spacing: 0) {
            List(selection: listSelection) {
                // 1. 发现（默认折叠，点击右侧三角展开）
                collapsibleGroupHeader(
                    tab: .explore,
                    isExpanded: $exploreExpanded,
                    isSelected: selection.wrappedValue == .explore
                ) {
                    selection.wrappedValue = .explore
                }

                if exploreExpanded {
                    ForEach(Channel.allCases) { channel in
                        let isSelected = selection.wrappedValue == .explore && navigation.exploreChannel == channel
                        sidebarSubItem(channel.rawValue, isSelected: isSelected)
                            .tag(SidebarItem.exploreChannel(channel))
                    }
                }

                // 2. 直播广场（默认折叠，点击右侧三角展开）
                collapsibleGroupHeader(
                    tab: .live,
                    isExpanded: $liveExpanded,
                    isSelected: selection.wrappedValue == .live
                ) {
                    selection.wrappedValue = .live
                }

                if liveExpanded {
                    ForEach(navigation.liveCategories) { category in
                        let isSelected = selection.wrappedValue == .live && navigation.liveCategory == category
                        sidebarSubItem(category.name, isSelected: isSelected)
                            .tag(SidebarItem.liveCategory(category))
                    }
                }

                // 3. 发布（默认折叠，点击右侧三角展开）
                collapsibleGroupHeader(
                    tab: .publish,
                    isExpanded: $publishExpanded,
                    isSelected: selection.wrappedValue == .publish
                ) {
                    selection.wrappedValue = .publish
                }

                if publishExpanded {
                    ForEach(PublishSection.allCases) { section in
                        let isSelected = selection.wrappedValue == .publish && navigation.publishSection == section
                        sidebarSubItem(section.rawValue, isSelected: isSelected)
                            .tag(SidebarItem.publishSection(section))
                    }
                }

                // 4. 其余一级菜单（与上方一级菜单像素级对齐）
                ForEach(TabID.plainTabs) { tab in
                    sidebarPrimaryLabel(tab: tab, isSelected: selection.wrappedValue == tab)
                        .padding(.vertical, 2)
                        .tag(SidebarItem.tab(tab))
                }
            }
            .listStyle(.sidebar)

            Divider()

            accountFooter(selection: selection)
        }
        .hideWindowTitle()
    }

    private func sidebarPrimaryLabel(tab: TabID, isSelected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: tab.systemImage)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isSelected ? Color.accentColor : .primary)
                .frame(width: 18, alignment: .center)
            Text(tab.title)
                .font(.system(size: 14, weight: .medium))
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

    /// Secondary sidebar item: text only, smaller font, aligned pixel-for-pixel with the
    /// left edge of the level-1 title text (18pt icon + 8pt spacing = 26pt).
    private func sidebarSubItem(_ title: String, isSelected: Bool) -> some View {
        Text(title)
            .font(.system(size: 12, weight: isSelected ? .medium : .regular))
            .foregroundStyle(isSelected ? .primary : .secondary)
            .padding(.leading, 26)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func accountFooter(selection: Binding<TabID>) -> some View {
        let isSelected = selection.wrappedValue == .me
        return Button {
            selection.wrappedValue = .me
        } label: {
            HStack(spacing: 10) {
                accountAvatar
                VStack(alignment: .leading, spacing: 2) {
                    Text(accountTitle)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    Text(auth.isLoggedIn ? "小红书账号" : "点击登录小红书")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .liquidGlass(
                RoundedRectangle(cornerRadius: 12, style: .continuous),
                tint: isSelected ? Color.accentColor.opacity(0.28) : nil,
                interactive: true
            )
        }
        .buttonStyle(.plain)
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
