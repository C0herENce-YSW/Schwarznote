//
//  ShareNotePopover.swift
//  Schwarznote
//
//  "分享至" popover matching the width of the note detail right column (420pt):
//  - Top 4-column grid of recent chat friends; clicking an avatar selects it and reveals "发送"
//  - Clicking "发送" delivers the note directly to their DM in the background
//  - Bottom 2 circular actions: 复制链接, 扫码分享
//

import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

struct ShareNotePopover: View {
    let noteURL: URL
    var sharedComment: (authorName: String, content: String)? = nil
    let onCopyLink: () -> Void
    let onDismiss: () -> Void

    enum Screen { case main, qr }

    @Environment(AuthModel.self) private var auth
    @State private var screen = Screen.main
    @State private var friends: [Chat] = []
    @State private var selectedIDs: Set<String> = []
    @State private var noteMessage = ""
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var isSending = false
    @State private var sendError: String?
    @State private var sentSuccess = false
    @State private var copied = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 4)

    private var selectedFriends: [Chat] {
        friends.filter { selectedIDs.contains($0.id) }
    }

    var body: some View {
        Group {
            switch screen {
            case .main: mainView
            case .qr: qrView
            }
        }
        .frame(maxWidth: .infinity)
        .liquidGlass(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.22), radius: 20, y: 8)
        .task { await loadFriends() }
    }

    // MARK: - Main "分享至" View

    private var mainView: some View {
        VStack(spacing: 16) {
            Text(sharedComment == nil ? "分享至" : "分享评论至")
                .appFont(.headline)
                .padding(.top, 16)

            if let sharedComment {
                VStack(alignment: .leading, spacing: 3) {
                    Text("@\(sharedComment.authorName) 的评论")
                        .appFont(.caption2)
                        .foregroundStyle(.secondary)
                    Text(sharedComment.content)
                        .appFont(.caption)
                        .lineLimit(2)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
                .padding(.horizontal, 20)
            }

            Group {
                if !auth.isLoggedIn {
                    Text("登录后可分享给私信好友")
                        .appFont(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 24)
                } else if isLoading && friends.isEmpty {
                    ProgressView()
                        .padding(.vertical, 28)
                } else if friends.isEmpty {
                    VStack(spacing: 6) {
                        Text(loadError ?? "暂无最近联系好友")
                            .appFont(.caption)
                            .foregroundStyle(.secondary)
                        if loadError != nil {
                            Button("重试") { Task { await loadFriends() } }
                                .buttonStyle(.link)
                                .appFont(.caption)
                        }
                    }
                    .padding(.vertical, 22)
                } else {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(friends.prefix(12)) { chat in
                            FriendShareCell(
                                user: chat.user,
                                isSelected: selectedIDs.contains(chat.id)
                            ) {
                                toggleSelection(chat)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }

            Divider()
                .padding(.horizontal, 20)

            if !selectedIDs.isEmpty {
                sendBar
            } else {
                bottomActions
            }
        }
    }

    // MARK: - Inline Send Bar (appears immediately when an avatar is clicked)

    private var sendBar: some View {
        VStack(spacing: 10) {
            TextField("顺便说点什么（可选）…", text: $noteMessage)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .liquidGlass(Capsule(), interactive: true)
                .onSubmit { Task { await sendToSelected() } }
                .disabled(isSending)

            if let sendError {
                Text(sendError)
                    .appFont(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            GlassContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button("取消") {
                        withAnimation(.easeOut(duration: 0.15)) {
                            selectedIDs.removeAll()
                            sendError = nil
                        }
                    }
                    .liquidGlassButton()
                    .disabled(isSending)

                    Button {
                        Task { await sendToSelected() }
                    } label: {
                        HStack(spacing: 6) {
                            if isSending {
                                ProgressView()
                                    .controlSize(.small)
                                Text("正在发送…")
                            } else if sentSuccess {
                                Image(systemName: "checkmark")
                                Text("已发送")
                            } else {
                                let label = selectedIDs.count == 1
                                    ? "发送给 \(selectedFriends.first?.user.nickname ?? "好友")"
                                    : "发送给 \(selectedIDs.count) 位好友"
                                Text(label)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .liquidGlassButton(prominent: true)
                    .tint(sentSuccess ? .green : Color.accentColor)
                    .disabled(isSending || sentSuccess)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    // MARK: - Bottom 2 Circular Actions

    private var bottomActions: some View {
        GlassContainer(spacing: 16) {
            HStack(spacing: 0) {
                ShareCircleAction(
                    title: copied ? "已复制" : "复制链接",
                    systemImage: copied ? "checkmark" : "link",
                    tint: copied ? .green : .primary
                ) {
                    onCopyLink()
                    withAnimation { copied = true }
                    Task {
                        try? await Task.sleep(for: .seconds(1.8))
                        withAnimation { copied = false }
                    }
                }

                ShareCircleAction(
                    title: "扫码分享",
                    systemImage: "qrcode",
                    tint: .primary
                ) {
                    withAnimation(.easeInOut(duration: 0.18)) { screen = .qr }
                }
            }
        }
        .padding(.horizontal, 40)
        .padding(.bottom, 18)
    }

    // MARK: - QR Code View ("扫码分享")

    private var qrView: some View {
        VStack(spacing: 14) {
            HStack {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { screen = .main }
                } label: {
                    Label("返回", systemImage: "chevron.left")
                        .appFont(.callout)
                }
                .liquidGlassButton()
                .controlSize(.small)
                Spacer()
                Text("扫码分享")
                    .appFont(.headline)
                Spacer()
                Label("返回", systemImage: "chevron.left")
                    .appFont(.callout)
                    .opacity(0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)

            NoteQRCodeView(content: noteURL.absoluteString)
                .frame(width: 210, height: 210)
                .padding(14)
                .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.08), radius: 8, y: 2)

            Text("打开手机小红书扫码查看笔记")
                .appFont(.caption)
                .foregroundStyle(.secondary)
                .padding(.bottom, 18)
        }
    }

    // MARK: - Actions

    private func toggleSelection(_ chat: Chat) {
        sendError = nil
        withAnimation(.easeOut(duration: 0.15)) {
            if selectedIDs.contains(chat.id) {
                selectedIDs.remove(chat.id)
            } else {
                selectedIDs.insert(chat.id)
            }
        }
    }

    private func loadFriends() async {
        guard auth.isLoggedIn, friends.isEmpty else { return }
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            let page = try await auth.client.chats(cursor: "")
            friends = page.items.filter { !$0.isOfficial }
        } catch {
            loadError = "好友列表加载失败"
        }
    }

    private func sendToSelected() async {
        let targets = selectedFriends
        guard !targets.isEmpty, !isSending else { return }
        isSending = true
        sendError = nil
        do {
            if let sharedComment {
                let extra = noteMessage.trimmingCharacters(in: .whitespacesAndNewlines)
                let base = "分享 @\(sharedComment.authorName) 的评论：「\(sharedComment.content)」\n\(noteURL.absoluteString)"
                let payloadText = extra.isEmpty ? base : "\(base)\n\(extra)"
                for chat in targets {
                    try await WebChatSender.shared.sendText(payloadText, to: chat, region: auth.region)
                }
            } else {
                try await WebNoteSharer.shared.share(noteURL: noteURL, to: targets, message: noteMessage)
            }
            isSending = false
            withAnimation { sentSuccess = true }
            try? await Task.sleep(for: .seconds(1.0))
            onDismiss()
        } catch {
            isSending = false
            sendError = error.localizedDescription
        }
    }
}

private struct FriendShareCell: View {
    let user: Author
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                AvatarView(author: user, size: 54)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                isSelected ? Color.accentColor : (isHovered ? Color.accentColor.opacity(0.5) : Color.clear),
                                lineWidth: 2.5
                            )
                    )
                    .overlay(alignment: .bottomTrailing) {
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(.white, Color.accentColor)
                                .offset(x: 2, y: 2)
                        }
                    }
                    .scaleEffect(isHovered ? 1.04 : 1)
                Text(user.nickname)
                    .appFont(.caption)
                    .foregroundStyle(isSelected ? Color.accentColor : .primary)
                    .fontWeight(isSelected ? .medium : .regular)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(height: 30, alignment: .top)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .animation(.easeOut(duration: 0.12), value: isSelected)
        .onHover { isHovered = $0 }
    }
}

private struct ShareCircleAction: View {
    let title: String
    let systemImage: String
    let tint: Color
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(tint)
                    .frame(width: 50, height: 50)
                    .liquidGlass(Circle(), tint: tint == .green ? .green.opacity(0.22) : nil, interactive: true)
                    .scaleEffect(isHovered ? 1.05 : 1)
                Text(title)
                    .appFont(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .onHover { isHovered = $0 }
    }
}

/// Crisp QR code image rendered via CoreImage.
private struct NoteQRCodeView: View {
    let content: String

    private static let context = CIContext()

    var body: some View {
        if let cgImage = makeImage(from: content) {
            Image(decorative: cgImage, scale: 1)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "qrcode")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.secondary)
        }
    }

    private func makeImage(from string: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        return Self.context.createCGImage(scaled, from: scaled.extent)
    }
}
