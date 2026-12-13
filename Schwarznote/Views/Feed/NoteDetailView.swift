//
//  NoteDetailView.swift
//  Schwarznote
//

import AppKit
import SwiftUI

/// Desktop note detail secondary page: media viewer on the left; back button, author,
/// full text, interactive actions, comment composer, and comments on the right.
struct NoteDetailView: View {
    @Environment(AuthModel.self) private var auth
    @Environment(ShortcutCenter.self) private var shortcuts
    @Environment(NoteLayoutSettings.self) private var layout
    @Environment(AppearanceSettings.self) private var appearance
    @Environment(PrivacySettings.self) private var privacy
    @Environment(\.dismiss) private var dismiss
    @State private var model: NoteDetailModel
    @State private var draft = ""
    @State private var replyTarget: Comment?
    @State private var authorProfile: UserProfileModel?
    @State private var topicQuery: TopicSearchQuery?
    @State private var mediaIndex = 0
    @State private var showsMediaFullScreen = false
    @State private var showingSharePopover = false
    @State private var sharingComment: Comment?
    @State private var showingEmojiPicker = false
    @State private var showingMentionPicker = false
    @State private var mentionedUsers: [Author] = []
    @State private var copiedFeedback = false
    @State private var didScrollToHighlighted = false
    @FocusState private var composerFocused: Bool
    private let focusComposerOnOpen: Bool
    private let highlightedCommentID: String?
    private let highlightedCommentHint: String?
    private let onBack: (() -> Void)?

    /// `xsecSource` says where the note was opened: "pc_feed" for the feed, "pc_user" for a profile.
    init(
        note: Note,
        xsecSource: String = "pc_feed",
        highlightedCommentID: String? = nil,
        highlightedCommentHint: String? = nil,
        onBack: (() -> Void)? = nil,
        onLikeChange: ((Bool, String) -> Void)? = nil
    ) {
        let detailModel = NoteDetailModel(
            note: note,
            xsecSource: xsecSource,
            topCommentID: highlightedCommentID ?? ""
        )
        detailModel.onLikeChange = onLikeChange
        _model = State(initialValue: detailModel)
        focusComposerOnOpen = false
        self.highlightedCommentID = highlightedCommentID
        self.highlightedCommentHint = highlightedCommentHint
        self.onBack = onBack
    }

    /// Opens a note another screen already loaded, e.g. from the 评论 shortcut in the 私信 viewer.
    init(model: NoteDetailModel, focusComposer: Bool, onBack: (() -> Void)? = nil) {
        _model = State(initialValue: model)
        focusComposerOnOpen = focusComposer
        self.highlightedCommentID = model.topCommentID.isEmpty ? nil : model.topCommentID
        self.highlightedCommentHint = nil
        self.onBack = onBack
    }

    private func goBack() {
        if let onBack {
            onBack()
        } else {
            dismiss()
        }
    }

    private var note: Note { model.note }
    private var author: Author { model.detail?.author ?? note.author }
    private var showsFollow: Bool { model.detail != nil && author.id != auth.currentUser?.userId }

    /// Until the detail loads, show the feed card's cover.
    private var media: [MediaItem] {
        model.detail?.media ?? [MediaItem(id: 0, kind: .image, imageURL: note.coverURL, videoURL: nil,
                                          aspectRatio: note.coverAspectRatio)]
    }

    private let splitCoordinateSpace = "NoteDetailSplitSpace"

