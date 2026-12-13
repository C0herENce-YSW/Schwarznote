//
//  HomeView.swift
//  Schwarznote
//
//  Full personal account profile secondary page ("我的账号主页"):
//  - Top-left Liquid Glass back button, scroll-to-top, refresh, and logout
//  - Avatar, nickname, Red ID, IP location, bio, and follow/fans/likes stats
//  - Switchable tabs for 笔记 / 收藏 / 赞过 with 120Hz NoteCard grid and nested NoteDetailView
//

import AppKit
import SwiftUI

struct HomeView: View {
    enum ProfileTab: String, CaseIterable, Identifiable {
        case posted = "笔记"
        case collected = "收藏"
        case liked = "赞过"

        var id: String { rawValue }
    }

    @Environment(AuthModel.self) private var auth
    @Environment(AppearanceSettings.self) private var appearance
    let user: XHSUser?
    let onBack: () -> Void

    @State private var profile: UserProfile?
    @State private var profileError: String?
    @State private var activeTab: ProfileTab = .posted
    @State private var postedNotes = Pager<Note>()
    @State private var collectedNotes = Pager<Note>()
    @State private var likedNotes = Pager<Note>()
    @State private var selectedNote: Note?
    @State private var actionError: String?
    @State private var confirmingLogout = false
    @State private var refreshNonce = 0

    private let columns = [GridItem(.adaptive(minimum: 195, maximum: 260), spacing: 18)]

    private var activePager: Pager<Note> {
        switch activeTab {
        case .posted: postedNotes
        case .collected: collectedNotes
        case .liked: likedNotes
        }
    }

    private var displayName: String {
        if let name = profile?.nickname, !name.isEmpty { return name }
        return user?.nickname ?? "我的主页"
    }

    private var avatarURL: URL? {
        profile?.avatarURL ?? URL(webImage: user?.avatarURL)
    }

