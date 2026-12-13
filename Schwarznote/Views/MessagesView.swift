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
    @Environment(AppNavigation.self) private var navigation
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
        .onChange(of: navigation.refreshNonce) { _, _ in
            guard isActive else { return }
            refreshNonce += 1
        }
        .onChange(of: navigation.scrollToTopNonce) { _, _ in
            guard isActive else { return }
            shortcuts.backToTopHandler?()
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

    private let notificationColumns = [GridItem(.adaptive(minimum: 205, maximum: 265), spacing: 18)]

    private func notificationsList(kind: NotificationKind) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Color.clear
                        .frame(height: 0)
                        .id(ScrollTop.id)

                    if notifications.items.isEmpty, let error = notifications.error {
                        ErrorView(message: error) { await notifications.retry() }
                    } else if notifications.items.isEmpty, !notifications.isLoading {
                        ContentUnavailableView("暂时没有\(kind.title)", systemImage: "bell.slash")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 64)
                    }

                    LazyVGrid(columns: notificationColumns, spacing: 20) {
                        ForEach(notifications.items) { message in
                            NotificationCard(message: message, kind: kind)
                                .task { await notifications.loadMoreIfNeeded(current: message) }
                        }
                    }

                    if notifications.isLoading {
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
                        .help("刷新消息")
                    }
                }
                .padding(22)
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

/// Explore-style vertical Liquid Glass card for 评论和@ / 赞和收藏 / 新增关注 notifications.
struct NotificationCard: View {
    let message: NotificationMessage
    let kind: NotificationKind

    @State private var isHovered = false

    private var badgeIcon: String {
        switch kind {
        case .mentions: "bubble.left.fill"
        case .likes: message.title.contains("收藏") ? "star.fill" : "heart.fill"
        case .connections: "person.badge.plus.fill"
        }
    }

    private var badgeTint: Color {
        switch kind {
        case .mentions: Color(nsColor: .controlAccentColor)
        case .likes: Color.accentColor
        case .connections: .teal
        }
    }

    private var hue: Double {
        Double(message.id.unicodeScalars.reduce(0) { $0 &+ Int($1.value) } % 360) / 360
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if kind == .connections {
                connectionHeader
            } else {
                noteCoverHeader
            }

            VStack(alignment: .leading, spacing: 8) {
                if let content = message.content, !content.isEmpty {
                    RichNoteText(rawText: content, emojiSize: 15, onOpenLink: { _ in })
                        .appFont(.callout)
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(message.title.isEmpty ? kind.title : message.title)
                        .appFont(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 6) {
                    if let user = message.user {
                        AvatarView(author: user, size: 20)
                        Text(user.nickname)
                            .appFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if let time = message.time {
                        Text(time, format: .relative(presentation: .named))
                            .appFont(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.76))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(isHovered ? 0.2 : 0.08), lineWidth: 1)
        )
        .compositingGroup()
        .onHover { isHovered = $0 }
    }

    private var noteCoverHeader: some View {
        Color.clear
            .aspectRatio(4.0 / 3.0, contentMode: .fit)
            .overlay {
                if let url = message.imageURL {
                    CachedAsyncImage(url: url, maxPixelSize: 480, contentMode: .fill) {
                        fallbackGradient
                    }
                    .clipped()
                } else {
                    fallbackGradient
                        .overlay {
                            Image(systemName: badgeIcon)
                                .font(.title)
                                .foregroundStyle(.white.opacity(0.65))
                        }
                }
            }
            .clipped()
            .overlay(alignment: .topLeading) {
                actionBadge
                    .padding(10)
            }
    }

    private var connectionHeader: some View {
        Color.clear
            .aspectRatio(4.0 / 3.0, contentMode: .fit)
            .overlay {
                LinearGradient(
                    colors: [
                        Color(hue: hue, saturation: 0.28, brightness: 0.90).opacity(0.65),
                        Color(hue: (hue + 0.08).truncatingRemainder(dividingBy: 1), saturation: 0.35, brightness: 0.78).opacity(0.65),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay {
                    if let user = message.user {
                        AvatarView(author: user, size: 68)
                            .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
                    } else {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
            .clipped()
            .overlay(alignment: .topLeading) {
                actionBadge
                    .padding(10)
            }
    }

    private var actionBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: badgeIcon)
                .font(.caption2.bold())
            Text(message.title.isEmpty ? kind.title : message.title)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(badgeTint.opacity(0.85), in: Capsule())
    }

    private var fallbackGradient: some View {
        LinearGradient(
            colors: [
                Color(hue: hue, saturation: 0.35, brightness: 0.85),
                Color(hue: hue, saturation: 0.55, brightness: 0.62),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
