//
//  MessagesView.swift
//  Schwarznote
//

import AppKit
import SwiftUI

/// One chip on the 消息 page.
enum InboxTab: Hashable {
    case chats
    case foldedChats
    case notifications(NotificationKind)

    var isChatTab: Bool {
        self == .chats || self == .foldedChats
    }

    var title: String {
        switch self {
        case .chats: "私信"
        case .foldedChats: "已折叠的消息"
        case .notifications(let kind): kind.title
        }
    }
}

/// The 消息 page: two-column 私信 split view (with collapsible 已折叠的消息 menu),
/// and notification grids for 评论和@ / 赞和收藏 / 新增关注.
struct MessagesView: View {
    let isActive: Bool

    @Environment(AuthModel.self) private var auth
    @Environment(AppNavigation.self) private var navigation
    @Environment(ShortcutCenter.self) private var shortcuts
    @Environment(PrivacySettings.self) private var privacy
    @State private var tab = InboxTab.chats
    @State private var showingChatMenu = false
    @State private var chats = Pager<Chat>()
    @State private var notifications = Pager<NotificationMessage>()
    @State private var selectedChat: Chat?
    @State private var refreshNonce = 0
    @State private var serverStrangerIDs: Set<String> = []
    @State private var manualFoldedIDs: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "schwarznote.foldedChats") ?? [])
    @State private var manualUnfoldedIDs: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "schwarznote.unfoldedChats") ?? [])

    private var visibleBaseChats: [Chat] {
        chats.items.filter { !privacy.shouldHide(chat: $0) && (!privacy.protectionMode || $0.isOfficial) }
    }

    private func isFolded(_ chat: Chat) -> Bool {
        if manualFoldedIDs.contains(chat.id) { return true }
        if manualUnfoldedIDs.contains(chat.id) { return false }
        return chat.isStranger || serverStrangerIDs.contains(chat.id) || chat.isMute
    }

    private var regularChats: [Chat] {
        visibleBaseChats.filter { !isFolded($0) }
    }

    private var foldedChats: [Chat] {
        visibleBaseChats.filter { isFolded($0) }
    }

    private var foldedUnreadCount: Int {
        foldedChats.reduce(0) { $0 + $1.unreadCount }
    }

    private var displayedChats: [Chat] {
        tab == .foldedChats ? foldedChats : regularChats
    }

    var body: some View {
        if auth.isLoggedIn {
            inbox
        } else {
            LoginRequiredView(feature: "消息")
        }
    }

    private var inbox: some View {
        VStack(spacing: 0) {
            messagesTabBar

            Divider()

            switch tab {
            case .chats, .foldedChats:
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
        .task(id: "\(auth.contentKey ?? "")-\(tab.isChatTab ? "chats" : tab.title)-\(refreshNonce)") {
            guard auth.contentKey != nil else { return }
            let client = auth.client
            switch tab {
            case .chats, .foldedChats:
                await chats.reset { cursor, _ in try await client.chats(cursor: cursor) }
                // Supplement with official Xiaohongshu stranger filter API for any chat missing `is_friend`.
                let ambiguousIDs = chats.items
                    .filter { !$0.isOfficial && $0.isFriend == nil && !$0.id.isEmpty }
                    .map(\.id)
                if !ambiguousIDs.isEmpty {
                    let filtered = await client.filterStrangerUserIDs(ambiguousIDs)
                    serverStrangerIDs.formUnion(filtered)
                }
                #if DEBUG
                let index = UserDefaults.standard.integer(forKey: "openChat")
                if index > 0, index <= chats.items.count { selectedChat = chats.items[index - 1] }
                #endif
                if selectedChat == nil, let first = displayedChats.first {
                    selectedChat = first
                }
            case .notifications(let kind):
                await notifications.reset { cursor, _ in try await client.notifications(kind, cursor: cursor) }
            }
        }
    }

    // MARK: - Top Tab Bar with Collapsible 私信 Menu (私信 / 已折叠的消息)

    private var messagesTabBar: some View {
        let accent = Color(nsColor: .controlAccentColor)
        return HStack(spacing: 0) {
            Spacer(minLength: 0)

            GlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    // Collapsible "私信" menu button containing "全部私信" and "已折叠的消息"
                    Button {
                        if tab.isChatTab {
                            showingChatMenu.toggle()
                        } else {
                            withAnimation(.snappy(duration: 0.2)) {
                                tab = .chats
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(tab == .foldedChats ? "已折叠的消息" : "私信")
                                .appFont(.custom(size: 13, bold: tab.isChatTab))
                            if tab != .foldedChats && !foldedChats.isEmpty {
                                Text("\(foldedChats.count)")
                                    .appFont(.custom(size: 10.5, bold: true))
                                    .monospacedDigit()
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(
                                        Capsule().fill(tab.isChatTab ? Color.white.opacity(0.24) : Color.primary.opacity(0.1))
                                    )
                            }
                            Image(systemName: showingChatMenu ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .opacity(0.8)
                        }
                        .foregroundStyle(tab.isChatTab ? .white : .primary)
                        .padding(.horizontal, 13)
                        .frame(height: 30)
                        .contentShape(Capsule())
                        .liquidGlass(
                            Capsule(),
                            tint: tab.isChatTab ? accent : nil,
                            interactive: true
                        )
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showingChatMenu, arrowEdge: .bottom) {
                        chatCollapsibleMenu
                    }

                    ForEach(NotificationKind.allCases, id: \.self) { kind in
                        let itemTab = InboxTab.notifications(kind)
                        let isSelected = tab == itemTab
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                tab = itemTab
                            }
                        } label: {
                            Text(kind.title)
                                .appFont(.custom(size: 13, bold: isSelected))
                                .foregroundStyle(isSelected ? .white : .primary)
                                .padding(.horizontal, 13)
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

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 70)
        .padding(.bottom, 10)
    }

    private var chatCollapsibleMenu: some View {
        let accent = Color(nsColor: .controlAccentColor)
        return VStack(alignment: .leading, spacing: 4) {
            chatMenuRow(
                icon: "bubble.left.and.bubble.right",
                title: "全部私信",
                count: regularChats.count,
                unread: 0,
                isSelected: tab == .chats,
                accent: accent
            ) {
                tab = .chats
                showingChatMenu = false
                if let selectedChat, isFolded(selectedChat) {
                    self.selectedChat = regularChats.first
                }
            }

            chatMenuRow(
                icon: "tray.and.arrow.down",
                title: "已折叠的消息",
                count: foldedChats.count,
                unread: foldedUnreadCount,
                isSelected: tab == .foldedChats,
                accent: accent
            ) {
                tab = .foldedChats
                showingChatMenu = false
                Task { await auth.client.markStrangerInboxEntered() }
                if let selectedChat, !isFolded(selectedChat) {
                    self.selectedChat = foldedChats.first
                } else if selectedChat == nil {
                    self.selectedChat = foldedChats.first
                }
            }
        }
        .padding(8)
        .frame(width: 210)
    }

    private func chatMenuRow(
        icon: String,
        title: String,
        count: Int,
        unread: Int,
        isSelected: Bool,
        accent: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .medium))
                    .frame(width: 18)
                Text(title)
                    .appFont(.custom(size: 13, bold: isSelected))
                Spacer()
                if unread > 0 {
                    Text(unread > 99 ? "99+" : "\(unread)")
                        .appFont(.custom(size: 10.5, bold: true)).monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.accentColor))
                } else if count > 0 {
                    Text("\(count)")
                        .appFont(.caption2).monospacedDigit()
                        .foregroundStyle(isSelected ? .white.opacity(0.85) : .secondary)
                }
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

    private func setFolded(_ folded: Bool, for chat: Chat) {
        if folded {
            manualFoldedIDs.insert(chat.id)
            manualUnfoldedIDs.remove(chat.id)
        } else {
            manualFoldedIDs.remove(chat.id)
            manualUnfoldedIDs.insert(chat.id)
        }
        UserDefaults.standard.set(Array(manualFoldedIDs), forKey: "schwarznote.foldedChats")
        UserDefaults.standard.set(Array(manualUnfoldedIDs), forKey: "schwarznote.unfoldedChats")
    }

    private var chatsSplitView: some View {
        HStack(spacing: 0) {
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 4) {
                        Color.clear
                            .frame(height: 0)
                            .id(ScrollTop.id)

                        if tab == .foldedChats {
                            HStack(spacing: 6) {
                                Image(systemName: "tray.and.arrow.down")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("陌生人、免打扰及手动折叠的私信")
                                    .appFont(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                        }

                        if chats.items.isEmpty, let error = chats.error {
                            ErrorView(message: error) { await chats.retry() }
                        } else if displayedChats.isEmpty, !chats.isLoading {
                            ContentUnavailableView(
                                tab == .foldedChats ? "暂无已折叠的消息" : "暂时没有私信",
                                systemImage: tab == .foldedChats ? "tray" : "bubble.left.and.bubble.right",
                                description: Text(tab == .foldedChats ? "右键任意私信对话可将其折叠至此" : "")
                            )
                            .padding(.vertical, 48)
                        }

                        ForEach(displayedChats) { chat in
                            Button {
                                selectedChat = chat
                            } label: {
                                ChatRow(chat: chat, isSelected: selectedChat?.id == chat.id)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                if isFolded(chat) {
                                    Button("移出已折叠的消息") {
                                        setFolded(false, for: chat)
                                    }
                                } else {
                                    Button("折叠此消息") {
                                        setFolded(true, for: chat)
                                    }
                                }
                            }
                            .task { await chats.loadMoreIfNeeded(current: chat) }
                        }

                        if chats.isLoading {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                    }
                    .padding(10)
                    .padding(.bottom, 52)
                }
                .trackScrollAtTop { atTop in
                    navigation.isMessagesAtTop = atTop
                }
                // Scroll-to-top + Refresh in the bottom-right corner of the left pane
                .overlay(alignment: .bottomTrailing) {
                    GlassContainer(spacing: 6) {
                        HStack(spacing: 6) {
                            Button {
                                withAnimation(.snappy(duration: 0.28)) {
                                    scroll.scrollTo(ScrollTop.id, anchor: .top)
                                }
                            } label: {
                                Image(systemName: "arrow.up.to.line")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .frame(width: 34, height: 34)
                                    .contentShape(Circle())
                                    .liquidGlass(Circle(), interactive: true)
                            }
                            .buttonStyle(.plain)
                            .help("返回顶部")

                            Button {
                                refreshNonce += 1
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .frame(width: 34, height: 34)
                                    .contentShape(Circle())
                                    .liquidGlass(Circle(), interactive: true)
                            }
                            .buttonStyle(.plain)
                            .help("刷新私信")
                        }
                    }
                    .padding(12)
                }
                .onChange(of: isActive, initial: true) { _, active in
                    if active && tab.isChatTab {
                        shortcuts.backToTopHandler = {
                            withAnimation(.snappy(duration: 0.28)) {
                                scroll.scrollTo(ScrollTop.id, anchor: .top)
                            }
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
                ContentUnavailableView(
                    tab == .foldedChats ? "选择已折叠的对话" : "选择对话",
                    systemImage: "bubble.left.and.bubble.right",
                    description: Text("从左侧列表选择一条私信查看记录")
                )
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
                        ForEach(notifications.items.filter { !privacy.shouldHide(notification: $0) }) { message in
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
            .trackScrollAtTop { atTop in
                navigation.isMessagesAtTop = atTop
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
                        .help("刷新消息")
                    }
                }
                .padding(22)
            }
            .onChange(of: isActive, initial: true) { _, active in
                if active {
                    shortcuts.backToTopHandler = {
                        withAnimation(.snappy(duration: 0.28)) {
                            scroll.scrollTo(ScrollTop.id, anchor: .top)
                        }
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
                        .appFont(.calloutMedium)
                        .lineLimit(1)
                    if chat.isOfficial {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    Spacer(minLength: 4)
                    if let time = chat.time {
                        Text(time, format: .relative(presentation: .named))
                            .appFont(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 6) {
                    Text(chat.lastMessage)
                        .appFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if chat.unreadCount > 0 {
                        Text(chat.unreadCount > 99 ? "99+" : "\(chat.unreadCount)")
                            .appFont(.custom(size: 10.5, bold: true))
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
                .appFont(.custom(size: 10.5, bold: true))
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
