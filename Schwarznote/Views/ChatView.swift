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
                            .font(.headline)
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
        .sheet(item: $playingVideo) { video in
            VideoPlayerScreen(url: video.url)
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
                        .font(.caption)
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
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        Button("加载更早的消息") {
                            Task { await model.loadEarlier() }
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                        .padding(.vertical, 6)
                    }

                    ForEach(Array(model.messages.enumerated()), id: \.element.id) { index, message in
                        if let time = message.time, showsTime(at: index, in: model.messages) {
                            Text(time, format: .dateTime.month().day().hour().minute())
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .padding(.top, 8)
                        }
                        MessageBubble(message: message, isMine: model.isMine(message), author: chat.user) {
                            switch message.content {
                            case .video(_, let videoURL):
                                if let videoURL { playingVideo = PlayableVideo(url: videoURL) }
                            case .image, .card:
                                viewing = message
                            default:
                                break
                            }
                        }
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
                        .font(.caption)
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
}

/// One message, on the right for messages the signed-in user sent.
/// Renders official Xiaohongshu inline emojis, images, videos, and shared note cards.
struct MessageBubble: View {
    let message: ChatMessage
    let isMine: Bool
    let author: Author
    let open: () -> Void

    private var isInteractive: Bool {
        switch message.content {
        case .image, .card, .video: true
        default: false
        }
    }

    var body: some View {
        if case .hint(let text) = message.content {
            Text(text)
                .font(.caption)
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

                if !isMine { Spacer(minLength: 90) }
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
        case .video(let coverURL, _):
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
                        .font(.caption2)
                        .opacity(0.75)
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
