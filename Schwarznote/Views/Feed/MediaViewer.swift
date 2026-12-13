//
//  MediaViewer.swift
//  Schwarznote
//

import AppKit
import AVFoundation
import AVKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Media Saver (Right-click Save Image / Copy Image / Save Video)

@MainActor
enum MediaSaver {
    private static func sanitizedBaseName(_ raw: String, fallback: String) -> String {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\n", with: " ")
        let prefix = String(cleaned.prefix(40)).trimmingCharacters(in: .whitespacesAndNewlines)
        return prefix.isEmpty ? fallback : prefix
    }

    private static func fetchData(from url: URL) async throws -> Data {
        if url.isFileURL {
            return try Data(contentsOf: url)
        }
        var request = URLRequest(url: url)
        request.setValue(WebPage.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://www.xiaohongshu.com/", forHTTPHeaderField: "Referer")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }

    static func saveImage(url: URL?, suggestedName: String = "") {
        guard let url else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.jpeg, .png]
        panel.nameFieldStringValue = sanitizedBaseName(suggestedName, fallback: "Schwarznote-Image") + ".jpg"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        Task {
            do {
                let raw = try await fetchData(from: url)
                let outputData: Data
                if destination.pathExtension.lowercased() == "png",
                   let nsImg = NSImage(data: raw),
                   let tiff = nsImg.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:])
                {
                    outputData = png
                } else if let nsImg = NSImage(data: raw),
                          let tiff = nsImg.tiffRepresentation,
                          let rep = NSBitmapImageRep(data: tiff),
                          let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.94])
                {
                    outputData = jpg
                } else {
                    outputData = raw
                }
                try outputData.write(to: destination, options: .atomic)
            } catch {
                presentError("保存图片失败：\(error.localizedDescription)")
            }
        }
    }

    static func copyImage(url: URL?) {
        guard let url else { return }
        Task {
            if let raw = try? await fetchData(from: url), let image = NSImage(data: raw) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([image])
            }
        }
    }

    static func saveVideo(urls: [URL], suggestedName: String = "") {
        guard !urls.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = sanitizedBaseName(suggestedName, fallback: "Schwarznote-Video") + ".mp4"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        Task {
            var lastError: Error?
            for url in urls {
                do {
                    let data = try await fetchData(from: url)
                    try data.write(to: destination, options: .atomic)
                    return
                } catch {
                    lastError = error
                }
            }
            if let lastError {
                presentError("保存视频失败：\(lastError.localizedDescription)")
            }
        }
    }

    private static func presentError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "保存失败"
        alert.informativeText = message
        alert.runModal()
    }
}

/// Left side of a note: inline video player for video notes, or image / live photo stage
/// with prev/next arrows, clickable thumbnail strip, right-click save (respecting author permission),
/// and zoom lightbox.
struct MediaViewer: View {
    let media: [MediaItem]
    let canSaveMedia: Bool
    let suggestedTitle: String
    private let controlledIndex: Binding<Int>?
    private let fullScreenRequest: Binding<Bool>?

    @State private var ownIndex = 0
    @State private var playingLive = false
    @State private var fullScreenVideo: PlayableVideo?
    @State private var fullScreenPhoto: PhotoPage?
    @State private var isHoveringStage = false
    @State private var isHoveringIndicator = false

    init(media: [MediaItem], canSaveMedia: Bool = true, suggestedTitle: String = "") {
        self.media = media
        self.canSaveMedia = canSaveMedia
        self.suggestedTitle = suggestedTitle
        controlledIndex = nil
        fullScreenRequest = nil
    }

    init(
        media: [MediaItem],
        index: Binding<Int>,
        fullScreenRequest: Binding<Bool>,
        canSaveMedia: Bool = true,
        suggestedTitle: String = ""
    ) {
        self.media = media
        self.canSaveMedia = canSaveMedia
        self.suggestedTitle = suggestedTitle
        self.controlledIndex = index
        self.fullScreenRequest = fullScreenRequest
    }

    private var index: Int {
        get { controlledIndex?.wrappedValue ?? ownIndex }
        nonmutating set {
            if let controlledIndex { controlledIndex.wrappedValue = newValue } else { ownIndex = newValue }
        }
    }

    private var current: MediaItem? {
        media.isEmpty ? nil : media[min(max(index, 0), media.count - 1)]
    }

