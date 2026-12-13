//
//  UserProfileView.swift
//  Schwarznote
//

import AppKit
import SwiftUI

/// Someone's profile, opened from a note or user search: avatar, bio, counts and follow button
/// on top, their notes in an adaptive grid below.
struct UserProfileView: View {
    @Environment(AuthModel.self) private var auth
    @Environment(AppearanceSettings.self) private var appearance
    @Environment(\.dismiss) private var dismiss
    let model: UserProfileModel
    @State private var selectedNote: Note?

    private let columns = [GridItem(.adaptive(minimum: 185, maximum: 240), spacing: 16)]

    var body: some View {
        SecondaryPageContainer(item: selectedNote, hidesTopBar: false) {
            VStack(spacing: 0) {
                HStack {
                    Text(model.profile?.nickname ?? author.nickname)
                        .appFont(.headline)
                    Spacer()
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

                Divider()

                GeometryReader { geo in
                    ScrollView {
                        VStack(alignment: .center, spacing: 24) {
                            header
                                .frame(maxWidth: 920)

                            Divider()

                            if model.notes.items.isEmpty, let error = model.notes.error {
                                ErrorView(message: error) { await model.notes.retry() }
                            } else if model.notes.items.isEmpty, !model.notes.isLoading {
                                Text("还没有发布笔记")
                                    .appFont(.callout)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 48)
                            }

                            if !model.notes.items.isEmpty {
                                let available = max(geo.size.width - 48, 240)
                                let spacing: CGFloat = 16
                                let idealCardWidth: CGFloat = 210
                                let maxCols = max(1, Int((available + spacing) / (idealCardWidth + spacing)))
                                let colCount = min(model.notes.items.count, maxCols)
                                let cardWidth = min(
                                    240,
                                    max(185, (available - CGFloat(maxCols - 1) * spacing) / CGFloat(maxCols))
                                )
                                let gridCols = Array(repeating: GridItem(.fixed(cardWidth), spacing: spacing), count: colCount)

                                LazyVGrid(columns: gridCols, alignment: .center, spacing: 18) {
                                    ForEach(model.notes.items) { note in
                                        NoteCard(
                                            note: note,
                                            onOpen: { selectedNote = note },
                                            onToggleLike: {
                                                guard auth.isLoggedIn else {
                                                    model.actionError = "请先在“我”页面登录账号"
                                                    return
                                                }
                                                let client = auth.client
                                                Task {
                                                    if let error = await model.notes.toggleLike(of: note, client: client) {
                                                        model.actionError = error
                                                    }
                                                }
                                            }
                                        )
                                        .task { await model.notes.loadMoreIfNeeded(current: note) }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .center)
                            }

                            if model.notes.isLoading {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 16)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(24)
                    }
                }
            }
        } detail: { note in
            NoteDetailView(
                note: note,
                xsecSource: "pc_user",
                onBack: { selectedNote = nil },
                onLikeChange: { liked, likes in
                    model.notes.update(note.id) {
                        $0.liked = liked
                        $0.likes = likes
                    }
                }
            )
        }
        .frame(minWidth: 880, idealWidth: 1020, minHeight: 620, idealHeight: 720)
        .background(appearance.backgroundColor)
        .dismissSheetOnOutsideClick { dismiss() }
        .task { await model.load(client: auth.client) }
        .alert("操作失败", isPresented: Binding(
            get: { model.actionError != nil },
            set: { if !$0 { model.actionError = nil } }
        )) {
            Button("好") {}
        } message: {
            Text(model.actionError ?? "")
        }
    }

    private var author: Author { model.author }

    private var header: some View {
        let bannerURL = model.bannerURL
        let hasBg = bannerURL != nil

        return VStack(alignment: .center, spacing: 12) {
            AvatarView(
                author: Author(id: author.id, nickname: model.profile?.nickname ?? author.nickname,
                               avatarURL: model.profile?.avatarURL ?? author.avatarURL),
                size: 88
            )
            .overlay(
                Circle()
                    .strokeBorder(hasBg ? Color.white.opacity(0.85) : Color.primary.opacity(0.08), lineWidth: 2)
            )
            .shadow(color: .black.opacity(0.16), radius: 8, y: 3)

            HStack(spacing: 12) {
                Text(model.profile?.nickname ?? author.nickname)
                    .appFont(.title2)
                    .foregroundStyle(hasBg ? .white : .primary)
                if author.id != auth.currentUser?.userId {
                    FollowButton(relation: model.relation, nickname: author.nickname) { following in
                        guard auth.isLoggedIn else {
                            model.actionError = "请先在“我”页面登录账号"
                            return
                        }
                        Task { await model.setFollowing(following, client: auth.client) }
                    }
                }
            }

            if let profile = model.profile {
                let ids = [profile.redID.map { "小红书号：\($0)" }, profile.ipLocation.map { "IP属地：\($0)" }]
                    .compactMap { $0 }
                if !ids.isEmpty {
                    Text(ids.joined(separator: "  ·  "))
                        .appFont(.caption)
                        .foregroundStyle(hasBg ? .white.opacity(0.86) : .secondary)
                        .textSelection(.enabled)
                }
                if !profile.bio.isEmpty {
                    Text(profile.bio)
                        .appFont(.callout)
                        .foregroundStyle(hasBg ? .white.opacity(0.94) : .primary)
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                        .frame(maxWidth: 620)
                        .textSelection(.enabled)
                }
                HStack(spacing: 28) {
                    ForEach(profile.stats, id: \.self) { stat in
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(stat.count)
                                .appFont(.headline)
                                .foregroundStyle(hasBg ? .white : .primary)
                            Text(stat.name)
                                .appFont(.callout)
                                .foregroundStyle(hasBg ? .white.opacity(0.82) : .secondary)
                        }
                    }
                }
                .padding(.top, 2)
            } else if let error = model.loadError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .appFont(.callout)
                    .foregroundStyle(hasBg ? .white.opacity(0.82) : .secondary)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(minHeight: 200)
        .background {
            if let bannerURL {
                CachedAsyncImage(url: bannerURL, maxPixelSize: 1400, contentMode: .fill) {
                    Color.primary.opacity(0.05)
                }
                .overlay(
                    LinearGradient(
                        colors: [.black.opacity(0.28), .black.opacity(0.62)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            } else {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                    )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// 关注 / 回关 when not following; 已关注 / 互相关注 when following, which asks before unfollowing.
struct FollowButton: View {
    let relation: FollowRelation
    let nickname: String
    /// Called with true to follow, false to unfollow.
    let onChange: (Bool) -> Void
    @State private var confirmingUnfollow = false

    var body: some View {
        Button {
            if relation.isFollowing {
                confirmingUnfollow = true
            } else {
                onChange(true)
            }
        } label: {
            Text(relation.title)
        }
        .buttonStyle(FollowStyle(isFollowing: relation.isFollowing))
        .confirmationDialog("不再关注\(nickname)？", isPresented: $confirmingUnfollow, titleVisibility: .visible) {
            Button("不再关注", role: .destructive) { onChange(false) }
            Button("取消", role: .cancel) {}
        }
    }
}

/// Native Liquid Glass follow pill: accent-tinted until followed, neutral glass when followed.
private struct FollowStyle: ButtonStyle {
    let isFollowing: Bool
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .appFont(.calloutMedium)
            .padding(.vertical, 6)
            .padding(.horizontal, 16)
            .foregroundStyle(isFollowing ? Color.secondary : Color.white)
            .contentShape(Capsule())
            .liquidGlass(
                Capsule(),
                tint: isFollowing ? nil : Color.accentColor,
                interactive: true
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { isHovered = $0 }
    }
}
