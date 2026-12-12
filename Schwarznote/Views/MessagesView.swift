//
//  MessagesView.swift
//  Schwarznote
//

import AppKit
import SwiftUI

/// One chip on the 消息 page.
enum InboxTab: Hashable {
    case chats
    case notifications(NotificationKind)

    static let all: [InboxTab] = [.chats] + NotificationKind.allCases.map { .notifications($0) }

    var title: String {
        switch self {
        case .chats: "私信"
        case .notifications(let kind): kind.title
        }
    }
}

/// The 消息 page: two-column 私信 split view, and notification lists for 评论和@ / 赞和收藏 / 新增关注.
struct MessagesView: View {
    let isActive: Bool

    @Environment(AuthModel.self) private var auth
    @Environment(ShortcutCenter.self) private var shortcuts
    @State private var tab = InboxTab.chats
    @State private var chats = Pager<Chat>()
    @State private var notifications = Pager<NotificationMessage>()
    @State private var selectedChat: Chat?
    @State private var refreshNonce = 0

    var body: some View {
        if auth.isLoggedIn {
            inbox
        } else {
            LoginRequiredView(feature: "消息")
        }
    }

    private var inbox: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ChipBar(items: InboxTab.all, title: \.title, selection: $tab)
                Spacer()
                Button {
                    refreshNonce += 1
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .liquidGlassButton()
                .controlSize(.small)
                .help("刷新消息")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)

            Divider()

            switch tab {
            case .chats:
                chatsSplitView
            case .notifications(let kind):
                notificationsList(kind: kind)
            }
        }
        .task(id: "\(auth.contentKey ?? "")-\(tab.title)-\(refreshNonce)") {
            guard auth.contentKey != nil else { return }
            let client = auth.client
            switch tab {
            case .chats:
                await chats.reset { cursor, _ in try await client.chats(cursor: cursor) }
                #if DEBUG
                let index = UserDefaults.standard.integer(forKey: "openChat")
                if index > 0, index <= chats.items.count { selectedChat = chats.items[index - 1] }
                #endif
                if selectedChat == nil, let first = chats.items.first {
                    selectedChat = first
                }
            case .notifications(let kind):
                await notifications.reset { cursor, _ in try await client.notifications(kind, cursor: cursor) }
            }
        }
    }

    private var chatsSplitView: some View {
        HStack(spacing: 0) {
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 4) {
                        Color.clear
                            .frame(height: 0)
                            .id(ScrollTop.id)

                        if chats.items.isEmpty, let error = chats.error {
                            ErrorView(message: error) { await chats.retry() }
                        } else if chats.items.isEmpty, !chats.isLoading {
                            ContentUnavailableView("暂时没有私信", systemImage: "bubble.left.and.bubble.right")
                                .padding(.vertical, 48)
                        }

                        ForEach(chats.items) { chat in
                            Button {
                                selectedChat = chat
                            } label: {
                                ChatRow(chat: chat, isSelected: selectedChat?.id == chat.id)
                            }
                            .buttonStyle(.plain)
                            .task { await chats.loadMoreIfNeeded(current: chat) }
                        }

                        if chats.isLoading {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                    }
                    .padding(10)
                }
                .onChange(of: isActive, initial: true) { _, active in
                    if active && tab == .chats {
                        shortcuts.backToTopHandler = {
                            withAnimation { scroll.scrollTo(ScrollTop.id, anchor: .top) }
                        }
                    }
                }
            }
            .frame(width: 310)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))

            Divider()

            if let selectedChat {
                ChatView(chat: selectedChat)
                    .id(selectedChat.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView("选择对话", systemImage: "bubble.left.and.bubble.right",
                                       description: Text("从左侧列表选择一条私信查看记录"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func notificationsList(kind: NotificationKind) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    Color.clear
                        .frame(height: 0)
                        .id(ScrollTop.id)

                    if notifications.items.isEmpty, let error = notifications.error {
                        ErrorView(message: error) { await notifications.retry() }
                    } else if notifications.items.isEmpty, !notifications.isLoading {
                        ContentUnavailableView("暂时没有\(kind.title)", systemImage: "bell.slash")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 48)
                    }

                    ForEach(notifications.items) { message in
                        NotificationRow(message: message)
                            .task { await notifications.loadMoreIfNeeded(current: message) }
                    }

                    if notifications.isLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                    }
                }
                .frame(maxWidth: 780)
                .frame(maxWidth: .infinity)
                .padding(20)
            }
            .onChange(of: isActive, initial: true) { _, active in
                if active {
                    shortcuts.backToTopHandler = {
                        withAnimation { scroll.scrollTo(ScrollTop.id, anchor: .top) }
                    }
                }
            }
        }
    }
}

struct ChatRow: View {
    let chat: Chat
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(author: chat.user, size: 42)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(chat.user.nickname)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    if chat.isOfficial {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    Spacer(minLength: 4)
                    if let time = chat.time {
                        Text(time, format: .relative(presentation: .named))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 6) {
                    Text(chat.lastMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if chat.unreadCount > 0 {
                        Text(chat.unreadCount > 99 ? "99+" : "\(chat.unreadCount)")
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(.red))
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .modifier(ChatRowGlass(isSelected: isSelected))
    }
}

private struct ChatRowGlass: ViewModifier {
    let isSelected: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isSelected {
            content.liquidGlass(
                RoundedRectangle(cornerRadius: 12, style: .continuous),
                tint: Color.accentColor.opacity(0.26),
                interactive: true
            )
        } else {
            content
        }
    }
}

struct NotificationRow: View {
    let message: NotificationMessage

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            if let user = message.user {
                AvatarView(author: user, size: 44)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(message.user?.nickname ?? "")
                        .font(.callout.weight(.semibold))
                    Text(message.title)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if let content = message.content, !content.isEmpty {
                    Text(content)
                        .font(.callout)
                        .lineLimit(3)
                        .textSelection(.enabled)
                }
                if let time = message.time {
                    Text(time, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let url = message.imageURL {
                AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Color.secondary.opacity(0.15) }
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(14)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .liquidGlass(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
