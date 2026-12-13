//
//  MainView.swift
//  Schwarznote
//
//  Clean horizontal macOS navigation shell:
//  - Centered horizontal Liquid Glass bar with 发现 / 直播 / 消息 / 发布
//  - Top-right Account capsule button
//  - Settings moved to the native macOS menu bar Settings window (⌘,)
//

import AppKit
import SwiftUI

struct MainView: View {
    enum TabID: String, CaseIterable, Identifiable {
        case explore, live, messages, publish, search, settings, me

        var id: String { rawValue }

        var title: String {
            switch self {
            case .explore: "主页"
            case .live: "直播"
            case .messages: "消息"
            case .publish: "发布"
            case .search: "主页"
            case .settings: "设置"
            case .me: "我"
            }
        }

        var systemImage: String {
            switch self {
            case .explore: "house"
            case .live: "dot.radiowaves.left.and.right"
            case .messages: "bubble.left.and.bubble.right"
            case .publish: "square.and.pencil"
            case .search: "magnifyingglass"
            case .settings: "gearshape"
            case .me: "person.crop.circle"
            }
        }
    }

    @Environment(AuthModel.self) private var auth
    @Environment(AppNavigation.self) private var navigation
    @Environment(AppearanceSettings.self) private var appearance
    /// Pages are created on first visit and then kept so each preserves scroll position and state.
    @State private var visited: Set<TabID> = []
    /// Remembers whether the left 主页/直播 group last showed 主页 or 直播.
    @State private var lastHomeTab: TabID = .explore
    @State private var showingHomeMenu = false
    @State private var isSearchExpanded = false
    @FocusState private var topSearchFocused: Bool

    private var isHomeGroupActive: Bool {
        navigation.selection == .explore || navigation.selection == .live
    }

    private var activeHomeTab: TabID {
        isHomeGroupActive ? navigation.selection : lastHomeTab
    }