    var body: some View {
        SecondaryPageContainer(item: selectedNote, hidesTopBar: false) {
            ScrollViewReader { scroll in
                VStack(spacing: 0) {
                    topBar(scroll: scroll)
                    Divider()

                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            Color.clear
                                .frame(height: 0)
                                .id(ScrollTop.id)

                            profileHeader

                            tabBar

                            notesSection
                        }
                        .padding(.horizontal, 24)
                        .padding(.vertical, 20)
                    }
                }
            }
        } detail: { note in
            NoteDetailView(
                note: note,
                xsecSource: "pc_user",
                onBack: { selectedNote = nil },
                onLikeChange: { liked, likes in
                    for pager in [postedNotes, collectedNotes, likedNotes] {
                        pager.update(note.id) {
                            $0.liked = liked
                            $0.likes = likes
                        }
                    }
                }
            )
        }
        .background(appearance.backgroundColor)
        .task(id: "\(user?.userId ?? "")-\(refreshNonce)") {
            await loadProfile()
            await loadTab(activeTab, force: true)
        }
        .task(id: activeTab) {
            await loadTab(activeTab, force: false)
        }
        .confirmationDialog("确定退出当前小红书账号？", isPresented: $confirmingLogout, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                auth.logOut()
            }
            Button("取消", role: .cancel) {}
        }
        .alert("操作失败", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("好") {}
        } message: {
            Text(actionError ?? "")
        }
    }

    // MARK: - Top Bar

    private func topBar(scroll: ScrollViewProxy) -> some View {
        HStack(spacing: 8) {
            Button(action: onBack) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("返回")
                        .appFont(.custom(size: 13, bold: false))
                }
                .padding(.horizontal, 11)
                .frame(height: 30)
                .contentShape(Capsule())
                .liquidGlass(Capsule(), interactive: true)
            }
            .buttonStyle(.plain)
            .background {
                if selectedNote == nil {
                    Button("") { onBack() }
                        .keyboardShortcut(.cancelAction)
                        .opacity(0)
                        .allowsHitTesting(false)
                }
            }

            Capsule()
                .fill(Color.primary.opacity(0.18))
                .frame(width: 1, height: 18)
                .padding(.horizontal, 4)

            GlassContainer(spacing: 4) {
                HStack(spacing: 4) {
                    Button {
                        withAnimation(.snappy(duration: 0.28)) {
                            scroll.scrollTo(ScrollTop.id, anchor: .top)
                        }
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
                        refreshNonce += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12.5, weight: .semibold))
                            .frame(width: 30, height: 30)
                            .contentShape(Circle())
                            .liquidGlass(Circle(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .help("刷新主页")
                }
            }

            Spacer()

            Button {
                confirmingLogout = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 12))
                    Text("退出登录")
                        .appFont(.custom(size: 12.5, bold: false))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 11)
                .frame(height: 30)
                .contentShape(Capsule())
                .liquidGlass(Capsule(), interactive: true)
            }
            .buttonStyle(.plain)
            .help("退出当前账号")
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    // MARK: - Profile Header

    private var profileHeader: some View {
        HStack(alignment: .top, spacing: 22) {
            AvatarView(
                author: Author(id: user?.userId ?? "", nickname: displayName, avatarURL: avatarURL),
                size: 88
            )
            .shadow(color: .black.opacity(0.1), radius: 6, y: 2)

            VStack(alignment: .leading, spacing: 8) {
                Text(displayName)
                    .appFont(.title2)
                    .textSelection(.enabled)

                if let profile {
                    let meta = [
                        profile.redID.map { "小红书号：\($0)" },
                        profile.ipLocation.map { "IP属地：\($0)" },
                    ].compactMap { $0 }

                    if !meta.isEmpty {
                        Text(meta.joined(separator: "  ·  "))
                            .appFont(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }

                    if !profile.bio.isEmpty {
                        Text(profile.bio)
                            .appFont(.callout)
                            .foregroundStyle(.primary.opacity(0.9))
                            .lineLimit(4)
                            .textSelection(.enabled)
                    }

                    if !profile.stats.isEmpty {
                        HStack(spacing: 24) {
                            ForEach(profile.stats, id: \.self) { stat in
                                HStack(alignment: .firstTextBaseline, spacing: 4) {
                                    Text(stat.count)
                                        .appFont(.headline)
                                    Text(stat.name)
                                        .appFont(.callout)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.top, 2)
                    }
                } else if let profileError {
                    Text(profileError)
                        .appFont(.caption)
                        .foregroundStyle(.secondary)
                } else if user == nil {
                    Text("已恢复登录信息，暂时无法获取详细资料")
                        .appFont(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.primary.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
        )
    }

    // MARK: - Tabs & Notes Grid

    private var tabBar: some View {
        let accent = Color(nsColor: .controlAccentColor)
        return GlassContainer(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(ProfileTab.allCases) { tab in
                    let isSelected = activeTab == tab
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            activeTab = tab
                        }
                    } label: {
                        Text(tab.rawValue)
                            .appFont(.custom(size: 13, bold: isSelected))
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                            .padding(.horizontal, 14)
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
                Spacer()
            }
        }
    }

    @ViewBuilder
    private var notesSection: some View {
        let pager = activePager

        if pager.items.isEmpty, let error = pager.error {
            ErrorView(message: error) {
                await loadTab(activeTab, force: true)
            }
        } else if pager.items.isEmpty, !pager.isLoading {
            ContentUnavailableView {
                Label(emptyTitle(for: activeTab), systemImage: emptyIcon(for: activeTab))
            } description: {
                Text(emptyDescription(for: activeTab))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 56)
        }

        LazyVGrid(columns: columns, spacing: 20) {
            ForEach(pager.items) { note in
                NoteCard(
                    note: note,
                    onOpen: { selectedNote = note },
                    onToggleLike: { toggleLike(note, in: pager) }
                )
                .task { await pager.loadMoreIfNeeded(current: note) }
            }
        }

        if pager.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        }
    }

    private func emptyTitle(for tab: ProfileTab) -> String {
        switch tab {
        case .posted: "还没有发布笔记"
        case .collected: "还没有收藏笔记"
        case .liked: "还没有赞过笔记"
        }
    }

    private func emptyIcon(for tab: ProfileTab) -> String {
        switch tab {
        case .posted: "doc.richtext"
        case .collected: "star"
        case .liked: "heart"
        }
    }

    private func emptyDescription(for tab: ProfileTab) -> String {
        switch tab {
        case .posted: "发布后的图文和视频笔记会展示在这里"
        case .collected: "你在小红书收藏的笔记会展示在这里"
        case .liked: "你点过赞的笔记会展示在这里"
        }
    }

    // MARK: - Data Loading

    private func loadProfile() async {
        guard let userId = user?.userId, !userId.isEmpty else { return }
        profileError = nil
        do {
            profile = try await auth.client.userProfile(id: userId, xsecToken: "", xsecSource: "pc_me")
        } catch {
            profileError = error.localizedDescription
        }
    }

    private func loadTab(_ tab: ProfileTab, force: Bool) async {
        guard let userId = user?.userId, !userId.isEmpty else { return }
        let pager: Pager<Note>
        switch tab {
        case .posted: pager = postedNotes
        case .collected: pager = collectedNotes
        case .liked: pager = likedNotes
        }
        if !force && (!pager.items.isEmpty || pager.isLoading) { return }

        let client = auth.client
        switch tab {
        case .posted:
            await pager.reset { cursor, _ in
                try await client.userNotes(id: userId, xsecToken: "", xsecSource: "pc_me", cursor: cursor)
            }
        case .collected:
            await pager.reset { cursor, _ in
                try await client.userCollectedNotes(id: userId, cursor: cursor)
            }
        case .liked:
            await pager.reset { cursor, _ in
                try await client.userLikedNotes(id: userId, cursor: cursor)
            }
        }
    }

    private func toggleLike(_ note: Note, in pager: Pager<Note>) {
        let client = auth.client
        Task {
            if let error = await pager.toggleLike(of: note, client: client) {
                actionError = error
            }
        }
    }
}