    var body: some View {
        VStack(spacing: 12) {
            stage
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if media.count > 1 {
                thumbnailStrip
            }
        }
        .padding(.vertical, 16)
        .background(Color(white: 0.08))
        .onChange(of: media) {
            index = 0
            playingLive = media.first?.kind == .livePhoto
        }
        .onChange(of: index) { _, newIndex in
            guard media.indices.contains(newIndex) else { return }
            playingLive = media[newIndex].kind == .livePhoto
        }
        .onChange(of: fullScreenRequest?.wrappedValue ?? false) { _, requested in
            guard requested, let current else { return }
            fullScreenRequest?.wrappedValue = false
            activate(current)
        }
        .sheet(item: $fullScreenVideo) { video in
            VideoPlayerScreen(url: video.url, canSaveMedia: canSaveMedia, suggestedTitle: suggestedTitle)
        }
        .sheet(item: $fullScreenPhoto) { page in
            PhotoViewerScreen(media: media, startAt: page.index, canSaveMedia: canSaveMedia, suggestedTitle: suggestedTitle)
        }
    }

    @ViewBuilder
    private var stage: some View {
        if let current {
            if current.kind == .video, !current.allVideoURLs.isEmpty {
                InlineVideoPlayerView(urls: current.allVideoURLs)
                    .id(current.allVideoURLs)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contextMenu {
                        mediaContextMenu(for: current)
                    }
            } else {
                ZStack {
                    RemoteImage(url: current.imageURL, contentMode: .fit)
                    if current.kind == .livePhoto, playingLive, let url = current.videoURL {
                        PlayOnceVideoView(url: url) { playingLive = false }
                            .aspectRatio(current.aspectRatio, contentMode: .fit)
                    }
                }
                .contentShape(Rectangle())
                .contextMenu {
                    mediaContextMenu(for: current)
                }
                .overlay(alignment: .topLeading) { badge(for: current) }
                .overlay(alignment: .topTrailing) { stageIndicator(for: current) }
                .overlay {
                    if media.count > 1 {
                        navigationArrows
                    }
                }
                .onHover { isHoveringStage = $0 }
            }
        }
    }

    @ViewBuilder
    private func mediaContextMenu(for item: MediaItem) -> some View {
        if !canSaveMedia {
            Label("作者已设置禁止保存此内容", systemImage: "lock.fill")
        } else {
            switch item.kind {
            case .video:
                Button {
                    MediaSaver.saveVideo(urls: item.allVideoURLs, suggestedName: suggestedTitle)
                } label: {
                    Label("保存视频…", systemImage: "square.and.arrow.down")
                }
                if let cover = item.imageURL {
                    Button {
                        MediaSaver.saveImage(url: cover, suggestedName: suggestedTitle)
                    } label: {
                        Label("保存视频封面…", systemImage: "photo")
                    }
                }
            case .livePhoto:
                Button {
                    MediaSaver.saveImage(url: item.imageURL, suggestedName: suggestedTitle)
                } label: {
                    Label("保存图片…", systemImage: "square.and.arrow.down")
                }
                Button {
                    MediaSaver.copyImage(url: item.imageURL)
                } label: {
                    Label("拷贝图片", systemImage: "doc.on.doc")
                }
                if !item.allVideoURLs.isEmpty {
                    Button {
                        MediaSaver.saveVideo(urls: item.allVideoURLs, suggestedName: suggestedTitle)
                    } label: {
                        Label("保存实况视频…", systemImage: "livephoto")
                    }
                }
            case .image:
                Button {
                    MediaSaver.saveImage(url: item.imageURL, suggestedName: suggestedTitle)
                } label: {
                    Label("保存图片…", systemImage: "square.and.arrow.down")
                }
                Button {
                    MediaSaver.copyImage(url: item.imageURL)
                } label: {
                    Label("拷贝图片", systemImage: "doc.on.doc")
                }
            }
        }
    }