    private var hasActiveSearchText: Bool {
        if navigation.selection == .live {
            return !navigation.liveSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return !navigation.exploreSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        SecondaryPageContainer(isShowingDetail: navigation.showingAccountPage, hidesTopBar: false) {
            ZStack(alignment: .top) {
                pages
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if !navigation.isInSecondaryPage {
                    topNavigationBar
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(appearance.backgroundColor.ignoresSafeArea())
        } detail: {
            ProfileView {
                navigation.showingAccountPage = false
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(appearance.backgroundColor.ignoresSafeArea())
        .hideWindowTitle()
        .onChange(of: navigation.selection, initial: true) { _, tab in
            if tab == .search || tab == .settings || tab == .me {
                if tab == .me {
                    navigation.showingAccountPage = true
                }
                navigation.selection = .explore
                visited.insert(.explore)
            } else {
                visited.insert(tab)
                if tab == .explore || tab == .live {
                    lastHomeTab = tab
                }
            }
        }
        .onChange(of: navigation.focusSearchNonce) { _, _ in
            guard !navigation.showingAccountPage && !navigation.isInSecondaryPage else { return }
            if navigation.selection != .explore && navigation.selection != .live {
                navigation.selection = .explore
            }
            withAnimation(.snappy(duration: 0.24)) {
                isSearchExpanded = true
            }
            DispatchQueue.main.async {
                topSearchFocused = true
            }
        }
        .onChange(of: topSearchFocused) { _, focused in
            if !focused && !hasActiveSearchText {
                withAnimation(.snappy(duration: 0.22)) {
                    isSearchExpanded = false
                }
            }
        }
    }

    private var isSearchActive: Bool {
        isSearchExpanded || hasActiveSearchText
    }

    // MARK: - Progressive-Blur Floating Top Header
    // Single centered group: 主页▾ · 消息 · 发布 · 搜索(inline expandable) · 我

    private var topNavigationBar: some View {
        @Bindable var navigation = navigation
        let accent = Color(nsColor: .controlAccentColor)

        return HStack {
            Spacer(minLength: 0)

            GlassContainer(spacing: 10) {
                HStack(spacing: 10) {
                    homeCollapsibleControl(accent: accent)
                    centerIconButton(tab: .messages, accent: accent)
                    centerIconButton(tab: .publish, accent: accent)
                    expandableSearchControl(navigation: $navigation)
                    accountIconButton(accent: accent)
                }
            }
            .animation(.spring(duration: 0.32, bounce: 0.14), value: isSearchActive)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .background(alignment: .top) {
            ProgressiveBlurHeaderBackground(height: 92)
                .ignoresSafeArea(.container, edges: .top)
        }
    }

    // MARK: - Icon-only 主页 ▾ Collapsible Control (dropdown preserves full text: 主页 & 直播)

    private func homeCollapsibleControl(accent: Color) -> some View {
        let displayed = activeHomeTab
        let isActive = isHomeGroupActive

        return HStack(spacing: 0) {
            Button {
                handleTabTap(displayed)
            } label: {
                Image(systemName: displayed.systemImage)
                    .font(.system(size: 15, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? Color.white : Color.primary)
                    .frame(width: 36, height: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isActive ? "\(displayed.title)（在顶部时点击刷新；已滚动时返回顶部）" : displayed.title)

            Rectangle()
                .fill((isActive ? Color.white : Color.primary).opacity(0.2))
                .frame(width: 0.75, height: 16)

            Button {
                showingHomeMenu.toggle()
            } label: {
                Image(systemName: showingHomeMenu ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isActive ? Color.white.opacity(0.9) : Color.secondary)
                    .frame(width: 24, height: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("切换主页 / 直播")
        }
        .clipShape(Capsule())
        .liquidGlass(
            Capsule(),
            tint: isActive ? accent : nil,
            interactive: true
        )
        .popover(isPresented: $showingHomeMenu, arrowEdge: .bottom) {
            homeCollapsibleMenu(accent: accent)
        }
    }

    private func homeCollapsibleMenu(accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            homeMenuOption(tab: .explore, accent: accent)
            homeMenuOption(tab: .live, accent: accent)
        }
        .padding(8)
        .frame(width: 156)
    }

    private func homeMenuOption(tab: TabID, accent: Color) -> some View {
        let isSelected = navigation.selection == tab
        return Button {
            showingHomeMenu = false
            handleTabTap(tab)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                Text(tab.title)
                    .appFont(.custom(size: 13, bold: isSelected))
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                }
            }
            .foregroundStyle(isSelected ? .white : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? accent : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Center: Icon-only 消息 · 发布 · 我

    private func centerIconButton(tab: TabID, accent: Color) -> some View {
        let isSelected = navigation.selection == tab
        return Button {
            handleTabTap(tab)
        } label: {
            Image(systemName: tab.systemImage)
                .font(.system(size: 15, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .frame(width: 38, height: 38)
                .contentShape(Circle())
                .liquidGlass(
                    Circle(),
                    tint: isSelected ? accent : nil,
                    interactive: true
                )
        }
        .buttonStyle(.plain)
        .help(isSelected && tab == .messages ? "消息（在顶部时点击刷新；已滚动时返回顶部）" : tab.title)
    }

    private func accountIconButton(accent: Color) -> some View {
        let isSelected = navigation.showingAccountPage
        return Button {
            navigation.showingAccountPage = true
        } label: {
            accountAvatar
                .frame(width: 38, height: 38)
                .contentShape(Circle())
                .liquidGlass(
                    Circle(),
                    tint: isSelected ? accent : nil,
                    interactive: true
                )
        }
        .buttonStyle(.plain)
        .help(auth.currentUser?.nickname ?? "我的主页")
    }

    // MARK: - Inline Expandable Search Control (morphs in place, pushing neighboring controls outward)

    private func expandableSearchControl(navigation: Bindable<AppNavigation>) -> some View {
        let isLive = self.navigation.selection == .live
        let textBinding = isLive ? navigation.liveSearchText : navigation.exploreSearchText
        let trimmed = textBinding.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let looksLikeDirectRoom = isLive && !trimmed.isEmpty && (
            trimmed.contains("xiaohongshu.com")
                || trimmed.contains("xhslink.com")
                || (trimmed.count >= 6 && trimmed.allSatisfy { $0.isNumber })
        )

        return HStack(spacing: isSearchActive ? 7 : 0) {
            Button {
                if !isSearchActive {
                    if self.navigation.selection != .explore && self.navigation.selection != .live {
                        self.navigation.selection = .explore
                    }
                    withAnimation(.spring(duration: 0.32, bounce: 0.14)) {
                        isSearchExpanded = true
                    }
                    DispatchQueue.main.async {
                        topSearchFocused = true
                    }
                } else {
                    topSearchFocused = true
                }
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: isSearchActive ? 13.5 : 15, weight: .medium))
                    .foregroundStyle(isSearchActive ? .secondary : .primary)
                    .frame(width: isSearchActive ? 18 : 38, height: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("搜索 (⌘F)")

            if isSearchActive {
                TextField("", text: textBinding)
                    .textFieldStyle(.plain)
                    .appFont(.callout)
                    .focused($topSearchFocused)
                    .onSubmit {
                        if isLive {
                            self.navigation.liveSearchSubmitNonce += 1
                        } else {
                            self.navigation.exploreSearchSubmitNonce += 1
                        }
                    }
                    .transition(.opacity)

                if looksLikeDirectRoom {
                    Button("进入") {
                        self.navigation.liveSearchSubmitNonce += 1
                    }
                    .liquidGlassButton(prominent: true)
                    .controlSize(.mini)
                    .transition(.opacity)
                }

                Button {
                    if !textBinding.wrappedValue.isEmpty {
                        textBinding.wrappedValue = ""
                    } else {
                        topSearchFocused = false
                        withAnimation(.spring(duration: 0.3, bounce: 0.12)) {
                            isSearchExpanded = false
                        }
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(textBinding.wrappedValue.isEmpty ? "收起搜索" : "清空搜索")
                .transition(.opacity)
            }
        }
        .padding(.horizontal, isSearchActive ? 12 : 0)
        .frame(width: isSearchActive ? 260 : 38, height: 38)
        .clipShape(Capsule())
        .liquidGlass(Capsule(), interactive: true)
    }

    private func handleTabTap(_ tab: TabID) {
        if navigation.selection != tab {
            withAnimation(.snappy(duration: 0.2)) {
                navigation.selection = tab
            }
            return
        }

        let isAtTop: Bool = switch tab {
        case .explore: navigation.isExploreAtTop
        case .live: navigation.isLiveAtTop
        case .messages: navigation.isMessagesAtTop
        default: true
        }

        if isAtTop {
            navigation.refreshNonce += 1
        } else {
            navigation.scrollToTopNonce += 1
        }
    }

    @ViewBuilder
    private var accountAvatar: some View {
        if let user = auth.currentUser {
            AvatarView(
                author: Author(id: user.userId ?? "", nickname: user.nickname ?? "我",
                               avatarURL: URL(webImage: user.avatarURL)),
                size: 28
            )
        } else {
            Image(systemName: "person.crop.circle")
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(.primary)
        }
    }

    // MARK: - Pages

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
        case .explore, .search, .settings, .me: ExploreView(isActive: navigation.selection == .explore && !navigation.showingAccountPage)
        case .live: LiveView(isActive: navigation.selection == .live && !navigation.showingAccountPage)
        case .messages: MessagesView(isActive: navigation.selection == .messages && !navigation.showingAccountPage)
        case .publish: PublishView()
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
            Text("请点击右上角「我」登录小红书账号")
        } actions: {
            Button("前往登录") {
                navigation.showingAccountPage = true
            }
            .liquidGlassButton(prominent: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 账号二级页面: full personal profile page when logged in, browser login otherwise.
struct ProfileView: View {
    @Environment(AuthModel.self) private var auth
    let onBack: () -> Void

    var body: some View {
        Group {
            switch auth.state {
            case .restoring:
                VStack(spacing: 0) {
                    accountSecondaryHeader(title: "我的主页", onBack: onBack)
                    Divider()
                    ProgressView("正在恢复登录状态…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            case .loggedOut:
                VStack(spacing: 0) {
                    accountSecondaryHeader(title: "登录小红书", onBack: onBack)
                    Divider()
                    LoginView()
                }
            case .loggedIn(let user):
                HomeView(user: user, onBack: onBack)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func accountSecondaryHeader(title: String, onBack: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Button(action: onBack) {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                    Text("返回")
                        .appFont(.callout)
                }
                .padding(.horizontal, 12)
                .frame(height: 30)
                .contentShape(Capsule())
                .liquidGlass(Capsule(), interactive: true)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)

            Text(title)
                .appFont(.headline)

            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
    }
}
