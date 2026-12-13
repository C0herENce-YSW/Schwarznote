//
//  SearchView.swift
//  Schwarznote
//
//  Minimal, immersive search: search bar vertically centered when there are no results yet,
//  gliding smoothly to the top once search results arrive, with floating Liquid Glass
//  scroll-to-top and refresh controls in the bottom-right corner.
//

import AppKit
import SwiftUI

struct SearchView: View {
    let isActive: Bool

    @Environment(AuthModel.self) private var auth
    @Environment(ShortcutCenter.self) private var shortcuts
    @State private var model = SearchModel()
    @State private var text = ""
    @State private var selectedNote: Note?
    @State private var selectedUser: UserProfileModel?
    @State private var actionError: String?
    @State private var refreshNonce = 0
    @FocusState private var searchFieldFocused: Bool

    private let noteColumns = [GridItem(.adaptive(minimum: 195, maximum: 260), spacing: 18)]
    private let userColumns = [GridItem(.adaptive(minimum: 340, maximum: 520), spacing: 16)]

    /// True once results exist for the active keyword; keeps the search bar vertically centered otherwise.
    private var hasSearchResults: Bool {
        !model.keyword.isEmpty && (!model.results.items.isEmpty || !model.users.items.isEmpty)
    }

    private var activePagerIsLoading: Bool {
        model.scope == .notes ? model.results.isLoading : model.users.isLoading
    }

    private var activePagerError: String? {
        model.scope == .notes ? model.results.error : model.users.error
    }

