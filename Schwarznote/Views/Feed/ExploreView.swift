//
//  ExploreView.swift
//  Schwarznote
//

import SwiftUI

/// The 发现 page: immersive adaptive card grid driven by the sidebar channel menu.
struct ExploreView: View {
    let isActive: Bool

    @Environment(AuthModel.self) private var auth
    @Environment(AppNavigation.self) private var navigation
    @Environment(ShortcutCenter.self) private var shortcuts
    @State private var feed = Pager<Note>()
    @State private var selectedNote: Note?
    @State private var actionError: String?
    @State private var refreshNonce = 0

    private let columns = [GridItem(.adaptive(minimum: 195, maximum: 260), spacing: 18)]

    var body: some View {
        SecondaryPageContainer(item: selectedNote) {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Color.clear
                            .frame(height: 0)
                            .id(ScrollTop.id)

                        if feed.items.isEmpty, let error = feed.error {
                            ErrorView(message: error) { await feed.retry() }
                        }

                        LazyVGrid(columns: columns, spacing: 20) {
                            ForEach(feed.items) { note in
                                NoteCard(
                                    note: note,
                                    onOpen: { selectedNote = note },
                                    onToggleLike: { like(note) }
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
                    .padding(20)
                }
                .overlay(alignment: .bottomTrailing) {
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
                            .help("刷新发现页 (⌘R)")
                        }
                    }
                    .padding(22)
                }
                .background {
                    if isActive && selectedNote == nil {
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
                onBack: { selectedNote = nil },
                onLikeChange: { liked, likes in
                    feed.update(note.id) {
                        $0.liked = liked
                        $0.likes = likes
                    }
                }
            )
        }
        .onChange(of: navigation.exploreChannel) { _, _ in
            if selectedNote != nil {
                selectedNote = nil
            }
        }
        .task(id: "\(auth.contentKey ?? "")-\(navigation.exploreChannel.category)-\(refreshNonce)") {
            guard auth.contentKey != nil else { return }
            let client = auth.client
            let category = navigation.exploreChannel.category
            await feed.reset { cursor, count in
                try await client.homefeed(category: category, cursor: cursor, noteIndex: count)
            }
            #if DEBUG
            // Launch argument for testing, e.g. `-openNote 3`.
            let index = UserDefaults.standard.integer(forKey: "openNote")
            if index > 0, index <= feed.items.count { selectedNote = feed.items[index - 1] }
            #endif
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

    private func like(_ note: Note) {
        guard auth.isLoggedIn else {
            actionError = "请先在“我”页面登录账号"
            return
        }
        let client = auth.client
        Task {
            if let error = await feed.toggleLike(of: note, client: client) {
                actionError = error
            }
        }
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

/// Horizontal row of pill chips (推荐, 穿搭, 美食 … or inbox / search filters).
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
                                .font(.callout)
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