    var body: some View {
        @Bindable var layout = layout

        GeometryReader { geo in
            if layout.mode == .horizontal {
                let dividerWidth: CGFloat = 12
                let available = max(geo.size.width - dividerWidth, 1)
                let mediaWidth = available * layout.horizontalMediaRatio

                HStack(spacing: 0) {
                    MediaViewer(
                        media: media,
                        index: $mediaIndex,
                        fullScreenRequest: $showsMediaFullScreen,
                        canSaveMedia: model.detail?.canSaveMedia ?? true,
                        suggestedTitle: model.detail?.title.isEmpty == false ? model.detail!.title : note.title
                    )
                    .frame(width: mediaWidth, height: geo.size.height)

                    SplitDragDivider(
                        axis: .horizontal,
                        ratio: $layout.horizontalMediaRatio,
                        totalLength: available,
                        range: NoteLayoutSettings.horizontalRange,
                        coordinateSpaceName: splitCoordinateSpace
                    )

                    textPanel
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                let dividerHeight: CGFloat = 12
                let available = max(geo.size.height - dividerHeight, 1)
                let mediaHeight = available * layout.verticalMediaRatio

                VStack(spacing: 0) {
                    MediaViewer(
                        media: media,
                        index: $mediaIndex,
                        fullScreenRequest: $showsMediaFullScreen,
                        canSaveMedia: model.detail?.canSaveMedia ?? true,
                        suggestedTitle: model.detail?.title.isEmpty == false ? model.detail!.title : note.title
                    )
                    .frame(width: geo.size.width, height: mediaHeight)

                    SplitDragDivider(
                        axis: .vertical,
                        ratio: $layout.verticalMediaRatio,
                        totalLength: available,
                        range: NoteLayoutSettings.verticalRange,
                        coordinateSpaceName: splitCoordinateSpace
                    )

                    textPanel
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .coordinateSpace(name: splitCoordinateSpace)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            // Keyboard left/right for multi-photo slides when not typing in comments.
            if !composerFocused && media.count > 1 {
                Group {
                    Button("") {
                        if mediaIndex > 0 { withAnimation { mediaIndex -= 1 } }
                    }
                    .keyboardShortcut(.leftArrow, modifiers: [])

                    Button("") {
                        if mediaIndex < media.count - 1 { withAnimation { mediaIndex += 1 } }
                    }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                }
                .opacity(0)
                .allowsHitTesting(false)
            }
        }
        .task { await model.load(client: auth.client) }
        .task {
            guard focusComposerOnOpen else { return }
            try? await Task.sleep(for: .milliseconds(250))
            composerFocused = true
        }
        #if DEBUG
        .task(id: model.detail == nil) {
            if model.detail != nil, UserDefaults.standard.bool(forKey: "openProfile"), authorProfile == nil {
                authorProfile = model.makeAuthorProfile()
            }
        }
        #endif
        .sheet(item: $authorProfile) { profile in
            UserProfileView(model: profile)
        }
        .sheet(item: $topicQuery) { query in
            TopicSearchSheet(query: query)
        }
        .onAppear { shortcuts.handler = handleShortcut }
        .onDisappear {
            shortcuts.handler = nil
            VoiceAudioPlayer.shared.stop()
        }
        .alert("操作失败", isPresented: Binding(
            get: { model.actionError != nil },
            set: { if !$0 { model.actionError = nil } }
        )) {
            Button("好") {}
        } message: {
            Text(model.actionError ?? "")
        }
    }

    // MARK: - Text & Comments Panel

    private var textPanel: some View {
        VStack(spacing: 0) {
            topBar
            Divider()

            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        noteBody
                        Divider()
                        interactionSection
                        Divider()
                        commentListItems
                    }
                    .padding(20)
                }
                .onChange(of: model.comments.items.count) { _, _ in
                    scrollToHighlightedCommentIfNeeded(using: scroll)
                }
                .task(id: model.comments.items.first?.id) {
                    scrollToHighlightedCommentIfNeeded(using: scroll)
                }
            }
            .overlay {
                if showingSharePopover || sharingComment != nil {
                    ZStack(alignment: .center) {
                        Color.black.opacity(0.18)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    showingSharePopover = false
                                    sharingComment = nil
                                }
                            }

                        if let comment = sharingComment {
                            let url = commentShareURL(for: comment)
                            ShareNotePopover(
                                noteURL: url,
                                sharedComment: (authorName: comment.author.nickname, content: comment.content),
                                onCopyLink: {
                                    copyToClipboard("分享 @\(comment.author.nickname) 的评论：「\(comment.content)」\n\(url.absoluteString)")
                                },
                                onDismiss: {
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        sharingComment = nil
                                    }
                                }
                            )
                            .padding(.horizontal, 20)
                            .transition(.scale(scale: 0.96).combined(with: .opacity))
                        } else {
                            ShareNotePopover(
                                noteURL: shareURL,
                                onCopyLink: {
                                    copyToClipboard(shareURL.absoluteString)
                                },
                                onDismiss: {
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        showingSharePopover = false
                                    }
                                }
                            )
                            .padding(.horizontal, 20)
                            .transition(.scale(scale: 0.96).combined(with: .opacity))
                        }
                    }
                }
            }
            .animation(.easeOut(duration: 0.16), value: showingSharePopover || sharingComment != nil)
        }
        .background(appearance.backgroundColor)
    }

    // MARK: - Top bar

    private var topBar: some View {
        GlassContainer(spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    goBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                        .liquidGlass(Circle(), interactive: true)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .help("返回 (Esc)")

                Button {
                    authorProfile = model.makeAuthorProfile()
                } label: {
                    HStack(spacing: 10) {
                        AvatarView(author: author, size: 36)
                        Text(author.nickname)
                            .appFont(.headline)
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                if showsFollow, let detail = model.detail {
                    FollowButton(relation: detail.relation, nickname: author.nickname) { following in
                        requireLogin { await model.setFollowing(following, client: auth.client) }
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    // MARK: - Note body

    private var noteBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            let titleText = model.detail?.title.isEmpty == false ? model.detail!.title : note.title
            if !titleText.isEmpty {
                RichNoteText(rawText: titleText, emojiSize: 20, onOpenLink: openLink)
                    .appFont(.title3Bold)
            }

            if let detail = model.detail {
                if let audioInfo = detail.audioInfo {
                    CommentAudioView(id: "note-\(note.id)", audio: audioInfo)
                }
                if !detail.rawText.isEmpty || !detail.tags.isEmpty {
                    RichNoteText(
                        rawText: detail.rawText,
                        tags: detail.tags,
                        mentions: detail.mentions,
                        onOpenLink: openLink
                    )
                    .appFont(.body)
                    .lineSpacing(4)
                }
                let meta = [detail.time?.formatted(date: .abbreviated, time: .omitted), detail.ipLocation]
                    .compactMap { $0 }.joined(separator: " · ")
                if !meta.isEmpty {
                    Text(meta)
                        .appFont(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if let error = model.loadError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .appFont(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Comments (flattened directly into the outer LazyVStack for 120Hz scrolling)

    @ViewBuilder
    private var commentListItems: some View {
        let comments = model.comments
        let visibleComments = comments.items.filter { !privacy.shouldHide(comment: $0) }

        if let count = model.detail?.commentCount {
            Text("共 \(count) 条评论")
                .appFont(.subheadline)
                .foregroundStyle(.secondary)
        }

        if comments.items.isEmpty, let error = comments.error {
            HStack(spacing: 12) {
                Label(error, systemImage: "exclamationmark.triangle")
                    .appFont(.callout)
                    .foregroundStyle(.secondary)
                Button("重试") { Task { await comments.retry() } }
                    .liquidGlassButton()
                    .controlSize(.small)
            }
        } else if visibleComments.isEmpty, !comments.isLoading {
            Text("还没有评论")
                .appFont(.callout)
                .foregroundStyle(.secondary)
                .padding(.vertical, 8)
        }

        ForEach(visibleComments) { comment in
            commentRow(comment)
                .id("comment-\(comment.id)")
                .task { await comments.loadMoreIfNeeded(current: comment) }

            let visibleReplies = comment.replies.filter { !privacy.shouldHide(comment: $0) }
            ForEach(visibleReplies) { reply in
                commentRow(reply)
                    .id("comment-\(reply.id)")
                    .padding(.leading, 38)
            }

            if comment.hasMoreReplies {
                Button("展开更多回复") {
                    Task { await model.loadMoreReplies(for: comment, client: auth.client) }
                }
                .buttonStyle(.link)
                .appFont(.caption)
                .padding(.leading, 38)
            }
        }

        if comments.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
    }

    private var resolvedHighlightedCommentID: String? {
        if let targetID = highlightedCommentID, !targetID.isEmpty {
            for comment in model.comments.items {
                if comment.id == targetID { return comment.id }
                if let reply = comment.replies.first(where: { $0.id == targetID }) {
                    return reply.id
                }
            }
        }
        if let hint = highlightedCommentHint?.trimmingCharacters(in: .whitespacesAndNewlines), !hint.isEmpty {
            for comment in model.comments.items {
                if comment.content.trimmingCharacters(in: .whitespacesAndNewlines) == hint {
                    return comment.id
                }
                if let reply = comment.replies.first(where: {
                    $0.content.trimmingCharacters(in: .whitespacesAndNewlines) == hint
                }) {
                    return reply.id
                }
            }
        }
        return nil
    }

    private func isHighlightedComment(_ comment: Comment) -> Bool {
        if let targetID = highlightedCommentID, !targetID.isEmpty, comment.id == targetID {
            return true
        }
        if let resolved = resolvedHighlightedCommentID, comment.id == resolved {
            return true
        }
        return false
    }

    private func scrollToHighlightedCommentIfNeeded(using scroll: ScrollViewProxy) {
        guard !didScrollToHighlighted, let targetID = resolvedHighlightedCommentID else { return }
        didScrollToHighlighted = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            withAnimation(.easeInOut(duration: 0.32)) {
                scroll.scrollTo("comment-\(targetID)", anchor: .center)
            }
        }
    }

    private func commentRow(_ comment: Comment) -> some View {
        CommentRow(
            comment: comment,
            isHighlighted: isHighlightedComment(comment),
            onOpenAuthor: { openUser(comment.author) },
            onOpenLink: openLink,
            onReply: {
                replyTarget = comment
                composerFocused = true
            },
            onLike: {
                requireLogin { await model.toggleLike(of: comment, client: auth.client) }
            },
            onShare: {
                withAnimation(.easeOut(duration: 0.16)) {
                    showingSharePopover = false
                    sharingComment = comment
                }
            }
        )
    }

    private func commentShareURL(for comment: Comment) -> URL {
        var components = URLComponents(string: shareURL.absoluteString)
        var items = components?.queryItems ?? []
        items.append(URLQueryItem(name: "comment_id", value: comment.id))
        components?.queryItems = items
        return components?.url ?? shareURL
    }

    private func openLink(_ link: NoteLink) {
        switch link {
        case .topic(let name):
            topicQuery = TopicSearchQuery(keyword: name, scope: .notes)
        case .mention(let user):
            openUser(user)
        }
    }

    private func openUser(_ user: Author) {
        if !user.id.isEmpty {
            if user.id == author.id {
                authorProfile = model.makeAuthorProfile()
            } else {
                authorProfile = UserProfileModel(
                    author: user,
                    relation: .none,
                    fallbackToken: note.xsecToken,
                    xsecSource: "pc_note"
                )
            }
        } else if !user.nickname.isEmpty {
            topicQuery = TopicSearchQuery(keyword: user.nickname, scope: .users)
        }
    }

    // MARK: - Actions & composer (single compact row above comments)

    private var interactionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let replyTarget {
                HStack {
                    Text("回复 \(replyTarget.author.nickname)")
                        .appFont(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        self.replyTarget = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            GlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    // Comment input pill with inline @mention, Xiaohongshu emoji picker & send button
                    HStack(spacing: 6) {
                        TextField(replyTarget.map { "回复 \($0.author.nickname)…" } ?? "说点什么…", text: $draft)
                            .textFieldStyle(.plain)
                            .focused($composerFocused)
                            .onChange(of: draft) { oldValue, newValue in
                                if newValue.count == oldValue.count + 1, newValue.hasSuffix("@") {
                                    showingMentionPicker = true
                                }
                            }
                            .onSubmit(send)

                        Button {
                            showingEmojiPicker = false
                            showingMentionPicker.toggle()
                        } label: {
                            Image(systemName: "at")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(showingMentionPicker ? Color(nsColor: .controlAccentColor) : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help("@提及用户")
                        .popover(isPresented: $showingMentionPicker, arrowEdge: .top) {
                            MentionUserPicker(suggested: suggestedMentionUsers) { user in
                                insertMention(user)
                            }
                        }

                        Button {
                            showingMentionPicker = false
                            showingEmojiPicker.toggle()
                        } label: {
                            Image(systemName: "face.smiling")
                                .font(.system(size: 16))
                                .foregroundStyle(showingEmojiPicker ? Color(nsColor: .controlAccentColor) : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help("插入小红书表情")
                        .popover(isPresented: $showingEmojiPicker, arrowEdge: .top) {
                            XHSEmojiPicker { token in
                                draft += token
                                composerFocused = true
                            }
                        }

                        if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button(action: send) {
                                Image(systemName: "arrow.up.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundStyle(Color(nsColor: .controlAccentColor))
                            }
                            .buttonStyle(.plain)
                            .help("发送评论")
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .frame(maxWidth: .infinity)
                    .liquidGlass(Capsule(), interactive: true)

                    if let detail = model.detail {
                        Button {
                            requireLogin { await model.toggleLike(client: auth.client) }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: detail.liked ? "heart.fill" : "heart")
                                    .font(.system(size: 16, weight: .medium))
                                Text(detail.likes)
                                    .appFont(.callout).monospacedDigit()
                                    .lineLimit(1)
                            }
                            .foregroundStyle(detail.liked ? Color.accentColor : .primary)
                            .padding(.horizontal, 13)
                            .frame(height: 38)
                            .contentShape(Capsule())
                            .liquidGlass(
                                Capsule(),
                                tint: detail.liked ? Color.accentColor.opacity(0.22) : nil,
                                interactive: true
                            )
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .help(shortcutHelp("点赞", for: .like))

                        Button {
                            requireLogin { await model.toggleCollect(client: auth.client) }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: detail.collected ? "star.fill" : "star")
                                    .font(.system(size: 16, weight: .medium))
                                Text(detail.collects)
                                    .appFont(.callout).monospacedDigit()
                                    .lineLimit(1)
                            }
                            .foregroundStyle(detail.collected ? Color.accentColor : .primary)
                            .padding(.horizontal, 13)
                            .frame(height: 38)
                            .contentShape(Capsule())
                            .liquidGlass(
                                Capsule(),
                                tint: detail.collected ? Color.accentColor.opacity(0.22) : nil,
                                interactive: true
                            )
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .help(shortcutHelp("收藏", for: .collect))

                        Button {
                            withAnimation(.easeOut(duration: 0.16)) {
                                showingSharePopover.toggle()
                            }
                        } label: {
                            Image(systemName: copiedFeedback ? "checkmark" : "arrowshape.turn.up.right")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(copiedFeedback ? Color.green : .primary)
                                .frame(width: 38, height: 38)
                                .contentShape(Circle())
                                .liquidGlass(
                                    Circle(),
                                    tint: copiedFeedback ? Color.green.opacity(0.22) : nil,
                                    interactive: true
                                )
                        }
                        .buttonStyle(.plain)
                        .help("分享笔记")
                    }
                }
            }
        }
    }

    private var shareURL: URL {
        var components = URLComponents(string: "\(auth.region.webOrigin)/explore/\(note.id)")!
        if let token = note.xsecToken, !token.isEmpty {
            components.queryItems = [
                URLQueryItem(name: "xsec_token", value: token),
                URLQueryItem(name: "xsec_source", value: model.xsecSource),
            ]
        }
        return components.url ?? URL(string: "\(auth.region.webOrigin)/explore/\(note.id)")!
    }

    private func copyToClipboard(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        withAnimation { copiedFeedback = true }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation { copiedFeedback = false }
        }
    }

    private func shortcutHelp(_ title: String, for action: ShortcutAction) -> String {
        if let key = shortcuts.bindings[action] {
            return "\(title) (\(key.name))"
        }
        return title
    }

    private func handleShortcut(_ action: ShortcutAction) {
        guard !composerFocused else { return }
        switch action {
        case .like: requireLogin { await model.toggleLike(client: auth.client) }
        case .collect: requireLogin { await model.toggleCollect(client: auth.client) }
        case .comment:
            replyTarget = nil
            composerFocused = true
        case .backToTop: break
        }
    }

    private func requireLogin(_ action: @escaping () async -> Void) {
        guard auth.isLoggedIn else {
            model.actionError = "请先在“我”页面登录账号"
            return
        }
        Task { await action() }
    }

    private var suggestedMentionUsers: [Author] {
        var result: [Author] = []
        var seen: Set<String> = []
        func append(_ user: Author) {
            guard !user.id.isEmpty, !user.nickname.isEmpty, seen.insert(user.id).inserted else { return }
            result.append(user)
        }
        append(author)
        for comment in model.comments.items.prefix(15) {
            append(comment.author)
            for reply in comment.replies.prefix(5) {
                append(reply.author)
            }
        }
        return result
    }

    private func insertMention(_ user: Author) {
        if !mentionedUsers.contains(where: { $0.id == user.id }) {
            mentionedUsers.append(user)
        }
        if draft.hasSuffix("@") {
            draft += "\(user.nickname) "
        } else {
            let needsSpace = !draft.isEmpty && !draft.hasSuffix(" ")
            draft += "\(needsSpace ? " " : "")@\(user.nickname) "
        }
        showingMentionPicker = false
        composerFocused = true
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        showingEmojiPicker = false
        showingMentionPicker = false
        let target = replyTarget
        let activeMentions = mentionedUsers.filter { text.contains("@\($0.nickname)") }
        requireLogin {
            if await model.post(text, replyingTo: target, atUsers: activeMentions, client: auth.client) {
                draft = ""
                replyTarget = nil
                mentionedUsers = []
                composerFocused = false
            }
        }
    }
}

/// Popover picker for @mentioning users in comments: shows recent contacts, note participants,
/// and live Xiaohongshu user search.
private struct MentionUserPicker: View {
    let suggested: [Author]
    let onSelect: (Author) -> Void

    @Environment(AuthModel.self) private var auth
    @State private var query = ""
    @State private var friends: [Author] = []
    @State private var searchResults: [Author] = []
    @State private var isSearching = false

    private var displayedUsers: [Author] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return searchResults
        }
        var combined: [Author] = []
        var seen: Set<String> = []
        for user in suggested + friends {
            if !user.id.isEmpty, seen.insert(user.id).inserted {
                combined.append(user)
            }
        }
        return combined
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("搜索要 @ 的用户…", text: $query)
                    .textFieldStyle(.plain)
                    .appFont(.callout)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .liquidGlass(Capsule(), interactive: true)
            .padding(10)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if isSearching {
                        ProgressView()
                            .controlSize(.small)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                    } else if displayedUsers.isEmpty {
                        Text(query.isEmpty ? "输入昵称搜索要 @ 的用户" : "未找到匹配的用户")
                            .appFont(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                    } else {
                        ForEach(displayedUsers.prefix(20), id: \.id) { user in
                            Button {
                                onSelect(user)
                            } label: {
                                HStack(spacing: 10) {
                                    AvatarView(author: user, size: 28)
                                    Text(user.nickname)
                                        .appFont(.callout)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .contentShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(6)
            }
        }
        .frame(width: 280, height: 260)
        .task {
            guard auth.isLoggedIn, friends.isEmpty else { return }
            if let page = try? await auth.client.chats(cursor: "") {
                friends = page.items.filter { !$0.isOfficial }.map(\.user)
            }
        }
        .task(id: query) {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                searchResults = []
                isSearching = false
                return
            }
            isSearching = true
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            defer { isSearching = false }
            let sid = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(21))
            if let page = try? await auth.client.searchUsers(keyword: trimmed, page: 1, searchID: sid) {
                searchResults = page.items.map(\.author)
            }
        }
    }
}

/// One comment row with clickable avatar/author, rich @mentions/#topics, reply, like, and share buttons.
struct CommentRow: View {
    let comment: Comment
    var isHighlighted: Bool = false
    let onOpenAuthor: () -> Void
    let onOpenLink: (NoteLink) -> Void
    let onReply: () -> Void
    let onLike: () -> Void
    let onShare: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: onOpenAuthor) {
                AvatarView(author: comment.author, size: 28)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Button(action: onOpenAuthor) {
                        Text(comment.author.nickname)
                            .appFont(.captionBold)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)

                    if comment.isByNoteAuthor {
                        Text("作者")
                            .appFont(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .foregroundStyle(Color.accentColor)
                            .background(
                                Capsule()
                                    .fill(Color.accentColor.opacity(0.14))
                                    .overlay(
                                        Capsule().strokeBorder(Color.accentColor.opacity(0.28), lineWidth: 0.5)
                                    )
                            )
                    }

                    if isHighlighted {
                        Text("定位评论")
                            .appFont(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .foregroundStyle(.white)
                            .background(Capsule().fill(Color.accentColor))
                    }
                }

                if !comment.content.isEmpty || comment.replyTo != nil {
                    RichNoteText(
                        rawText: comment.content,
                        mentions: comment.mentions,
                        replyPrefix: comment.replyTo.map { ($0, comment.replyToAuthor) },
                        emojiSize: 16,
                        onOpenLink: onOpenLink
                    )
                    .appFont(.callout)
                }

                if let audioInfo = comment.audioInfo {
                    CommentAudioView(id: "comment-\(comment.id)", audio: audioInfo)
                        .padding(.top, 2)
                }

                HStack(spacing: 12) {
                    let meta = [comment.time.map(Self.fastRelativeTime), comment.ipLocation]
                        .compactMap { $0 }.joined(separator: " · ")
                    if !meta.isEmpty {
                        Text(meta)
                            .appFont(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Button("回复", action: onReply)
                        .buttonStyle(.plain)
                        .appFont(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(alignment: .top, spacing: 8) {
                Button(action: onLike) {
                    VStack(spacing: 2) {
                        Image(systemName: comment.liked ? "heart.fill" : "heart")
                            .font(.caption)
                            .foregroundStyle(comment.liked ? Color.accentColor : .secondary)
                        Text(comment.likes)
                            .appFont(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button(action: onShare) {
                    Image(systemName: "arrowshape.turn.up.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("分享评论")
            }
        }
        .padding(isHighlighted ? 10 : 0)
        .background {
            if isHighlighted {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.accentColor.opacity(0.11))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 1.2)
                    )
            }
        }
        .compositingGroup()
    }

    private static let monthDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd"
        return f
    }()

    private static let fullDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Fast, zero-ICU-allocation relative timestamp so scrolling 100+ comments never stalls 120Hz.
    private static func fastRelativeTime(_ date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(seconds / 60)分钟前" }
        if seconds < 86400 { return "\(seconds / 3600)小时前" }
        if seconds < 86400 * 7 { return "\(seconds / 86400)天前" }
        let cal = Calendar.current
        if cal.component(.year, from: date) == cal.component(.year, from: Date()) {
            return monthDayFormatter.string(from: date)
        }
        return fullDateFormatter.string(from: date)
    }
}