    private var navigationArrows: some View {
        HStack {
            if index > 0 {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { index -= 1 }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                        .frame(width: 38, height: 38)
                        .contentShape(Circle())
                        .liquidGlass(Circle(), tint: Color.black.opacity(0.45), interactive: true)
                }
                .buttonStyle(.plain)
                .padding(.leading, 14)
            }
            Spacer()
            if index < media.count - 1 {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { index += 1 }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                        .frame(width: 38, height: 38)
                        .contentShape(Circle())
                        .liquidGlass(Circle(), tint: Color.black.opacity(0.45), interactive: true)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 14)
            }
        }
        .opacity(isHoveringStage ? 1 : 0.65)
        .animation(.easeOut(duration: 0.15), value: isHoveringStage)
    }

    @ViewBuilder
    private func stageIndicator(for item: MediaItem) -> some View {
        GlassContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    activate(item)
                } label: {
                    ZStack {
                        Text("\(index + 1) / \(media.count)")
                            .appFont(.captionBold).monospacedDigit()
                            .opacity(isHoveringIndicator ? 0 : 1)

                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.caption.weight(.semibold))
                            .opacity(isHoveringIndicator ? 1 : 0)
                            .scaleEffect(isHoveringIndicator ? 1 : 0.75)
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frame(minWidth: 50)
                    .contentShape(Capsule())
                    .liquidGlass(Capsule(), tint: Color.black.opacity(0.48), interactive: true)
                    .animation(.snappy(duration: 0.18), value: isHoveringIndicator)
                }
                .buttonStyle(.plain)
                .onHover { isHoveringIndicator = $0 }
                .help("放大查看图片")

                if item.kind == .livePhoto {
                    Button {
                        playingLive = false
                        DispatchQueue.main.async { playingLive = true }
                    } label: {
                        Image(systemName: "livephoto.play")
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                            .padding(7)
                            .contentShape(Circle())
                            .liquidGlass(Circle(), tint: Color.black.opacity(0.48), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .help("重播实况")
                }
            }
        }
        .padding(14)
    }

    private var thumbnailStrip: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(media.enumerated()), id: \.element.id) { offset, item in
                        let isCurrent = offset == index
                        Button {
                            withAnimation(.easeOut(duration: 0.18)) { index = offset }
                        } label: {
                            RemoteImage(url: item.imageURL, contentMode: .fill)
                                .frame(width: 54, height: 72)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(isCurrent ? Color.white : Color.clear, lineWidth: 2.5)
                                }
                                .opacity(isCurrent ? 1 : 0.55)
                        }
                        .buttonStyle(.plain)
                        .id(item.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
            .onChange(of: index) {
                withAnimation(.easeOut(duration: 0.2)) {
                    scroll.scrollTo(current?.id, anchor: .center)
                }
            }
        }
    }

    @ViewBuilder
    private func badge(for item: MediaItem) -> some View {
        if item.kind == .livePhoto {
            Label("LIVE", systemImage: "livephoto")
                .appFont(.custom(size: 10.5, bold: true))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .liquidGlass(Capsule(), tint: Color.black.opacity(0.48))
                .padding(.top, 36)
                .padding(.leading, 14)
        }
    }

    private func activate(_ item: MediaItem) {
        index = media.firstIndex(of: item) ?? index
        switch item.kind {
        case .image, .livePhoto: fullScreenPhoto = PhotoPage(index: index)
        case .video: fullScreenVideo = item.videoURL.map(PlayableVideo.init)
        }
    }
}

/// Creates an AVPlayer configured with desktop Safari headers so Xiaohongshu CDN streams load cleanly.
@MainActor
func makeXHSAVPlayer(url: URL) -> AVPlayer {
    let headers = [
        "User-Agent": WebPage.userAgent,
        "Referer": "https://www.xiaohongshu.com/",
    ]
    let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
    return AVPlayer(playerItem: AVPlayerItem(asset: asset))
}

/// Inline macOS video player with native AVKit transport controls, automatic fallback URL switching,
/// and seamless looping playback.
private struct InlineVideoPlayerView: View {
    let urls: [URL]
    @State private var currentIndex = 0
    @State private var player: AVPlayer?
    @State private var endObserver: NSObjectProtocol?
    @State private var statusObservation: NSKeyValueObservation?
    @State private var loadError: String?