    var body: some View {
        SecondaryPageContainer(item: selectedNote) {
            ScrollViewReader { scroll in
                VStack(spacing: 0) {
                    if !hasSearchResults {
                        Spacer(minLength: 0)
                    }

                    searchHeader
                        .frame(maxWidth: hasSearchResults ? .infinity : 540)
                        .padding(.horizontal, 20)
                        .padding(.vertical, hasSearchResults ? 12 : 0)

                    if hasSearchResults {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 20) {
                                Color.clear
                                    .frame(height: 0)
                                    .id(ScrollTop.id)

                                filters

                                switch model.scope {
                                case .notes: results
                                case .users: userResults
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.bottom, 20)
                            .padding(.top, 4)
                        }
                        .transition(.opacity)
                    } else {
                        centeredStatusHint
                            .frame(height: 52)
                            .padding(.top, 12)
                        Spacer(minLength: 0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.snappy(duration: 0.34, extraBounce: 0), value: hasSearchResults)
                .overlay(alignment: .bottomTrailing) {
                    if hasSearchResults {
                        GlassContainer(spacing: 10) {
                            VStack(spacing: 10) {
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
                                .help("刷新搜索结果 (⌘R)")
                            }
                        }
                        .padding(22)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
                .background {
                    if isActive && selectedNote == nil && !model.keyword.isEmpty {
                        Button("") { refreshNonce += 1 }
                            .keyboardShortcut("r", modifiers: .command)
                            .opacity(0)
                            .allowsHitTesting(false)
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
                xsecSource: "pc_search",
                onBack: { selectedNote = nil },
                onLikeChange: { liked, likes in
                    model.results.update(note.id) {
                        $0.liked = liked
                        $0.likes = likes
                    }
                }
            )
        }
        .task(id: auth.contentKey) {
            guard auth.contentKey != nil else { return }
            #if DEBUG
            if let query = UserDefaults.standard.string(forKey: "searchFor"), text.isEmpty { text = query }
            if let scope = UserDefaults.standard.string(forKey: "searchScope").flatMap(SearchScope.init(rawValue:)) {
                model.scope = scope
            }
            #endif
        }
        // Wait for a brief pause in typing before asking for completions and results.
        .task(id: "\(text)-\(refreshNonce)") {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                await model.search("", client: auth.client)
                return
            }
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, auth.contentKey != nil else { return }
            let client = auth.client
            async let suggestions: Void = model.loadSuggestions(for: trimmed, client: client)
            await model.search(trimmed, client: client)
            await suggestions
        }
        .task(id: "\(model.scope.rawValue)-\(model.sort.rawValue)-\(model.noteType.rawValue)") {
            guard !model.keyword.isEmpty else { return }
            await model.search(model.keyword, client: auth.client)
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

    // MARK: - Search Header

    private var searchHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.body)
                    .foregroundStyle(.secondary)
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .appFont(.body)
                    .focused($searchFieldFocused)
                    .onSubmit {
                        guard auth.contentKey != nil else { return }
                        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        Task { await model.search(trimmed, client: auth.client) }
                    }
                if !text.isEmpty {
                    Button {
                        text = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .liquidGlass(Capsule(), interactive: true)

            if !text.isEmpty && !model.suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    GlassContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            ForEach(model.suggestions.prefix(8), id: \.self) { word in
                                Button {
                                    text = word
                                    searchFieldFocused = false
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
            }
        }
    }

    @ViewBuilder
    private var centeredStatusHint: some View {
        if !model.keyword.isEmpty {
            if activePagerIsLoading {
                ProgressView()
                    .controlSize(.small)
            } else if let error = activePagerError {
                HStack(spacing: 10) {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .appFont(.caption)
                        .foregroundStyle(.secondary)
                    Button("重试") {
                        refreshNonce += 1
                    }
                    .liquidGlassButton()
                    .controlSize(.small)
                }
            } else {
                Text("没有找到“\(model.keyword)”相关的结果")
                    .appFont(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Results

    /// 笔记 / 用户, then for notes the sort and type.
    private var filters: some View {
        HStack(spacing: 14) {
            ChipBar(items: SearchScope.allCases, title: \.title, selection: $model.scope)
                .fixedSize(horizontal: true, vertical: false)
            if model.scope == .notes {
                Divider()
                    .frame(height: 20)
                ChipBar(items: SearchSort.allCases, title: \.title, selection: $model.sort)
                    .fixedSize(horizontal: true, vertical: false)
                Divider()
                    .frame(height: 20)
                ChipBar(items: SearchNoteType.allCases, title: \.title, selection: $model.noteType)
                    .fixedSize(horizontal: true, vertical: false)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var userResults: some View {
        let pager = model.users

        if pager.items.isEmpty, let error = pager.error {
            ErrorView(message: error) { await pager.retry() }
        } else if pager.items.isEmpty, !pager.isLoading {
            ContentUnavailableView("没有找到“\(model.keyword)”相关的用户", systemImage: "person.slash")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
        }

        LazyVGrid(columns: userColumns, spacing: 14) {
            ForEach(pager.items) { user in
                Button {
                    selectedUser = UserProfileModel(author: user.author, relation: user.relation,
                                                    fallbackToken: nil, xsecSource: "pc_search")
                } label: {
                    UserResultRow(user: user)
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

    @ViewBuilder
    private var results: some View {
        let pager = model.results

        if pager.items.isEmpty, let error = pager.error {
            ErrorView(message: error) { await pager.retry() }
        } else if pager.items.isEmpty, !pager.isLoading {
            ContentUnavailableView("没有找到“\(model.keyword)”相关的笔记", systemImage: "magnifyingglass")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
        }

        LazyVGrid(columns: noteColumns, spacing: 20) {
            ForEach(pager.items) { note in
                NoteCard(
                    note: note,
                    onOpen: { selectedNote = note },
                    onToggleLike: { like(note) }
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

    private func like(_ note: Note) {
        guard auth.isLoggedIn else {
            actionError = "请先在“我”页面登录账号"
            return
        }
        let client = auth.client
        Task {
            if let error = await model.results.toggleLike(of: note, client: client) {
                actionError = error
            }
        }
    }
}

/// One account in the 用户 results: avatar, name, 小红书号, fans and notes.
private struct UserResultRow: View {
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
                    .liquidGlass(Capsule())
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .liquidGlass(RoundedRectangle(cornerRadius: 14, style: .continuous), interactive: true)
    }
}
