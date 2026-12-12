//
//  ChatView.swift
//  Schwarznote
//

import AppKit
import SwiftUI

/// A 私信 conversation, read-only. Opens at the newest message; scrolling to the top (or clicking
/// "加载更早的消息") loads earlier ones. Clicking shared images or note cards opens SharedContentViewer.
struct ChatView: View {
    let chat: Chat
    @Environment(AuthModel.self) private var auth
    @Environment(AppearanceSettings.self) private var appearance
    @State private var model: ChatModel?
    @State private var viewing: ChatMessage?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            if let model {
                content(model)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(appearance.backgroundColor)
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
    }

    private var header: some View {
        HStack(spacing: 12) {
            AvatarView(author: chat.user, size: 36)
            Text(chat.user.nickname)
                .font(.headline)
            if chat.isOfficial {
                Image(systemName: "checkmark.seal.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Spacer()
            Text("当前仅支持查看私信")
                .font(.caption)
                .foregroundStyle(.secondary)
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
                            if message.content.isShared { viewing = message }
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

    /// A time line above the first message and wherever five minutes pass between messages.
    private func showsTime(at index: Int, in messages: [ChatMessage]) -> Bool {
        guard index > 0, let time = messages[index].time, let previous = messages[index - 1].time else { return true }
        return time.timeIntervalSince(previous) > 5 * 60
    }
}

/// One message, on the right for messages the signed-in user sent.
/// Clicking an image or shared note card opens the shared-content viewer.
struct MessageBubble: View {
    let message: ChatMessage
    let isMine: Bool
    let author: Author
    let open: () -> Void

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

                if message.content.isShared {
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
            Text(text)
                .multilineTextAlignment(.leading)
                .textSelection(.enabled)
        case .image(let url):
            RemoteImage(url: url, contentMode: .fit)
                .frame(maxWidth: 260, maxHeight: 260)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        case .card(let card):
            HStack(spacing: 12) {
                if let imageURL = card.imageURL {
                    RemoteImage(url: imageURL, contentMode: .fill)
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(card.title.isEmpty ? "[卡片]" : card.title)
                        .font(.callout.weight(.medium))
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
            .liquidGlass(
                RoundedRectangle(cornerRadius: 16, style: .continuous),
                tint: isMine ? Color.accentColor : nil,
                interactive: interactive
            )
            .scaleEffect(interactive && isHovered ? 1.015 : 1)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { if interactive { isHovered = $0 } }
    }
}
