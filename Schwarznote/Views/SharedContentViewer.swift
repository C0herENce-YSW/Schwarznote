//
//  SharedContentViewer.swift
//  Schwarznote
//

import AppKit
import SwiftUI

/// Modal viewer for images and notes shared in a 私信 conversation, oldest to newest.
/// Use ↑ / ↓ (or buttons) to move between shared items, ← / → for note pictures, and Escape to close.
/// The 点赞 / 收藏 / 评论 shortcuts act on the note on screen.
struct SharedContentViewer: View {
    let model: ChatModel

    @Environment(AuthModel.self) private var auth
    @Environment(ShortcutCenter.self) private var shortcuts
    @Environment(AppearanceSettings.self) private var appearance
    @Environment(\.dismiss) private var dismiss
    @State private var currentID: String
    @State private var forward = true
    /// One per shared note, keyed by note ID, so likes survive paging back and forth.
    @State private var notes: [String: NoteDetailModel] = [:]
    @State private var toast: String?
    @State private var fullScreenImage: URL?
    @State private var commenting: NoteDetailModel?
    @State private var viewingProfile: UserProfileModel?
    @State private var topicQuery: TopicSearchQuery?

    init(model: ChatModel, startAt messageID: String) {
        self.model = model
        _currentID = State(initialValue: messageID)
    }

    private var items: [ChatMessage] { model.messages.filter(\.content.isShared) }
    private var index: Int? { items.firstIndex { $0.id == currentID } }

