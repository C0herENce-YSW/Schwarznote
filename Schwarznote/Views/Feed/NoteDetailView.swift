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
    @Environment(\.dismiss) private var dismiss
    @State private var model: NoteDetailModel
    @State private var draft = ""
    @State private var replyTarget: Comment?
    @State private var authorProfile: UserProfileModel?
    @State private var topicQuery: TopicSearchQuery?
    @State private var mediaIndex = 0
    @State private var showsMediaFullScreen = false
    @State private var showingSharePopover = false
    @State private var showingEmojiPicker = false
    @State private var copiedFeedback = false
    @FocusState private var composerFocused: Bool
    private let focusComposerOnOpen: Bool
    private let onBack: (() -> Void)?

    /// `xsecSource` says where the note was opened: "pc_feed" for the feed, "pc_user" for a profile.
    init(
        note: Note,
        xsecSource: String = "pc_feed",
        onBack: (() -> Void)? = nil,
        onLikeChange: ((Bool, String) -> Void)? = nil
    ) {
        let detailModel = NoteDetailModel(note: note, xsecSource: xsecSource)
        detailModel.onLikeChange = onLikeChange
        _model = State(initialValue: detailModel)
        focusComposerOnOpen = false
        self.onBack = onBack
    }

    /// Opens a note another screen already loaded, e.g. from the 评论 shortcut in the 私信 viewer.
    init(model: NoteDetailModel, focusComposer: Bool, onBack: (() -> Void)? = nil) {
        _model = State(initialValue: model)
        focusComposerOnOpen = focusComposer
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
                    MediaViewer(media: media, index: $mediaIndex, fullScreenRequest: $showsMediaFullScreen)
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
                    MediaViewer(media: media, index: $mediaIndex, fullScreenRequest: $showsMediaFullScreen)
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
        .onDisappear { shortcuts.handler = nil }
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

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    noteBody
                    Divider()
                    interactionSection
                    Divider()
                    commentList
                }
                .padding(20)
            }
            .overlay {
                if showingSharePopover {
                    ZStack(alignment: .center) {
                        Color.black.opacity(0.18)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    showingSharePopover = false
                                }
                            }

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
            .animation(.easeOut(duration: 0.16), value: showingSharePopover)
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
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Comments

    @ViewBuilder
    private var commentList: some View {
        let comments = model.comments

        VStack(alignment: .leading, spacing: 16) {
            if let count = model.detail?.commentCount {
                Text("共 \(count) 条评论")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            if comments.items.isEmpty, let error = comments.error {
                HStack(spacing: 12) {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("重试") { Task { await comments.retry() } }
                        .liquidGlassButton()
                        .controlSize(.small)
                }
            } else if comments.items.isEmpty, !comments.isLoading {
                Text("还没有评论")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            }

            LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(comments.items) { comment in
                    VStack(alignment: .leading, spacing: 12) {
                        commentRow(comment)
                        ForEach(comment.replies) { reply in
                            commentRow(reply)
                                .padding(.leading, 38)
                        }
                        if comment.hasMoreReplies {
                            Button("展开更多回复") {
                                Task { await model.loadMoreReplies(for: comment, client: auth.client) }
                            }
                            .buttonStyle(.link)
                            .font(.caption)
                            .padding(.leading, 38)
                        }
                    }
                    .task { await comments.loadMoreIfNeeded(current: comment) }
                }
            }

            if comments.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
        }
    }

    private func commentRow(_ comment: Comment) -> some View {
        CommentRow(
            comment: comment,
            onOpenAuthor: { openUser(comment.author) },
            onOpenLink: openLink,
            onReply: {
                replyTarget = comment
                composerFocused = true
            },
            onLike: {
                requireLogin { await model.toggleLike(of: comment, client: auth.client) }
            }
        )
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
                        .font(.caption)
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
                    // Comment input pill with inline Xiaohongshu emoji picker & send button
                    HStack(spacing: 6) {
                        TextField(replyTarget.map { "回复 \($0.author.nickname)…" } ?? "说点什么…", text: $draft)
                            .textFieldStyle(.plain)
                            .focused($composerFocused)
                            .onSubmit(send)

                        Button {
                            showingEmojiPicker.toggle()
                        } label: {
                            Image(systemName: "face.smiling")
                                .font(.body)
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
                                    .font(.title3)
                                    .foregroundStyle(Color(nsColor: .controlAccentColor))
                            }
                            .buttonStyle(.plain)
                            .help("发送评论")
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity)
                    .liquidGlass(Capsule(), interactive: true)

                    if let detail = model.detail {
                        Button {
                            requireLogin { await model.toggleLike(client: auth.client) }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: detail.liked ? "heart.fill" : "heart")
                                    .font(.callout)
                                Text(detail.likes)
                                    .font(.caption.monospacedDigit())
                                    .lineLimit(1)
                            }
                            .foregroundStyle(detail.liked ? Color.accentColor : .primary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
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
                            HStack(spacing: 3) {
                                Image(systemName: detail.collected ? "star.fill" : "star")
                                    .font(.callout)
                                Text(detail.collects)
                                    .font(.caption.monospacedDigit())
                                    .lineLimit(1)
                            }
                            .foregroundStyle(detail.collected ? Color.accentColor : .primary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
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
                                .font(.callout)
                                .foregroundStyle(copiedFeedback ? Color.green : .primary)
                                .frame(width: 30, height: 30)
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

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        showingEmojiPicker = false
        let target = replyTarget
        requireLogin {
            if await model.post(text, replyingTo: target, client: auth.client) {
                draft = ""
                replyTarget = nil
                composerFocused = false
            }
        }
    }
}

/// One comment row with clickable avatar/author, rich @mentions/#topics, reply button, and like button.
struct CommentRow: View {
    let comment: Comment
    let onOpenAuthor: () -> Void
    let onOpenLink: (NoteLink) -> Void
    let onReply: () -> Void
    let onLike: () -> Void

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
                            .liquidGlass(Capsule(), tint: Color.accentColor.opacity(0.22))
                    }
                }

                RichNoteText(
                    rawText: comment.content,
                    mentions: comment.mentions,
                    replyPrefix: comment.replyTo.map { ($0, comment.replyToAuthor) },
                    emojiSize: 16,
                    onOpenLink: onOpenLink
                )
                .appFont(.callout)

                HStack(spacing: 12) {
                    let meta = [comment.time?.formatted(.relative(presentation: .named)), comment.ipLocation]
                        .compactMap { $0 }.joined(separator: " · ")
                    if !meta.isEmpty {
                        Text(meta)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Button("回复", action: onReply)
                        .buttonStyle(.plain)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onLike) {
                VStack(spacing: 2) {
                    Image(systemName: comment.liked ? "heart.fill" : "heart")
                        .font(.caption)
                        .foregroundStyle(comment.liked ? Color.accentColor : .secondary)
                    Text(comment.likes)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
