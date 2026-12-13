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
                        .font(.headline)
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

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        header

                        Divider()

                        if model.notes.items.isEmpty, let error = model.notes.error {
                            ErrorView(message: error) { await model.notes.retry() }
                        } else if model.notes.items.isEmpty, !model.notes.isLoading {
                            Text("还没有发布笔记")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 48)
                        }

                        LazyVGrid(columns: columns, spacing: 18) {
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

                        if model.notes.isLoading {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                        }
                    }
                    .padding(24)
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
        HStack(alignment: .top, spacing: 24) {
            AvatarView(
                author: Author(id: author.id, nickname: model.profile?.nickname ?? author.nickname,
                               avatarURL: model.profile?.avatarURL ?? author.avatarURL),
                size: 96
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    Text(model.profile?.nickname ?? author.nickname)
                        .font(.title2.bold())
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
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    if !profile.bio.isEmpty {
                        Text(profile.bio)
                            .font(.callout)
                            .lineLimit(4)
                            .textSelection(.enabled)
                    }
                    HStack(spacing: 24) {
                        ForEach(profile.stats, id: \.self) { stat in
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(stat.count).font(.headline)
                                Text(stat.name).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.top, 2)
                } else if let error = model.loadError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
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
            .font(.callout.weight(.semibold))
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