    var body: some View {
        SecondaryPageContainer(item: commenting, hidesTopBar: false) {
            VStack(spacing: 0) {
                topBar
                Divider()

                ZStack {
                    if let index {
                        page(items[index])
                            .id(currentID)
                            .transition(.asymmetric(
                                insertion: .move(edge: forward ? .bottom : .top).combined(with: .opacity),
                                removal: .move(edge: forward ? .top : .bottom).combined(with: .opacity)
                            ))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .background(Color(white: 0.08))
                .overlay(alignment: .bottom) { toastView }
            }
        } detail: { noteModel in
            NoteDetailView(
                model: noteModel,
                focusComposer: true,
                onBack: {
                    commenting = nil
                    shortcuts.handler = handleShortcut
                }
            )
        }
        .frame(minWidth: 940, idealWidth: 1080, minHeight: 660, idealHeight: 740)
        .dismissSheetOnOutsideClick { dismiss() }
        .task(id: currentID) { await loadNote() }
        .onAppear { shortcuts.handler = handleShortcut }
        .onDisappear { shortcuts.handler = nil }
        .sheet(item: Binding(
            get: { fullScreenImage.map { PlayableVideo(url: $0) } },
            set: { fullScreenImage = $0?.url }
        )) { image in
            PhotoViewerScreen(
                media: [MediaItem(id: 0, kind: .image, imageURL: image.url, videoURL: nil, aspectRatio: 1)],
                startAt: 0
            )
        }
        .sheet(item: $viewingProfile) { profile in
            UserProfileView(model: profile)
        }
        .sheet(item: $topicQuery) { query in
            TopicSearchSheet(query: query)
        }
    }

    // MARK: - Paging

    private func step(_ delta: Int) {
        guard !shortcuts.isPaused, let index else { return }

        let target = index + delta
        if items.indices.contains(target) {
            go(to: items[target].id, forward: delta > 0)
        } else if delta < 0, !model.reachedStart {
            Task {
                let before = items.count
                await model.loadEarlier()
                if let current = self.index, current > 0, items.count > before {
                    go(to: items[current - 1].id, forward: false)
                } else {
                    showToast("已经是第一条了")
                }
            }
        } else {
            showToast(delta < 0 ? "已经是第一条了" : "已经是最后一条了")
        }
    }

    private func go(to id: String, forward: Bool) {
        self.forward = forward
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.25)) { currentID = id }
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if toast == text { withAnimation { toast = nil } }
        }
    }

    // MARK: - Shortcuts & Actions

    private var currentNote: NoteDetailModel? {
        guard let index, case .card(let card) = items[index].content, let link = card.note else { return nil }
        return notes[link.id]
    }

    private func handleShortcut(_ action: ShortcutAction) {
        guard action != .backToTop else { return }
        guard let note = currentNote else {
            showToast("只有分享的笔记可以\(action.title)")
            return
        }
        guard let detail = note.detail else {
            showToast("笔记还没加载好")
            return
        }
        let client = auth.client
        switch action {
        case .like:
            showToast(detail.liked ? "已取消点赞" : "已点赞")
            Task { await note.toggleLike(client: client); reportFailure(of: note) }
        case .collect:
            showToast(detail.collected ? "已取消收藏" : "已收藏")
            Task { await note.toggleCollect(client: client); reportFailure(of: note) }
        case .comment:
            commenting = note
        case .backToTop:
            break
        }
    }

    private func reportFailure(of note: NoteDetailModel) {
        if let error = note.actionError {
            note.actionError = nil
            showToast("操作失败：\(error)")
        }
    }

    // MARK: - Pages

    @ViewBuilder
    private func page(_ message: ChatMessage) -> some View {
        switch message.content {
        case .image(let url):
            RemoteImage(url: url, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(28)
                .contentShape(Rectangle())
                .onTapGesture { fullScreenImage = url }
        case .card(let card):
            if let link = card.note, let note = notes[link.id], let detail = note.detail {
                notePage(detail, note: note)
            } else {
                cardPage(card, error: card.note.flatMap { notes[$0.id]?.loadError })
            }
        default:
            EmptyView()
        }
    }

    private func notePage(_ detail: NoteDetail, note: NoteDetailModel) -> some View {
        HStack(spacing: 0) {
            MediaViewer(media: detail.media)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    AvatarView(author: detail.author, size: 36)
                    Text(detail.author.nickname)
                        .appFont(.headline)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if !detail.title.isEmpty {
                            Text(detail.title)
                                .appFont(.title3Bold)
                                .textSelection(.enabled)
                        }
                        if !detail.rawText.isEmpty || !detail.tags.isEmpty {
                            RichNoteText(
                                rawText: detail.rawText,
                                tags: detail.tags,
                                mentions: detail.mentions
                            ) { link in
                                switch link {
                                case .topic(let name):
                                    topicQuery = TopicSearchQuery(keyword: name, scope: .notes)
                                case .mention(let user):
                                    if !user.id.isEmpty {
                                        viewingProfile = UserProfileModel(
                                            author: user, relation: .none,
                                            fallbackToken: note.note.xsecToken, xsecSource: "pc_note"
                                        )
                                    } else {
                                        topicQuery = TopicSearchQuery(keyword: user.nickname, scope: .users)
                                    }
                                }
                            }
                            .appFont(.body)
                            .foregroundStyle(.secondary)
                            .lineSpacing(4)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Divider()

                HStack(spacing: 20) {
                    Button {
                        handleShortcut(.like)
                    } label: {
                        Label(detail.likes, systemImage: detail.liked ? "heart.fill" : "heart")
                            .foregroundStyle(detail.liked ? Color.accentColor : .primary)
                    }
                    .buttonStyle(.plain)

                    Button {
                        handleShortcut(.collect)
                    } label: {
                        Label(detail.collects, systemImage: detail.collected ? "star.fill" : "star")
                            .foregroundStyle(detail.collected ? Color.accentColor : .primary)
                    }
                    .buttonStyle(.plain)

                    Button {
                        commenting = note
                    } label: {
                        Label(detail.commentCount, systemImage: "bubble.right")
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button("查看完整笔记") {
                        commenting = note
                    }
                    .liquidGlassButton()
                    .controlSize(.small)
                }
                .appFont(.callout)

                if let keys = shortcutSummary {
                    Text(keys)
                        .appFont(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(20)
            .frame(width: 400, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(appearance.backgroundColor)
        }
    }

    private var shortcutSummary: String? {
        let parts = [ShortcutAction.like, .collect, .comment].compactMap { action in
            shortcuts.bindings[action].map { "\($0.name) \(action.title)" }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func cardPage(_ card: ChatCard, error: String?) -> some View {
        VStack(spacing: 20) {
            RemoteImage(url: card.imageURL, contentMode: .fit)
                .frame(maxWidth: 480, maxHeight: 360)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            Text(card.title.isEmpty ? "[卡片]" : card.title)
                .appFont(.custom(size: 17, bold: false))
                .foregroundStyle(.white)
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            } else if card.note != nil {
                ProgressView()
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func loadNote() async {
        guard let index, case .card(let card) = items[index].content, let link = card.note else { return }
        let note = notes[link.id] ?? NoteDetailModel(
            note: Note(id: link.id, xsecToken: link.xsecToken, title: card.title,
                       author: Author(id: "", nickname: "", avatarURL: nil), coverURL: card.imageURL),
            xsecSource: link.xsecSource
        )
        notes[link.id] = note
        await note.loadDetail(client: auth.client)
    }

    // MARK: - Top Bar & Toast

    @ViewBuilder
    private var topBar: some View {
        if let index {
            let message = items[index]
            HStack(spacing: 14) {
                Text(model.isMine(message) ? "你分享的" : "\(model.chat.user.nickname) 分享的")
                    .appFont(.headline)
                if let time = message.time {
                    Text(time, format: .dateTime.month().day().hour().minute())
                        .appFont(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                Text("\(index + 1) / \(items.count)")
                    .appFont(.callout).monospacedDigit()
                    .foregroundStyle(.secondary)

                GlassContainer(spacing: 6) {
                    HStack(spacing: 6) {
                        Button { step(-1) } label: {
                            Image(systemName: "chevron.up")
                        }
                        .liquidGlassButton()
                        .controlSize(.small)
                        .keyboardShortcut(.upArrow, modifiers: [])
                        .help("上一条 (↑)")

                        Button { step(1) } label: {
                            Image(systemName: "chevron.down")
                        }
                        .liquidGlassButton()
                        .controlSize(.small)
                        .keyboardShortcut(.downArrow, modifiers: [])
                        .help("下一条 (↓)")
                    }
                }

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Circle())
                        .liquidGlass(Circle(), interactive: true)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .help("关闭 (Esc)")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(appearance.backgroundColor)
        }
    }

    @ViewBuilder
    private var toastView: some View {
        if let toast {
            Text(toast)
                .appFont(.callout)
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .liquidGlass(Capsule(), clear: true)
                .padding(.bottom, 24)
                .transition(.opacity)
        }
    }
}
