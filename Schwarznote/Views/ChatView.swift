//
//  ChatView.swift
//  Schwarznote
//
//  Native 私信 conversation with full send support: text, official Xiaohongshu emojis,
//  local images, and local videos (via Finder picker or drag-and-drop).
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ChatView: View {
    let chat: Chat
    @Environment(AuthModel.self) private var auth
    @Environment(AppearanceSettings.self) private var appearance
    @State private var model: ChatModel?
    @State private var viewing: ChatMessage?
    @State private var openingQuotedNote: QuotedNoteTarget?
    @State private var viewingQuotedImage: URL?
    @State private var playingVideo: PlayableVideo?
    @State private var draft = ""
    @State private var showingEmojiPicker = false
    @State private var isDropTargeted = false
    @FocusState private var composerFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            if let model {
                content(model)
                Divider()
                composerBar(model)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(appearance.backgroundColor)
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color(nsColor: .controlAccentColor), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .background(Color(nsColor: .controlAccentColor).opacity(0.08))
                    .overlay {
                        Label("松开发送图片或视频", systemImage: "paperplane.fill")
                            .appFont(.headline)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .liquidGlass(Capsule())
                    }
                    .padding(12)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        .task {
            let model = ChatModel(chat: chat, client: auth.client)
            self.model = model
            await model.loadLatest()
            #if DEBUG
            let index = UserDefaults.standard.integer(forKey: "openShared")
            let shared = model.messages.filter(\.content.isShared)
            if index > 0, index <= shared.count { viewing = shared[index - 1] }
            #endif
        }
        .sheet(item: $viewing) { message in
            if let model {
                SharedContentViewer(model: model, startAt: message.id)
            }
        }
        .sheet(item: $openingQuotedNote) { target in
            NoteDetailView(
                note: target.note,
                xsecSource: target.xsecSource,
                highlightedCommentID: target.highlightedCommentID,
                highlightedCommentHint: target.highlightedCommentHint,
                onBack: { openingQuotedNote = nil }
            )
            .frame(minWidth: 920, idealWidth: 1080, minHeight: 620, idealHeight: 740)
            .dismissSheetOnOutsideClick { openingQuotedNote = nil }
        }
        .sheet(item: Binding(
            get: { viewingQuotedImage.map(QuotedImageItem.init) },
            set: { if $0 == nil { viewingQuotedImage = nil } }
        )) { item in
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                RemoteImage(url: item.url, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
                    .contextMenu {
                        Button {
                            MediaSaver.saveImage(url: item.url, suggestedName: chat.user.nickname)
                        } label: {
                            Label("保存图片…", systemImage: "square.and.arrow.down")
                        }
                        Button {
                            MediaSaver.copyImage(url: item.url)
                        } label: {
                            Label("拷贝图片", systemImage: "doc.on.doc")
                        }
                    }
                Button {
                    viewingQuotedImage = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                        .liquidGlass(Circle(), tint: Color.black.opacity(0.45), interactive: true)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .padding(18)
            }
            .frame(minWidth: 720, idealWidth: 900, minHeight: 540, idealHeight: 680)
            .dismissSheetOnOutsideClick { viewingQuotedImage = nil }
        }
        .sheet(item: $playingVideo) { video in
            VideoPlayerScreen(url: video.url)
        }
        .onDisappear {
            VoiceAudioPlayer.shared.stop()
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            AvatarView(author: chat.user, size: 36)
            Text(chat.user.nickname)
                .appFont(.headline)
            if chat.isOfficial {
                Image(systemName: "checkmark.seal.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Spacer()
            if model?.isSending == true {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("正在发送…")
                        .appFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func content(_ model: ChatModel) -> some View {
        if model.messages.isEmpty, let error = model.error {
            ErrorView(message: error) { await model.loadLatest() }
                .frame(maxHeight: .infinity)
        } else if model.messages.isEmpty, model.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.messages.isEmpty {
            ContentUnavailableView("还没有消息", systemImage: "bubble.left.and.bubble.right")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    if model.isLoading {
                        ProgressView()
                            .padding(.vertical, 8)
                    } else if model.reachedStart {
                        Text("没有更早的消息了")
                            .appFont(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        Button("加载更早的消息") {
                            Task { await model.loadEarlier() }
                        }
                        .buttonStyle(.link)
                        .appFont(.caption)
                        .padding(.vertical, 6)
                    }

                    ForEach(Array(model.messages.enumerated()), id: \.element.id) { index, message in
                        if let time = message.time, showsTime(at: index, in: model.messages) {
                            Text(time, format: .dateTime.month().day().hour().minute())
                                .appFont(.caption2)
                                .foregroundStyle(.secondary)
                                .padding(.top, 8)
                        }
                        let resolvedQuote = resolveQuote(for: message, in: model)
                        MessageBubble(
                            message: message,
                            quoted: resolvedQuote,
                            isMine: model.isMine(message),
                            author: chat.user,
                            open: {
                                switch message.content {
                                case .video(_, let videoURL):
                                    if let videoURL { playingVideo = PlayableVideo(url: videoURL) }
                                case .voice(let url, _, _):
                                    if let url { VoiceAudioPlayer.shared.toggle(id: "dm-\(message.id)", url: url) }
                                case .image:
                                    viewing = message
                                case .card(let card):
                                    if let link = card.note {
                                        let placeholder = Note(
                                            id: link.id,
                                            xsecToken: link.xsecToken,
                                            title: card.title,
                                            author: Author(id: "", nickname: chat.user.nickname, avatarURL: nil),
                                            coverURL: card.imageURL
                                        )
                                        openingQuotedNote = QuotedNoteTarget(
                                            note: placeholder,
                                            xsecSource: link.xsecSource
                                        )
                                    } else {
                                        viewing = message
                                    }
                                case .sharedComment(let card):
                                    if let link = card.note {
                                        let placeholder = Note(
                                            id: link.id,
                                            xsecToken: link.xsecToken,
                                            title: card.noteTitle,
                                            author: Author(id: "", nickname: card.authorName, avatarURL: nil),
                                            coverURL: card.noteCoverURL
                                        )
                                        openingQuotedNote = QuotedNoteTarget(
                                            note: placeholder,
                                            xsecSource: link.xsecSource,
                                            highlightedCommentID: card.commentID,
                                            highlightedCommentHint: card.commentText.isEmpty ? nil : card.commentText
                                        )
                                    }
                                default:
                                    break
                                }
                            },
                            openQuote: { quote in
                                handleOpenQuote(quote, in: model)
                            }
                        )
                        .onAppear {
                            if index == 0 { Task { await model.loadEarlier() } }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
            }
            .defaultScrollAnchor(.bottom)
        }
    }

    // MARK: - Native Liquid Glass Composer (Text, Emojis, Images, Videos)

    private func composerBar(_ model: ChatModel) -> some View {
        VStack(spacing: 6) {
            if let err = model.sendError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Text(err)
                        .appFont(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                    Spacer()
                    Button {
                        model.sendError = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
            }

            GlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        pickMedia(for: model)
                    } label: {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.body)
                            .foregroundStyle(.primary)
                            .frame(width: 34, height: 34)
                            .contentShape(Circle())
                            .liquidGlass(Circle(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isSending)
                    .help("发送图片或视频")

                    Button {
                        showingEmojiPicker.toggle()
                    } label: {
                        Image(systemName: "face.smiling")
                            .font(.body)
                            .foregroundStyle(showingEmojiPicker ? Color(nsColor: .controlAccentColor) : .primary)
                            .frame(width: 34, height: 34)
                            .contentShape(Circle())
                            .liquidGlass(
                                Circle(),
                                tint: showingEmojiPicker ? Color(nsColor: .controlAccentColor).opacity(0.2) : nil,
                                interactive: true
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isSending)
                    .help("发送小红书表情")
                    .popover(isPresented: $showingEmojiPicker, arrowEdge: .top) {
                        XHSEmojiPicker { token in
                            draft += token
                            composerFocused = true
                        }
                    }

                    TextField("发消息给 \(chat.user.nickname)…", text: $draft)
                        .textFieldStyle(.plain)
                        .appFont(.callout)
                        .focused($composerFocused)
                        .disabled(model.isSending)
                        .onSubmit { sendText(using: model) }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .liquidGlass(Capsule(), interactive: true)

                    Button {
                        sendText(using: model)
                    } label: {
                        if model.isSending {
                            ProgressView()
                                .controlSize(.small)
                                .frame(width: 34, height: 34)
                        } else {
                            Image(systemName: "paperplane.fill")
                                .font(.callout)
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .contentShape(Circle())
                                .liquidGlass(
                                    Circle(),
                                    tint: Color(nsColor: .controlAccentColor),
                                    interactive: true
                                )
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isSending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("发送 (↩)")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private func sendText(using model: ChatModel) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        showingEmojiPicker = false
        let myID = auth.currentUser?.userId ?? "me"
        let region = auth.region
        Task {
            if await model.sendText(text, myUserID: myID, region: region) {
                draft = ""
            }
        }
    }

    private func pickMedia(for model: ChatModel) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image, .movie]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated {
                sendMediaURL(url, using: model)
            }
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let model else { return false }
        var accepted = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            accepted = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data,
                      let url = URL(dataRepresentation: data, relativeTo: nil)
                else { return }
                Task { @MainActor in
                    sendMediaURL(url, using: model)
                }
            }
            break
        }
        return accepted
    }

    private func sendMediaURL(_ url: URL, using model: ChatModel) {
        let type = UTType(filenameExtension: url.pathExtension)
        let isVideo = type?.conforms(to: .movie) ?? false
        let myID = auth.currentUser?.userId ?? "me"
        let region = auth.region
        Task {
            _ = await model.sendMedia(url, isVideo: isVideo, myUserID: myID, region: region)
        }
    }

    /// A time line above the first message and wherever five minutes pass between messages.
    private func showsTime(at index: Int, in messages: [ChatMessage]) -> Bool {
        guard index > 0, let time = messages[index].time, let previous = messages[index - 1].time else { return true }
        return time.timeIntervalSince(previous) > 5 * 60
    }

    private func resolveQuote(for message: ChatMessage, in model: ChatModel) -> QuotedMessage? {
        if let inline = message.quoted {
            return inline
        }
        if let refID = message.refID, !refID.isEmpty,
           let target = model.messages.first(where: { $0.id == refID })
        {
            let name = model.isMine(target) ? (auth.currentUser?.nickname ?? "我") : chat.user.nickname
            return QuotedMessage(
                id: target.id,
                senderID: target.senderID,
                senderName: name,
                content: target.content,
                revoked: false
            )
        }
        return nil
    }

    private func handleOpenQuote(_ quote: QuotedMessage, in model: ChatModel) {
        guard !quote.revoked else { return }
        switch quote.content {
        case .card(let card):
            if let link = card.note {
                let placeholderNote = Note(
                    id: link.id,
                    xsecToken: link.xsecToken,
                    title: card.title,
                    author: Author(id: "", nickname: quote.senderName, avatarURL: nil),
                    coverURL: card.imageURL
                )
                openingQuotedNote = QuotedNoteTarget(note: placeholderNote, xsecSource: link.xsecSource)
            } else if !quote.id.isEmpty, let existing = model.messages.first(where: { $0.id == quote.id }), existing.content.isShared {
                viewing = existing
            }
        case .sharedComment(let card):
            if let link = card.note {
                let placeholderNote = Note(
                    id: link.id,
                    xsecToken: link.xsecToken,
                    title: card.noteTitle,
                    author: Author(id: "", nickname: card.authorName, avatarURL: nil),
                    coverURL: card.noteCoverURL
                )
                openingQuotedNote = QuotedNoteTarget(
                    note: placeholderNote,
                    xsecSource: link.xsecSource,
                    highlightedCommentID: card.commentID,
                    highlightedCommentHint: card.commentText.isEmpty ? nil : card.commentText
                )
            }
        case .image(let url):
            if !quote.id.isEmpty, let existing = model.messages.first(where: { $0.id == quote.id }), existing.content.isShared {
                viewing = existing
            } else if let url {
                viewingQuotedImage = url
            }
        case .video(_, let videoURL):
            if let videoURL {
                playingVideo = PlayableVideo(url: videoURL)
            }
        case .voice(let url, _, _):
            if let url {
                VoiceAudioPlayer.shared.toggle(id: "dm-quote-\(quote.id)", url: url)
            }
        default:
            break
        }
    }
}

private struct QuotedNoteTarget: Identifiable {
    let note: Note
    let xsecSource: String
    var highlightedCommentID: String? = nil
    var highlightedCommentHint: String? = nil
    var id: String { "\(note.id)-\(highlightedCommentID ?? "")" }
}

private struct QuotedImageItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// One message, on the right for messages the signed-in user sent.
/// Renders official Xiaohongshu inline emojis, images, videos, shared note cards,
/// and clickable quoted / replied-to notes & messages (`ref_message`).
struct MessageBubble: View {
    let message: ChatMessage
    let quoted: QuotedMessage?
    let isMine: Bool
    let author: Author
    let open: () -> Void
    let openQuote: (QuotedMessage) -> Void

    private var isInteractive: Bool {
        switch message.content {
        case .image, .card, .sharedComment, .video: true
        case .voice(let url, _, _): url != nil
        default: false
        }
    }

    var body: some View {
        if case .hint(let text) = message.content {
            Text(text)
                .appFont(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        } else {
            HStack(alignment: .top, spacing: 10) {
                if isMine {
                    Spacer(minLength: 90)
                } else {
                    AvatarView(author: author, size: 32)
                }

                VStack(alignment: isMine ? .trailing : .leading, spacing: 6) {
                    if let quoted {
                        quotedReplyView(quoted)
                    }

                    if isInteractive {
                        Button(action: open) {
                            bubbleContent
                                .modifier(BubbleLook(isMine: isMine, interactive: true))
                        }
                        .buttonStyle(.plain)
                    } else {
                        bubbleContent
                            .modifier(BubbleLook(isMine: isMine, interactive: false))
                    }
                }

                if !isMine { Spacer(minLength: 90) }
            }
        }
    }

    @ViewBuilder
    private func quotedReplyView(_ quote: QuotedMessage) -> some View {
        if quote.revoked {
            HStack(spacing: 6) {
                Capsule()
                    .fill(Color.secondary.opacity(0.45))
                    .frame(width: 2.5, height: 14)
                Text("引用的消息已撤回")
                    .appFont(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
        } else {
            switch quote.content {
            case .card(let card):
                Button {
                    openQuote(quote)
                } label: {
                    HStack(spacing: 9) {
                        if let imageURL = card.imageURL {
                            CachedAsyncImage(url: imageURL, maxPixelSize: 120, contentMode: .fill) {
                                Color.secondary.opacity(0.15)
                            }
                            .frame(width: 38, height: 38)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        } else {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.accentColor.opacity(0.14))
                                .frame(width: 38, height: 38)
                                .overlay {
                                    Image(systemName: "doc.richtext")
                                        .font(.caption)
                                        .foregroundStyle(Color.accentColor)
                                }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(quote.senderName.isEmpty ? "回复笔记" : "回复 \(quote.senderName) 的笔记")
                                .appFont(.caption2)
                                .foregroundStyle(.secondary)
                            Text(card.title.isEmpty ? "分享的笔记" : card.title)
                                .appFont(.custom(size: 12, bold: true))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                        }

                        if card.note != nil {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.tertiary)
                                .padding(.leading, 2)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: 300, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.primary.opacity(0.055))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                            )
                    )
                }
                .buttonStyle(.plain)
                .help("点击查看回复的笔记")

            case .sharedComment(let card):
                Button {
                    openQuote(quote)
                } label: {
                    HStack(spacing: 9) {
                        if let imageURL = card.noteCoverURL ?? card.commentImageURL {
                            CachedAsyncImage(url: imageURL, maxPixelSize: 120, contentMode: .fill) {
                                Color.secondary.opacity(0.15)
                            }
                            .frame(width: 38, height: 38)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(card.authorName.isEmpty ? "回复分享的评论" : "回复 @\(card.authorName) 的评论")
                                .appFont(.caption2)
                                .foregroundStyle(.secondary)
                            Text(card.commentText.isEmpty ? card.noteTitle : card.commentText)
                                .appFont(.custom(size: 12, bold: true))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                        }
                        if card.note != nil {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: 300, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.primary.opacity(0.055))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                            )
                    )
                }
                .buttonStyle(.plain)

            case .image(let url):
                Button {
                    openQuote(quote)
                } label: {
                    HStack(spacing: 8) {
                        if let url {
                            CachedAsyncImage(url: url, maxPixelSize: 100, contentMode: .fill) {
                                Color.secondary.opacity(0.15)
                            }
                            .frame(width: 34, height: 34)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        Text(quote.senderName.isEmpty ? "回复了一张图片" : "回复 \(quote.senderName)：[图片]")
                            .appFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
                }
                .buttonStyle(.plain)

            case .video(let coverURL, _):
                Button {
                    openQuote(quote)
                } label: {
                    HStack(spacing: 8) {
                        if let coverURL {
                            CachedAsyncImage(url: coverURL, maxPixelSize: 100, contentMode: .fill) {
                                Color.secondary.opacity(0.15)
                            }
                            .frame(width: 34, height: 34)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        Text(quote.senderName.isEmpty ? "回复了一段视频" : "回复 \(quote.senderName)：[视频]")
                            .appFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
                }
                .buttonStyle(.plain)

            case .text(let text):
                HStack(alignment: .top, spacing: 7) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.45))
                        .frame(width: 2.5)
                        .frame(minHeight: 14)
                    VStack(alignment: .leading, spacing: 2) {
                        if !quote.senderName.isEmpty {
                            Text(quote.senderName)
                                .appFont(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        RichNoteText(rawText: text, emojiSize: 14, onOpenLink: { _ in })
                            .appFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: 300, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )

            case .voice(_, let durationMs, _):
                Button {
                    openQuote(quote)
                } label: {
                    HStack(spacing: 6) {
                        Capsule()
                            .fill(Color.accentColor.opacity(0.6))
                            .frame(width: 2.5, height: 14)
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        let label = durationMs > 0 ? "[语音] \(VoiceDurationFormatter.label(durationMs: durationMs))" : "[语音]"
                        Text(quote.senderName.isEmpty ? label : "\(quote.senderName)：\(label)")
                            .appFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
                }
                .buttonStyle(.plain)

            case .hint(let text), .unsupported(let text):
                HStack(spacing: 6) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.45))
                        .frame(width: 2.5, height: 14)
                    Text(quote.senderName.isEmpty ? text : "\(quote.senderName)：\(text)")
                        .appFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
            }
        }
    }

    @ViewBuilder
    private var bubbleContent: some View {
        switch message.content {
        case .text(let text):
            RichNoteText(rawText: text, emojiSize: 18, onOpenLink: { _ in })
                .multilineTextAlignment(.leading)
        case .image(let url):
            Group {
                if let url, url.isFileURL, let nsImage = NSImage(contentsOf: url) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 260, maxHeight: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    RemoteImage(url: url, contentMode: .fit)
                        .frame(maxWidth: 260, maxHeight: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            .contextMenu {
                Button {
                    MediaSaver.saveImage(url: url, suggestedName: author.nickname)
                } label: {
                    Label("保存图片…", systemImage: "square.and.arrow.down")
                }
                Button {
                    MediaSaver.copyImage(url: url)
                } label: {
                    Label("拷贝图片", systemImage: "doc.on.doc")
                }
            }
        case .video(let coverURL, let videoURL):
            ZStack {
                if let coverURL {
                    RemoteImage(url: coverURL, contentMode: .fill)
                        .frame(width: 220, height: 150)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                } else {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.black.opacity(0.35))
                        .frame(width: 220, height: 130)
                }
                Image(systemName: "play.fill")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .liquidGlass(Circle(), tint: Color.black.opacity(0.45))
            }
            .contextMenu {
                if let videoURL {
                    Button {
                        MediaSaver.saveVideo(urls: [videoURL], suggestedName: author.nickname)
                    } label: {
                        Label("保存视频…", systemImage: "square.and.arrow.down")
                    }
                }
            }
        case .voice(let url, let durationMs, let asrText):
            ChatVoiceBubbleView(
                id: "dm-\(message.id)",
                url: url,
                durationMs: durationMs,
                asrText: asrText,
                isMine: isMine
            )
        case .card(let card):
            HStack(spacing: 12) {
                if let imageURL = card.imageURL {
                    RemoteImage(url: imageURL, contentMode: .fill)
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(card.title.isEmpty ? "[卡片]" : card.title)
                        .appFont(.calloutMedium)
                        .lineLimit(2)
                    Text("点击查看分享内容")
                        .appFont(.caption2)
                        .opacity(0.75)
                }
            }
            .frame(maxWidth: 320, alignment: .leading)
        case .sharedComment(let card):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "quote.bubble.fill")
                        .font(.caption2)
                        .opacity(0.8)
                    Text(card.authorName.isEmpty ? "分享了一条评论" : "分享 @\(card.authorName) 的评论")
                        .appFont(.caption)
                        .opacity(0.82)
                }

                if !card.commentText.isEmpty {
                    RichNoteText(rawText: card.commentText, emojiSize: 16, onOpenLink: { _ in })
                        .appFont(.callout)
                        .multilineTextAlignment(.leading)
                        .lineLimit(5)
                }

                if let commentImg = card.commentImageURL {
                    CachedAsyncImage(url: commentImg, maxPixelSize: 280, contentMode: .fill) {
                        Color.secondary.opacity(0.15)
                    }
                    .frame(maxWidth: 200, maxHeight: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .contextMenu {
                        Button {
                            MediaSaver.saveImage(url: commentImg, suggestedName: card.authorName)
                        } label: {
                            Label("保存图片…", systemImage: "square.and.arrow.down")
                        }
                    }
                }

                if card.noteCoverURL != nil || !card.noteTitle.isEmpty {
                    Divider()
                        .opacity(isMine ? 0.3 : 0.6)
                    HStack(spacing: 8) {
                        if let cover = card.noteCoverURL {
                            CachedAsyncImage(url: cover, maxPixelSize: 120, contentMode: .fill) {
                                Color.secondary.opacity(0.15)
                            }
                            .frame(width: 36, height: 36)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(card.noteTitle.isEmpty ? "查看原笔记" : card.noteTitle)
                                .appFont(.captionBold)
                                .lineLimit(2)
                            if card.note != nil {
                                Text("点击查看原笔记")
                                    .appFont(.caption2)
                                    .opacity(0.72)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 320, alignment: .leading)
        case .hint(let text), .unsupported(let text):
            Text(text)
                .foregroundStyle(.secondary)
        }
    }
}

private struct BubbleLook: ViewModifier {
    let isMine: Bool
    let interactive: Bool
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .appFont(.callout)
            .foregroundStyle(isMine ? Color.white : Color.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isMine ? Color(nsColor: .controlAccentColor) : Color(nsColor: .controlBackgroundColor).opacity(0.8))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        interactive && isHovered ? Color(nsColor: .controlAccentColor).opacity(0.7) : Color.primary.opacity(isMine ? 0 : 0.08),
                        lineWidth: 1
                    )
            )
            .onHover { if interactive { isHovered = $0 } }
    }
}
