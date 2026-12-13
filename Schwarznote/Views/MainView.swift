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
            case .explore: "发现"
            case .live: "直播"
            case .messages: "消息"
            case .publish: "发布"
            case .search: "发现"
            case .settings: "设置"
            case .me: "账号"
            }
        }

        var systemImage: String {
            switch self {
            case .explore: "sparkles"
            case .live: "dot.radiowaves.left.and.right"
            case .messages: "bubble.left.and.bubble.right"
            case .publish: "square.and.pencil"
            case .search: "magnifyingglass"
            case .settings: "gearshape"
            case .me: "person.crop.circle"
            }
        }

        static let horizontalTabs: [TabID] = [.explore, .live, .messages, .publish]
    }

    @Environment(AuthModel.self) private var auth
    @Environment(AppNavigation.self) private var navigation
    @Environment(AppearanceSettings.self) private var appearance
    /// Pages are created on first visit and then kept so each preserves scroll position and state.
    @State private var visited: Set<TabID> = []
    @FocusState private var topSearchFocused: Bool

    var body: some View {
        SecondaryPageContainer(isShowingDetail: navigation.showingAccountPage, hidesTopBar: false) {
            VStack(spacing: 0) {
                if !navigation.isInSecondaryPage {
                    topNavigationBar
                }

                pages
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            }
        }
        .onChange(of: navigation.focusSearchNonce) { _, _ in
            if !navigation.showingAccountPage && !navigation.isInSecondaryPage
                && (navigation.selection == .explore || navigation.selection == .live)
            {
                topSearchFocused = true
            }
        }
    }

    // MARK: - Single-Row Top Bar (Navigation + Top/Refresh + Stretched Search + Account)

    private var topNavigationBar: some View {
        @Bindable var navigation = navigation
        let accent = Color(nsColor: .controlAccentColor)

        return HStack(spacing: 8) {
            // 1. Far-left: horizontal Liquid Glass navigation tabs (发现 / 直播 / 消息 / 发布)
            GlassContainer(spacing: 4) {
                HStack(spacing: 4) {
                    ForEach(TabID.horizontalTabs) { tab in
                        let isSelected = navigation.selection == tab
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                navigation.selection = tab
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: tab.systemImage)
                                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                Text(tab.title)
                                    .appFont(.custom(size: 13, bold: isSelected))
                            }
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .contentShape(Capsule())
                            .liquidGlass(
                                Capsule(),
                                tint: isSelected ? accent : nil,
                                interactive: true
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .fixedSize(horizontal: true, vertical: false)

            // Subtle vertical divider separating navigation tabs from scroll-to-top / refresh controls
            Capsule()
                .fill(Color.primary.opacity(0.18))
                .frame(width: 1, height: 18)
                .padding(.horizontal, 4)

            // 2. Right next to the 4 tabs: circular Scroll-to-Top & Refresh buttons
            GlassContainer(spacing: 4) {
                HStack(spacing: 4) {
                    Button {
                        navigation.scrollToTopNonce += 1
                    } label: {
                        Image(systemName: "arrow.up.to.line")
                            .font(.system(size: 12.5, weight: .semibold))
                            .frame(width: 30, height: 30)
                            .contentShape(Circle())
                            .liquidGlass(Circle(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .help("返回顶部")

                    Button {
                        navigation.refreshNonce += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12.5, weight: .semibold))
                            .frame(width: 30, height: 30)
                            .contentShape(Circle())
                            .liquidGlass(Circle(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .help("刷新 (⌘R)")
                }
            }
            .fixedSize(horizontal: true, vertical: false)

            // 3. Stretched search bar on 发现 & 直播
            if navigation.selection == .explore {
                exploreSearchBar(text: $navigation.exploreSearchText)
                    .frame(maxWidth: .infinity)
            } else if navigation.selection == .live {
                liveSearchBar(text: $navigation.liveSearchText)
                    .frame(maxWidth: .infinity)
            } else {
                Spacer(minLength: 0)
            }

            // 4. Compact right Account capsule ("我")
            accountButton(accent: accent)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 6)
    }

    private func exploreSearchBar(text: Binding<String>) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            TextField("", text: text)
                .textFieldStyle(.plain)
                .appFont(.callout)
                .focused($topSearchFocused)
                .onSubmit {
                    navigation.exploreSearchSubmitNonce += 1
                }
            if !text.wrappedValue.isEmpty {
                Button {
                    text.wrappedValue = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .liquidGlass(Capsule(), interactive: true)
    }

    private func liveSearchBar(text: Binding<String>) -> some View {
        let trimmed = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let looksLikeDirectRoom = !trimmed.isEmpty && (
            trimmed.contains("xiaohongshu.com")
                || trimmed.contains("xhslink.com")
                || (trimmed.count >= 6 && trimmed.allSatisfy { $0.isNumber })
        )

        return HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            TextField("", text: text)
                .textFieldStyle(.plain)
                .appFont(.callout)
                .focused($topSearchFocused)
                .onSubmit {
                    navigation.liveSearchSubmitNonce += 1
                }
            if looksLikeDirectRoom {
                Button("进入") {
                    navigation.liveSearchSubmitNonce += 1
                }
                .liquidGlassButton(prominent: true)
                .controlSize(.mini)
            }
            if !text.wrappedValue.isEmpty {
                Button {
                    text.wrappedValue = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .liquidGlass(Capsule(), interactive: true)
    }

    private func accountButton(accent: Color) -> some View {
        let isSelected = navigation.showingAccountPage
        return Button {
            navigation.showingAccountPage = true
        } label: {
            HStack(spacing: 5) {
                accountAvatar
                Text("我")
                    .appFont(.custom(size: 13, bold: isSelected))
                    .foregroundStyle(isSelected ? .white : .primary)
            }
            .padding(.leading, 4)
            .padding(.trailing, 10)
            .frame(height: 30)
            .contentShape(Capsule())
            .liquidGlass(
                Capsule(),
                tint: isSelected ? accent : nil,
                interactive: true
            )
        }
        .buttonStyle(.plain)
        .help(auth.currentUser?.nickname ?? "我的账号主页")
    }

    @ViewBuilder
    private var accountAvatar: some View {
        if let user = auth.currentUser {
            AvatarView(
                author: Author(id: user.userId ?? "", nickname: user.nickname ?? "我",
                               avatarURL: URL(webImage: user.avatarURL)),
                size: 22
            )
        } else {
            Image(systemName: "person.crop.circle.fill")
                .resizable()
                .frame(width: 22, height: 22)
                .foregroundStyle(.secondary)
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
