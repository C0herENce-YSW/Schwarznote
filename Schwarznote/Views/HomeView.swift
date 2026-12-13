//
//  HomeView.swift
//  Schwarznote
//
//  Full personal account profile secondary page ("我的账号主页"):
//  - Top-left Liquid Glass back button, scroll-to-top, and refresh
//  - Avatar, nickname + "编辑资料" button (macOS Control Center Bento editor),
//    Red ID, IP location, bio, tags, and follow/fans/likes stats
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
    @Environment(PrivacySettings.self) private var privacy
    let user: XHSUser?
    let onBack: () -> Void

    @State private var profile: UserProfile?
    @State private var remoteBannerURL: URL?
    @State private var profileError: String?
    @State private var overrides: LocalProfileOverrides?
    @State private var showingEditProfile = false
    @State private var activeTab: ProfileTab = .posted
    @State private var postedNotes = Pager<Note>()
    @State private var collectedNotes = Pager<Note>()
    @State private var likedNotes = Pager<Note>()
    @State private var selectedNote: Note?
    @State private var actionError: String?
    @State private var refreshNonce = 0

    private var effectiveBannerURL: URL? {
        profile?.bannerURL ?? remoteBannerURL
    }

    private var userID: String { user?.userId ?? "" }

    private var activePager: Pager<Note> {
        switch activeTab {
        case .posted: postedNotes
        case .collected: collectedNotes
        case .liked: likedNotes
        }
    }

    private var displayName: String {
        if let custom = overrides?.nickname, !custom.isEmpty { return custom }
        if let name = profile?.nickname, !name.isEmpty { return name }
        return user?.nickname ?? "我的主页"
    }

    private var displayRedID: String? {
        if let custom = overrides?.redID, !custom.isEmpty { return custom }
        return profile?.redID
    }

    private var displayBio: String {
        if let custom = overrides?.bio, !custom.isEmpty { return custom }
        return profile?.bio ?? ""
    }

    private var avatarURL: URL? {
        profile?.avatarURL ?? URL(webImage: user?.avatarURL)
    }

    private var editableSeed: LocalProfileOverrides {
        var seed = overrides ?? LocalProfileOverrides()
        if seed.nickname.isEmpty { seed.nickname = profile?.nickname ?? user?.nickname ?? "" }
        if seed.redID.isEmpty { seed.redID = profile?.redID ?? "" }
        if seed.bio.isEmpty { seed.bio = profile?.bio ?? "" }
        if seed.region.isEmpty { seed.region = profile?.ipLocation ?? "" }
        return seed
    }

    var body: some View {
        SecondaryPageContainer(item: selectedNote, hidesTopBar: false) {
            ScrollViewReader { scroll in
                VStack(spacing: 0) {
                    topBar(scroll: scroll)
                    Divider()

                    GeometryReader { geo in
                        ScrollView {
                            VStack(alignment: .center, spacing: 22) {
                                Color.clear
                                    .frame(height: 0)
                                    .id(ScrollTop.id)

                                profileHeader
                                    .frame(maxWidth: 960)

                                tabBar
                                    .frame(maxWidth: .infinity, alignment: .center)

                                notesSection(availableWidth: max(geo.size.width - 48, 240))
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 20)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        GlassContainer(spacing: 8) {
                            HStack(spacing: 8) {
                                Button {
                                    withAnimation(.snappy(duration: 0.28)) {
                                        scroll.scrollTo(ScrollTop.id, anchor: .top)
                                    }
                                } label: {
                                    Image(systemName: "arrow.up.to.line")
                                        .font(.system(size: 15, weight: .semibold))
                                        .frame(width: 38, height: 38)
                                        .contentShape(Circle())
                                        .liquidGlass(Circle(), interactive: true)
                                }
                                .buttonStyle(.plain)
                                .help("返回顶部")

                                Button {
                                    refreshNonce += 1
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 15, weight: .semibold))
                                        .frame(width: 38, height: 38)
                                        .contentShape(Circle())
                                        .liquidGlass(Circle(), interactive: true)
                                }
                                .buttonStyle(.plain)
                                .help("刷新主页")
                            }
                        }
                        .padding(22)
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
        .task(id: "\(userID)-\(refreshNonce)") {
            overrides = LocalProfileOverrides.load(for: userID)
            await loadProfile()
            await loadTab(activeTab, force: true)
        }
        .task(id: activeTab) {
            await loadTab(activeTab, force: false)
        }
        .sheet(isPresented: $showingEditProfile) {
            EditProfileSheet(
                userID: userID,
                initial: editableSeed,
                remoteAvatarURL: avatarURL,
                remoteBackgroundURL: effectiveBannerURL
            ) { saved in
                overrides = saved
            }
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

            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    // MARK: - Profile Header

    private var profileHeader: some View {
        let localBgImage = overrides?.backgroundLocalPath.flatMap { NSImage(contentsOfFile: $0) }
        let hasBgImage = localBgImage != nil || effectiveBannerURL != nil

        return VStack(alignment: .center, spacing: 12) {
            profileAvatarView
                .overlay(
                    Circle()
                        .strokeBorder(hasBgImage ? Color.white.opacity(0.85) : Color.primary.opacity(0.08), lineWidth: 2)
                )
                .shadow(color: .black.opacity(0.18), radius: 8, y: 3)

            // Nickname + "编辑资料" pill right beside it
            HStack(spacing: 10) {
                Text(displayName)
                    .appFont(.title2)
                    .foregroundStyle(hasBgImage ? .white : .primary)
                    .textSelection(.enabled)

                Button {
                    showingEditProfile = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "pencil")
                            .font(.system(size: 11, weight: .semibold))
                        Text("编辑资料")
                            .appFont(.custom(size: 12, bold: false))
                    }
                    .foregroundStyle(hasBgImage ? .white : .primary)
                    .padding(.horizontal, 11)
                    .frame(height: 26)
                    .contentShape(Capsule())
                    .liquidGlass(
                        Capsule(),
                        tint: hasBgImage ? Color.black.opacity(0.28) : nil,
                        interactive: true
                    )
                }
                .buttonStyle(.plain)
            }

            let meta = [
                displayRedID.map { "小红书号：\($0)" },
                profile?.ipLocation.map { "IP属地：\($0)" },
            ].compactMap { $0 }

            if !meta.isEmpty {
                Text(meta.joined(separator: "  ·  "))
                    .appFont(.caption)
                    .foregroundStyle(hasBgImage ? .white.opacity(0.86) : .secondary)
                    .textSelection(.enabled)
            }

            if !displayBio.isEmpty {
                Text(displayBio)
                    .appFont(.callout)
                    .foregroundStyle(hasBgImage ? .white.opacity(0.94) : .primary.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .frame(maxWidth: 620)
                    .textSelection(.enabled)
            }

            // Optional badges from Edit Profile (gender / region / occupation / education)
            let extraTags = profileExtraTags
            if !extraTags.isEmpty {
                HStack(spacing: 6) {
                    ForEach(extraTags, id: \.self) { tag in
                        Text(tag)
                            .appFont(.caption2)
                            .foregroundStyle(hasBgImage ? .white.opacity(0.92) : .secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                Capsule().fill(hasBgImage ? Color.white.opacity(0.2) : Color.primary.opacity(0.06))
                            )
                    }
                }
            }

            if let stats = profile?.stats, !stats.isEmpty {
                HStack(spacing: 28) {
                    ForEach(stats, id: \.self) { stat in
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(stat.count)
                                .appFont(.headline)
                                .foregroundStyle(hasBgImage ? .white : .primary)
                            Text(stat.name)
                                .appFont(.callout)
                                .foregroundStyle(hasBgImage ? .white.opacity(0.82) : .secondary)
                        }
                    }
                }
                .padding(.top, 2)
            } else if let profileError {
                Text(profileError)
                    .appFont(.caption)
                    .foregroundStyle(hasBgImage ? .white.opacity(0.82) : .secondary)
            } else if user == nil {
                Text("已恢复登录信息，暂时无法获取详细资料")
                    .appFont(.callout)
                    .foregroundStyle(.secondary)
            } else if profile == nil {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.horizontal, 28)
        .padding(.vertical, 26)
        .frame(minHeight: 220)
        .background {
            if let localBgImage {
                Image(nsImage: localBgImage)
                    .resizable()
                    .scaledToFill()
                    .overlay(
                        LinearGradient(
                            colors: [.black.opacity(0.28), .black.opacity(0.62)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            } else if let bannerURL = effectiveBannerURL {
                CachedAsyncImage(url: bannerURL, maxPixelSize: 1400, contentMode: .fill) {
                    Color.primary.opacity(0.05)
                }
                .overlay(
                    LinearGradient(
                        colors: [.black.opacity(0.28), .black.opacity(0.62)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            } else {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                    )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(hasBgImage ? 0.14 : 0.06), lineWidth: 0.75)
        )
    }

    @ViewBuilder
    private var profileAvatarView: some View {
        if let path = overrides?.avatarLocalPath, let nsImage = NSImage(contentsOfFile: path) {
            Image(nsImage: nsImage)
                .resizable()
                .scaledToFill()
                .frame(width: 88, height: 88)
                .clipShape(Circle())
        } else {
            AvatarView(
                author: Author(id: userID, nickname: displayName, avatarURL: avatarURL),
                size: 88
            )
        }
    }

    private var profileExtraTags: [String] {
        guard let overrides else { return [] }
        var tags: [String] = []
        if overrides.gender != .secret { tags.append(overrides.gender.rawValue) }
        if !overrides.region.isEmpty && overrides.region != profile?.ipLocation { tags.append(overrides.region) }
        if !overrides.occupation.isEmpty { tags.append(overrides.occupation) }
        if !overrides.education.isEmpty { tags.append(overrides.education) }
        return tags
    }

    // MARK: - Tabs & Notes Grid

    private var visibleTabs: [ProfileTab] {
        ProfileTab.allCases.filter { tab in
            switch tab {
            case .posted: true
            case .collected: !privacy.hideSavedTab
            case .liked: !privacy.hideLikedTab
            }
        }
    }

    private var tabBar: some View {
        let accent = Color(nsColor: .controlAccentColor)
        return HStack(spacing: 0) {
            Spacer(minLength: 0)
            GlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(visibleTabs) { tab in
                        let isSelected = activeTab == tab
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                activeTab = tab
                            }
                        } label: {
                            Text(tab.rawValue)
                                .appFont(.custom(size: 13, bold: isSelected))
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                                .padding(.horizontal, 16)
                                .frame(height: 32)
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
            Spacer(minLength: 0)
        }
        .onChange(of: privacy.hideSavedTab) { _, hidden in
            if hidden && activeTab == .collected { activeTab = .posted }
        }
        .onChange(of: privacy.hideLikedTab) { _, hidden in
            if hidden && activeTab == .liked { activeTab = .posted }
        }
    }

    @ViewBuilder
    private func notesSection(availableWidth: CGFloat) -> some View {
        let pager = activePager

        if pager.items.isEmpty, let error = pager.error {
            ErrorView(message: error) {
                await loadTab(activeTab, force: true)
            }
            .frame(maxWidth: .infinity)
        } else if pager.items.isEmpty, !pager.isLoading {
            ContentUnavailableView {
                Label(emptyTitle(for: activeTab), systemImage: emptyIcon(for: activeTab))
            } description: {
                Text(emptyDescription(for: activeTab))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 56)
        }

        if !pager.items.isEmpty {
            let spacing: CGFloat = 18
            let idealCardWidth: CGFloat = 225
            let maxColumns = max(1, Int((availableWidth + spacing) / (idealCardWidth + spacing)))
            let colCount = min(pager.items.count, maxColumns)
            let cardWidth = min(
                250,
                max(185, (availableWidth - CGFloat(maxColumns - 1) * spacing) / CGFloat(maxColumns))
            )
            let gridColumns = Array(repeating: GridItem(.fixed(cardWidth), spacing: spacing), count: colCount)

            LazyVGrid(columns: gridColumns, alignment: .center, spacing: 20) {
                ForEach(pager.items) { note in
                    NoteCard(
                        note: note,
                        onOpen: { selectedNote = note },
                        onToggleLike: { toggleLike(note, in: pager) }
                    )
                    .task { await pager.loadMoreIfNeeded(current: note) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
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
        guard !userID.isEmpty else { return }
        profileError = nil
        do {
            let loaded = try await auth.client.userProfile(id: userID, xsecToken: "", xsecSource: "pc_me")
            profile = loaded
            if let banner = loaded.bannerURL {
                remoteBannerURL = banner
            } else {
                remoteBannerURL = await auth.client.fetchProfileBannerURL(userID: userID, isSelf: true)
            }
        } catch {
            profileError = error.localizedDescription
            if remoteBannerURL == nil {
                remoteBannerURL = await auth.client.fetchProfileBannerURL(userID: userID, isSelf: true)
            }
        }
    }

    private func loadTab(_ tab: ProfileTab, force: Bool) async {
        guard !userID.isEmpty else { return }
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
                try await client.userNotes(id: userID, xsecToken: "", xsecSource: "pc_me", cursor: cursor)
            }
        case .collected:
            await pager.reset { cursor, _ in
                try await client.userCollectedNotes(id: userID, cursor: cursor)
            }
        case .liked:
            await pager.reset { cursor, _ in
                try await client.userLikedNotes(id: userID, cursor: cursor)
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
