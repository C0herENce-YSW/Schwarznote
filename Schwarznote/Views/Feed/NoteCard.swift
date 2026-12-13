//
//  NoteCard.swift
//  Schwarznote
//

import AppKit
import SwiftUI

/// One note in the grid: cover, title, author and an interactive like button.
/// Uses downsampled CachedAsyncImage and lightweight GPU layers for locked 120Hz scrolling.
struct NoteCard: View {
    let note: Note
    var onOpen: (() -> Void)? = nil
    var onToggleLike: (() -> Void)? = nil

    @State private var isCardHovered = false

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
                                    .background(Color.black.opacity(0.45), in: Circle())
                                    .padding(10)
                            }
                        }

                    Text(note.title.isEmpty ? "无标题" : note.title)
                        .appFont(.callout)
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
                            .appFont(.caption)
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
                            .background(
                                Capsule().fill(note.liked ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05))
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(note.liked ? "取消点赞" : "点赞")
                } else {
                    likeLabel
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 10)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.76))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(isCardHovered ? 0.2 : 0.08), lineWidth: 1)
        )
        .compositingGroup()
        .onHover { isCardHovered = $0 }
    }

    private var likeLabel: some View {
        HStack(spacing: 4) {
            Image(systemName: note.liked ? "heart.fill" : "heart")
                .font(.caption)
                .foregroundStyle(note.liked ? Color.accentColor : .secondary)
            Text(note.likes)
                .appFont(.caption)
                .foregroundStyle(note.liked ? Color.accentColor : .secondary)
                .monospacedDigit()
        }
    }
}

/// Lightweight interactive desktop button style for scrolling cards (zero shadow/layout jank at 120Hz).
struct NoteCardButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(isHovered ? 0.2 : 0), lineWidth: 1)
                    .allowsHitTesting(false)
            )
            .opacity(configuration.isPressed ? 0.88 : 1)
            .onHover { isHovered = $0 }
    }
}

/// Cover image with off-main-thread downsampling cache and tinted placeholder while loading.
struct NoteCover: View {
    let note: Note

    var body: some View {
        if let url = note.coverURL {
            CachedAsyncImage(url: url, maxPixelSize: 520, contentMode: .fill) {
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
                CachedAsyncImage(url: url, maxPixelSize: max(Int(size * 2), 64), contentMode: .fill) {
                    fallback
                }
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
