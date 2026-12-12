//
//  NoteCard.swift
//  Schwarznote
//

import AppKit
import SwiftUI

/// One note in the grid: cover, title, author and an interactive like button.
/// Clicking the cover/title/author opens the note; clicking the heart toggles like directly.
struct NoteCard: View {
    let note: Note
    var onOpen: (() -> Void)? = nil
    var onToggleLike: (() -> Void)? = nil

    @State private var isCardHovered = false
    @State private var isLikeHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                onOpen?()
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear
                        .aspectRatio(3.0 / 4.0, contentMode: .fit)
                        .overlay { NoteCover(note: note) }
                        .clipped()
                        .overlay(alignment: .topTrailing) {
                            if note.isVideo {
                                Image(systemName: "play.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 26, height: 26)
                                    .liquidGlass(Circle(), clear: true)
                                    .padding(10)
                            }
                        }

                    Text(note.title.isEmpty ? "无标题" : note.title)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(note.title.isEmpty ? .secondary : .primary)
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.top, 10)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 6) {
                Button {
                    onOpen?()
                } label: {
                    HStack(spacing: 6) {
                        AvatarView(author: note.author, size: 20)
                        Text(note.author.nickname)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if let onToggleLike {
                    Button(action: onToggleLike) {
                        likeLabel
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .contentShape(Capsule())
                            .liquidGlass(
                                Capsule(),
                                tint: note.liked ? Color.accentColor.opacity(0.2) : nil,
                                interactive: true
                            )
                    }
                    .buttonStyle(.plain)
                    .onHover { isLikeHovered = $0 }
                    .help(note.liked ? "取消点赞" : "点赞")
                } else {
                    likeLabel
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 10)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .liquidGlass(RoundedRectangle(cornerRadius: 14, style: .continuous), interactive: true)
        .shadow(
            color: .black.opacity(isCardHovered ? 0.16 : 0.06),
            radius: isCardHovered ? 12 : 4,
            y: isCardHovered ? 4 : 2
        )
        .scaleEffect(isCardHovered ? 1.012 : 1)
        .animation(.easeOut(duration: 0.15), value: isCardHovered)
        .onHover { isCardHovered = $0 }
    }

    private var likeLabel: some View {
        HStack(spacing: 4) {
            Image(systemName: note.liked ? "heart.fill" : "heart")
                .font(.caption)
                .foregroundStyle(note.liked ? Color.accentColor : .secondary)
            Text(note.likes)
                .font(.caption)
                .foregroundStyle(note.liked ? Color.accentColor : .secondary)
                .monospacedDigit()
        }
        .animation(.easeOut(duration: 0.15), value: note.liked)
    }
}

/// Interactive desktop button style for card-like buttons (live cards, user search cards).
struct NoteCardButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .shadow(
                color: .black.opacity(isHovered ? 0.16 : 0.06),
                radius: isHovered ? 12 : 4,
                y: isHovered ? 4 : 2
            )
            .scaleEffect(configuration.isPressed ? 0.985 : (isHovered ? 1.012 : 1))
            .animation(.easeOut(duration: 0.15), value: isHovered)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .onHover { isHovered = $0 }
    }
}

/// Cover image, with a tinted placeholder while it loads.
struct NoteCover: View {
    let note: Note

    var body: some View {
        if let url = note.coverURL {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                placeholder
            }
            .clipped()
        } else {
            placeholder
        }
    }

    /// Stable tint per note while the cover loads.
    private var hue: Double {
        Double(note.id.unicodeScalars.reduce(0) { $0 &+ Int($1.value) } % 360) / 360
    }

    private var placeholder: some View {
        LinearGradient(
            colors: [
                Color(hue: hue, saturation: 0.35, brightness: 0.85),
                Color(hue: hue, saturation: 0.55, brightness: 0.6),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay {
            Image(systemName: "photo")
                .font(.title)
                .foregroundStyle(.white.opacity(0.5))
        }
    }
}

struct AvatarView: View {
    let author: Author
    let size: CGFloat

    var body: some View {
        Group {
            if let url = author.avatarURL {
                AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { fallback }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private var fallback: some View {
        Circle()
            .fill(Color(hue: Double(abs(author.id.hashValue) % 360) / 360, saturation: 0.3, brightness: 0.8))
            .overlay {
                Text(String(author.nickname.prefix(1)))
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(.white)
            }
    }
}
