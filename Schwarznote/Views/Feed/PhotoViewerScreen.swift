//
//  PhotoViewerScreen.swift
//  Schwarznote
//

import SwiftUI

/// Full-size lightbox for a note's pictures. Supports arrow keys, Prev/Next buttons,
/// Live Photo replay, and Video playback. Escape closes it.
struct PhotoViewerScreen: View {
    let media: [MediaItem]
    let canSaveMedia: Bool
    let suggestedTitle: String

    @Environment(\.dismiss) private var dismiss
    @State private var index: Int
    @State private var playingLive = false
    @State private var video: PlayableVideo?
    @State private var showsChrome = true

    init(media: [MediaItem], startAt index: Int, canSaveMedia: Bool = true, suggestedTitle: String = "") {
        self.media = media
        self.canSaveMedia = canSaveMedia
        self.suggestedTitle = suggestedTitle
        _index = State(initialValue: min(max(index, 0), max(media.count - 1, 0)))
    }

    private var current: MediaItem? { media.isEmpty ? nil : media[index] }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            stage
        }
        .frame(minWidth: 920, idealWidth: 1120, minHeight: 640, idealHeight: 760)
        .overlay(alignment: .topTrailing) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .contentShape(Circle())
                    .liquidGlass(Circle(), interactive: true, clear: true)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .padding(18)
        }
        .overlay {
            if media.count > 1 {
                HStack {
                    if index > 0 {
                        Button { step(-1) } label: {
                            Image(systemName: "chevron.left")
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                                .liquidGlass(Circle(), interactive: true, clear: true)
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.leftArrow, modifiers: [])
                        .padding(.leading, 20)
                    }
                    Spacer()
                    if index < media.count - 1 {
                        Button { step(1) } label: {
                            Image(systemName: "chevron.right")
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                                .liquidGlass(Circle(), interactive: true, clear: true)
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.rightArrow, modifiers: [])
                        .padding(.trailing, 20)
                    }
                }
            }
        }
        .overlay(alignment: .bottom) { chrome }
        .dismissSheetOnOutsideClick { dismiss() }
        .onAppear { arrive() }
        .sheet(item: $video) { video in
            VideoPlayerScreen(url: video.url, canSaveMedia: canSaveMedia, suggestedTitle: suggestedTitle)
        }
    }

    @ViewBuilder
    private var stage: some View {
        if let current {
            ZStack {
                RemoteImage(url: current.imageURL, contentMode: .fit)
                if current.kind == .livePhoto, playingLive, let url = current.videoURL {
                    PlayOnceVideoView(url: url) { playingLive = false }
                        .aspectRatio(current.aspectRatio, contentMode: .fit)
                }
                if current.kind == .video {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 84))
                        .foregroundStyle(.white, .black.opacity(0.45))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
            .contentShape(Rectangle())
            .contextMenu {
                if !canSaveMedia {
                    Label("作者已设置禁止保存此内容", systemImage: "lock.fill")
                } else if current.kind == .video {
                    Button {
                        MediaSaver.saveVideo(urls: current.allVideoURLs, suggestedName: suggestedTitle)
                    } label: {
                        Label("保存视频…", systemImage: "square.and.arrow.down")
                    }
                } else {
                    Button {
                        MediaSaver.saveImage(url: current.imageURL, suggestedName: suggestedTitle)
                    } label: {
                        Label("保存图片…", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        MediaSaver.copyImage(url: current.imageURL)
                    } label: {
                        Label("拷贝图片", systemImage: "doc.on.doc")
                    }
                }
            }
            .onTapGesture { activate() }
            .id(index)
            .transition(.opacity)
        }
    }

    @ViewBuilder
    private var chrome: some View {
        if let current, showsChrome {
            HStack(spacing: 16) {
                if current.kind == .livePhoto {
                    Button {
                        playingLive = false
                        DispatchQueue.main.async { playingLive = true }
                    } label: {
                        Label("LIVE · 重播", systemImage: "livephoto")
                            .appFont(.captionBold)
                    }
                    .buttonStyle(.plain)
                }
                if media.count > 1 {
                    Text("\(index + 1) / \(media.count)")
                        .monospacedDigit()
                }
                let tip = hint(for: current)
                if !tip.isEmpty {
                    Text(tip)
                        .foregroundStyle(.secondary)
                }
            }
            .appFont(.callout)
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .liquidGlass(Capsule(), clear: true)
            .padding(.bottom, 24)
            .transition(.opacity)
        }
    }

    private func hint(for item: MediaItem) -> String {
        let move = media.count > 1 ? "← / → 切换" : nil
        let select: String? = switch item.kind {
        case .image: nil
        case .livePhoto: "点击重播实况"
        case .video: "点击播放视频"
        }
        return [move, select].compactMap { $0 }.joined(separator: " · ")
    }

    private func step(_ delta: Int) {
        let target = index + delta
        guard media.indices.contains(target) else { return }
        withAnimation(.easeInOut(duration: 0.2)) { index = target }
        arrive()
    }

    private func arrive() {
        playingLive = current?.kind == .livePhoto
        withAnimation { showsChrome = true }
        let shown = index
        Task {
            try? await Task.sleep(for: .seconds(3))
            if index == shown { withAnimation { showsChrome = false } }
        }
    }

    private func activate() {
        guard let current else { return }
        withAnimation { showsChrome = true }
        switch current.kind {
        case .image: break
        case .livePhoto:
            playingLive = false
            DispatchQueue.main.async { playingLive = true }
        case .video:
            video = current.videoURL.map(PlayableVideo.init)
        }
    }
}
