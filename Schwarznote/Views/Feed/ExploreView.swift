//
//  ExploreView.swift
//  Schwarznote
//
//  Immersive 发现 home page with an integrated top Liquid Glass search bar
//  (inline note/user search with filters) and 120Hz-optimized adaptive card grid.
//

import SwiftUI

struct ExploreView: View {
    let isActive: Bool

    @Environment(AuthModel.self) private var auth
    @Environment(AppNavigation.self) private var navigation
    @Environment(ShortcutCenter.self) private var shortcuts
    @Environment(PrivacySettings.self) private var privacy
    @State private var feed = Pager<Note>()
    @State private var searchModel = SearchModel()
    @State private var selectedNote: Note?
    @State private var selectedNoteFromSearch = false
    @State private var selectedUser: UserProfileModel?
    @State private var actionError: String?
    @State private var refreshNonce = 0
    @State private var searchRefreshNonce = 0

    private let noteColumns = [GridItem(.adaptive(minimum: 195, maximum: 260), spacing: 18)]
    private let userColumns = [GridItem(.adaptive(minimum: 340, maximum: 520), spacing: 16)]

    private var isSearching: Bool {
        !navigation.exploreSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        SecondaryPageContainer(item: selectedNote) {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Color.clear
                            .frame(height: 0)
                            .id(ScrollTop.id)

                        if isSearching && !searchModel.suggestions.isEmpty {
                            searchSuggestionsBar
                        }

                        if isSearching {
                            searchResultsSection
                        } else {
                            exploreFeedSection
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                    .padding(.top, 70)
                }
                .trackScrollAtTop { atTop in
                    navigation.isExploreAtTop = atTop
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
                                if isSearching {
                                    searchRefreshNonce += 1
                                } else {
                                    refreshNonce += 1
                                }
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 15, weight: .semibold))
                                    .frame(width: 38, height: 38)
                                    .contentShape(Circle())
                                    .liquidGlass(Circle(), interactive: true)
                            }
                            .buttonStyle(.plain)
                            .help(isSearching ? "刷新搜索结果 (⌘R)" : "刷新发现页 (⌘R)")
                        }
                    }
                    .padding(22)
                }
                .background {
                    if isActive && selectedNote == nil {
                        Button("") {
                            if isSearching { searchRefreshNonce += 1 } else { refreshNonce += 1 }
                        }
                        .keyboardShortcut("r", modifiers: .command)
                        .opacity(0)
                        .allowsHitTesting(false)
                    }
                }
                .onChange(of: navigation.scrollToTopNonce) { _, _ in
                    guard isActive && selectedNote == nil else { return }
                    withAnimation(.snappy(duration: 0.28)) {
                        scroll.scrollTo(ScrollTop.id, anchor: .top)
                    }
                }
                .onChange(of: navigation.refreshNonce) { _, _ in
                    guard isActive && selectedNote == nil else { return }
                    if isSearching {
                        searchRefreshNonce += 1
                    } else {
                        refreshNonce += 1
                    }
                }
                .onChange(of: isActive, initial: true) { _, active in
                    if active {
                        shortcuts.backToTopHandler = {
                            withAnimation { scroll.scrollTo(ScrollTop.id, anchor: .top) }
                        }
                    }
                }
            }
        } detail: { note in
            NoteDetailView(
                note: note,
                xsecSource: selectedNoteFromSearch ? "pc_search" : "pc_feed",
                onBack: { selectedNote = nil },
                onLikeChange: { liked, likes in
                    feed.update(note.id) {
                        $0.liked = liked
                        $0.likes = likes
                    }
                    searchModel.results.update(note.id) {
                        $0.liked = liked
                        $0.likes = likes
                    }
                }
            )
        }
        .onChange(of: navigation.exploreSearchSubmitNonce) { _, _ in
            guard auth.contentKey != nil else { return }
            let trimmed = navigation.exploreSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
            Task { await searchModel.search(trimmed, client: auth.client) }
        }
        .task(id: "\(auth.contentKey ?? "")-\(refreshNonce)") {
            guard auth.contentKey != nil else { return }
            let client = auth.client
            await feed.reset { cursor, count in
                try await client.homefeed(category: Channel.recommend.category, cursor: cursor, noteIndex: count)
            }
            #if DEBUG
            let index = UserDefaults.standard.integer(forKey: "openNote")
            if index > 0, index <= feed.items.count { selectedNote = feed.items[index - 1] }
            #endif
        }
        .task(id: "\(navigation.exploreSearchText)-\(searchRefreshNonce)") {
            let trimmed = navigation.exploreSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                await searchModel.search("", client: auth.client)
                return
            }
            try? await Task.sleep(for: .milliseconds(380))
            guard !Task.isCancelled, auth.contentKey != nil else { return }
            let client = auth.client
            async let suggestions: Void = searchModel.loadSuggestions(for: trimmed, client: client)
            await searchModel.search(trimmed, client: client)
            await suggestions
        }
        .task(id: "\(searchModel.scope.rawValue)-\(searchModel.sort.rawValue)-\(searchModel.noteType.rawValue)") {
            guard !searchModel.keyword.isEmpty else { return }
            await searchModel.search(searchModel.keyword, client: auth.client)
        }
        .sheet(item: $selectedUser) { profile in
            UserProfileView(model: profile)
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

    // MARK: - Search Suggestions

    private var searchSuggestionsBar: some View {
        HStack {
            Spacer(minLength: 0)
            ScrollView(.horizontal, showsIndicators: false) {
                GlassContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(searchModel.suggestions.prefix(8), id: \.self) { word in
                            Button {
                                navigation.exploreSearchText = word
                            } label: {
                                Text(word)
                                    .appFont(.caption)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .contentShape(Capsule())
                                    .liquidGlass(Capsule(), interactive: true)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Explore Feed

    @ViewBuilder
    private var exploreFeedSection: some View {
        if feed.items.isEmpty, let error = feed.error {
            ErrorView(message: error) { await feed.retry() }
        }

        LazyVGrid(columns: noteColumns, spacing: 20) {
            ForEach(feed.items.filter { !privacy.shouldHide(note: $0) }) { note in
                NoteCard(
                    note: note,
                    onOpen: {
                        selectedNoteFromSearch = false
                        selectedNote = note
                    },
                    onToggleLike: { like(note, in: feed) }
                )
                .task { await feed.loadMoreIfNeeded(current: note) }
            }
        }

        if feed.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        }
    }

    // MARK: - Inline Search Results

    @ViewBuilder
    private var searchResultsSection: some View {
        HStack(spacing: 14) {
            Spacer(minLength: 0)
            ChipBar(items: SearchScope.allCases, title: \.title, selection: $searchModel.scope)
                .fixedSize(horizontal: true, vertical: false)
            if searchModel.scope == .notes {
                Divider().frame(height: 20)
                ChipBar(items: SearchSort.allCases, title: \.title, selection: $searchModel.sort)
                    .fixedSize(horizontal: true, vertical: false)
                Divider().frame(height: 20)
                ChipBar(items: SearchNoteType.allCases, title: \.title, selection: $searchModel.noteType)
                    .fixedSize(horizontal: true, vertical: false)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)

        switch searchModel.scope {
        case .notes:
            let pager = searchModel.results
            if pager.items.isEmpty, let error = pager.error {
                ErrorView(message: error) { await pager.retry() }
            } else if pager.items.isEmpty, !pager.isLoading, !searchModel.keyword.isEmpty {
                ContentUnavailableView("没有找到“\(searchModel.keyword)”相关的笔记", systemImage: "magnifyingglass")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
            }

            LazyVGrid(columns: noteColumns, spacing: 20) {
                ForEach(pager.items.filter { !privacy.shouldHide(note: $0) }) { note in
                    NoteCard(
                        note: note,
                        onOpen: {
                            selectedNoteFromSearch = true
                            selectedNote = note
                        },
                        onToggleLike: { like(note, in: pager) }
                    )
                    .task { await pager.loadMoreIfNeeded(current: note) }
                }
            }

            if pager.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }

        case .users:
            let pager = searchModel.users
            if pager.items.isEmpty, let error = pager.error {
                ErrorView(message: error) { await pager.retry() }
            } else if pager.items.isEmpty, !pager.isLoading, !searchModel.keyword.isEmpty {
                ContentUnavailableView("没有找到“\(searchModel.keyword)”相关的用户", systemImage: "person.slash")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
            }

            LazyVGrid(columns: userColumns, spacing: 14) {
                ForEach(pager.items) { user in
                    Button {
                        selectedUser = UserProfileModel(
                            author: user.author,
                            relation: user.relation,
                            fallbackToken: nil,
                            xsecSource: "pc_search"
                        )
                    } label: {
                        ExploreUserResultRow(user: user)
                    }
                    .buttonStyle(NoteCardButtonStyle())
                    .task { await pager.loadMoreIfNeeded(current: user) }
                }
            }

            if pager.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
        }
    }

    private func like(_ note: Note, in pager: Pager<Note>) {
        guard auth.isLoggedIn else {
            actionError = "请先在账号页面登录小红书账号"
            return
        }
        let client = auth.client
        Task {
            if let error = await pager.toggleLike(of: note, client: client) {
                actionError = error
            }
        }
    }
}

private struct ExploreUserResultRow: View {
    let user: UserSearchResult

    var body: some View {
        HStack(spacing: 14) {
            AvatarView(author: user.author, size: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(user.author.nickname)
                    .appFont(.headline)
                    .lineLimit(1)
                let details = [user.redID.map { "小红书号：\($0)" },
                               user.fans.map { "粉丝 \($0)" },
                               user.noteCount.map { "笔记 \($0)" }].compactMap { $0 }
                if !details.isEmpty {
                    Text(details.joined(separator: "  ·  "))
                        .appFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if user.relation.isFollowing {
                Text("已关注")
                    .appFont(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.06), in: Capsule())
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.76))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .compositingGroup()
    }
}

/// Scroll anchor for the top of a page.
enum ScrollTop {
    static let id = "top"
}

/// Error message with a retry button.
struct ErrorView: View {
    let message: String
    let retry: () async -> Void

    var body: some View {
        VStack(spacing: 14) {
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("重试") { Task { await retry() } }
                .liquidGlassButton(prominent: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

/// Horizontal row of pill chips (search / inbox filters).
struct ChipBar<Item: Hashable>: View {
    let items: [Item]
    let title: (Item) -> String
    @Binding var selection: Item

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(items, id: \.self) { item in
                        Button {
                            selection = item
                        } label: {
                            Text(title(item))
                                .appFont(.callout)
                                .fontWeight(item == selection ? .semibold : .regular)
                        }
                        .buttonStyle(ChipStyle(isSelected: item == selection))
                    }
                }
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 2)
        }
    }
}

/// Pill-shaped desktop chip using native Liquid Glass with selected & hover states.
struct ChipStyle: ButtonStyle {
    let isSelected: Bool
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.vertical, 6)
            .padding(.horizontal, 14)
            .foregroundStyle(isSelected ? Color.white : (isHovered ? Color.primary : Color.secondary))
            .contentShape(Capsule())
            .liquidGlass(
                Capsule(),
                tint: isSelected ? Color.accentColor : nil,
                interactive: true
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .animation(.easeOut(duration: 0.12), value: isSelected)
            .onHover { isHovered = $0 }
    }
}