    var body: some View {
        ZStack {
            VideoPlayer(player: player)

            if let loadError {
                VStack(spacing: 12) {
                    Image(systemName: "video.slash")
                        .font(.title)
                        .foregroundStyle(.white.opacity(0.8))
                    Text(loadError)
                        .appFont(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                    Button("重试播放") {
                        currentIndex = 0
                        startPlayback(at: 0)
                    }
                    .liquidGlassButton(prominent: true)
                    .controlSize(.small)
                }
                .padding(20)
                .liquidGlass(RoundedRectangle(cornerRadius: 16, style: .continuous), clear: true)
            }
        }
        .onAppear {
            currentIndex = 0
            startPlayback(at: 0)
        }
        .onDisappear {
            tearDownPlayer()
        }
    }

    private func startPlayback(at index: Int) {
        tearDownPlayer()
        guard urls.indices.contains(index) else {
            loadError = "视频流暂时无法播放"
            return
        }
        loadError = nil
        let p = makeXHSAVPlayer(url: urls[index])
        player = p

        if let item = p.currentItem {
            statusObservation = item.observe(\.status, options: [.new]) { item, _ in
                if item.status == .failed {
                    Task { @MainActor in
                        let next = index + 1
                        if urls.indices.contains(next) {
                            currentIndex = next
                            startPlayback(at: next)
                        } else {
                            loadError = item.error?.localizedDescription ?? "视频加载失败"
                        }
                    }
                }
            }

            endObserver = NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification,
                object: item,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    p.seek(to: .zero)
                    p.play()
                }
            }
        }
        p.play()
    }

    private func tearDownPlayer() {
        statusObservation?.invalidate()
        statusObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        player?.pause()
        player = nil
    }
}

/// Which picture to open full screen; drives `sheet(item:)`.
struct PhotoPage: Identifiable {
    let index: Int
    var id: Int { index }
}

/// Wraps a URL so it can drive `sheet(item:)`.
struct PlayableVideo: Identifiable {
    let url: URL
    var id: URL { url }
}

/// AsyncImage with a neutral placeholder and a broken-image icon on failure.
struct RemoteImage: View {
    let url: URL?
    let contentMode: ContentMode

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().aspectRatio(contentMode: contentMode)
            case .failure:
                Color.white.opacity(0.06)
                    .overlay { Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary) }
            default:
                Color.white.opacity(0.06).overlay { ProgressView() }
            }
        }
        .clipped()
    }
}

/// Plays a video once without controls (the motion part of a live photo), native on macOS.
struct PlayOnceVideoView: NSViewRepresentable {
    let url: URL
    let onFinish: () -> Void

    final class PlayerView: NSView {
        let playerLayer = AVPlayerLayer()
        nonisolated(unsafe) var observer: NSObjectProtocol?

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.addSublayer(playerLayer)
        }

        required init?(coder: NSCoder) { nil }

        override func layout() {
            super.layout()
            playerLayer.frame = bounds
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }

    func makeNSView(context: Context) -> PlayerView {
        let view = PlayerView()
        let player = makeXHSAVPlayer(url: url)
        player.isMuted = true
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        let onFinish = onFinish
        view.observer = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: player.currentItem, queue: .main
        ) { _ in
            MainActor.assumeIsolated { onFinish() }
        }
        player.play()
        return view
    }

    func updateNSView(_ view: PlayerView, context: Context) {}

    static func dismantleNSView(_ view: PlayerView, coordinator: ()) {
        view.playerLayer.player?.pause()
    }
}

/// Modal video player with macOS AVKit controls, right-click save, and click-outside/Escape to close.
struct VideoPlayerScreen: View {
    let url: URL
    var canSaveMedia: Bool = true
    var suggestedTitle: String = ""
    @Environment(ShortcutCenter.self) private var shortcuts
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VideoPlayer(player: player)
                .frame(minWidth: 880, idealWidth: 1024, minHeight: 560, idealHeight: 640)
                .contextMenu {
                    if canSaveMedia {
                        Button {
                            MediaSaver.saveVideo(urls: [url], suggestedName: suggestedTitle)
                        } label: {
                            Label("保存视频…", systemImage: "square.and.arrow.down")
                        }
                    } else {
                        Label("作者已设置禁止保存此视频", systemImage: "lock.fill")
                    }
                }

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .contentShape(Circle())
                    .liquidGlass(Circle(), interactive: true, clear: true)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .padding(16)
        }
        .background(.black)
        .dismissSheetOnOutsideClick { dismiss() }
        .onAppear {
            shortcuts.isPaused = true
            let player = makeXHSAVPlayer(url: url)
            self.player = player
            player.play()
        }
        .onDisappear {
            shortcuts.isPaused = false
            player?.pause()
        }
    }
}
