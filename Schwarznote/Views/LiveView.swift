//
//  LiveView.swift
//  Schwarznote
//
//  100% native Live Square (直播广场): immersive grid driven by the sidebar's collapsible
//  live category menu, floating Liquid Glass scroll-to-top / refresh controls, and a native
//  AVKit.VideoPlayer secondary page for watching live rooms.
//

import AppKit
import AVFoundation
import AVKit
import SwiftUI

struct LiveView: View {
    let isActive: Bool

    @Environment(AuthModel.self) private var auth
    @Environment(AppNavigation.self) private var navigation
    @Environment(ShortcutCenter.self) private var shortcuts
    @State private var feed = Pager<LiveRoom>()
    @State private var activeRoom: LiveRoom?
    @State private var refreshNonce = 0

    private let columns = [GridItem(.adaptive(minimum: 205, maximum: 265), spacing: 18)]

    var body: some View {
        SecondaryPageContainer(item: activeRoom) {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Color.clear
                            .frame(height: 0)
                            .id(ScrollTop.id)

                        if feed.items.isEmpty, let error = feed.error {
                            ErrorView(message: error) { await reloadSquare() }
                        } else if feed.items.isEmpty, !feed.isLoading {
                            ContentUnavailableView(
                                "暂无直播内容",
                                systemImage: "dot.radiowaves.left.and.right",
                                description: Text("当前分类暂无正在直播的房间，试试切换分类或点击右下角刷新")
                            )
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 64)
                        }

                        LazyVGrid(columns: columns, spacing: 20) {
                            ForEach(feed.items) { room in
                                Button {
                                    activeRoom = room
                                } label: {
                                    LiveRoomCard(room: room)
                                }
                                .buttonStyle(NoteCardButtonStyle())
                                .task { await feed.loadMoreIfNeeded(current: room) }
                            }
                        }

                        if feed.isLoading {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                        }
                    }
                    .padding(20)
                }
                .overlay(alignment: .bottomTrailing) {
                    GlassContainer(spacing: 10) {
                        VStack(spacing: 10) {
                            Button {
                                withAnimation(.snappy(duration: 0.28)) {
                                    scroll.scrollTo(ScrollTop.id, anchor: .top)
                                }
                            } label: {
                                Image(systemName: "arrow.up.to.line")
                                    .font(.system(size: 15, weight: .semibold))
                                    .frame(width: 38, height: 38)
                                    .contentShape(Circle())
                                    .liquidGlass(Circle(), interactive: true)
                            }
                            .buttonStyle(.plain)
                            .help("返回顶部")

                            Button {
                                refreshNonce += 1
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 15, weight: .semibold))
                                    .frame(width: 38, height: 38)
                                    .contentShape(Circle())
                                    .liquidGlass(Circle(), interactive: true)
                            }
                            .buttonStyle(.plain)
                            .help("刷新直播广场 (⌘R)")
                        }
                    }
                    .padding(22)
                }
                .background {
                    if isActive && activeRoom == nil {
                        Button("") { refreshNonce += 1 }
                            .keyboardShortcut("r", modifiers: .command)
                            .opacity(0)
                            .allowsHitTesting(false)
                    }
                }
                .onChange(of: isActive, initial: true) { _, active in
                    if active {
                        shortcuts.backToTopHandler = {
                            withAnimation { scroll.scrollTo(ScrollTop.id, anchor: .top) }
                        }
                    }
                }
            }
        } detail: { room in
            LiveRoomDetailView(room: room) {
                activeRoom = nil
            }
        }
        .onChange(of: navigation.liveCategory) { _, _ in
            if activeRoom != nil {
                activeRoom = nil
            }
        }
        .task(id: "\(auth.contentKey ?? "")-\(navigation.liveCategory.id)-\(refreshNonce)") {
            guard auth.contentKey != nil else { return }
            if let loaded = try? await auth.client.liveCategories(), !loaded.isEmpty {
                navigation.liveCategories = loaded
                if !loaded.contains(navigation.liveCategory) {
                    navigation.liveCategory = loaded[0]
                }
            }
            await reloadSquare()
        }
    }

    private func reloadSquare() async {
        let client = auth.client
        let categoryID = navigation.liveCategory.id
        await feed.reset { cursor, _ in
            try await client.liveFeed(category: categoryID, cursor: cursor)
        }
    }
}

// MARK: - Live Room Card

private struct LiveRoomCard: View {
    let room: LiveRoom

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .overlay {
                    if let url = room.coverURL {
                        AsyncImage(url: url) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Color.secondary.opacity(0.15)
                        }
                        .clipped()
                    } else {
                        LinearGradient(
                            colors: [Color.accentColor.opacity(0.6), Color.purple.opacity(0.5)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .overlay {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.largeTitle)
                                .foregroundStyle(.white.opacity(0.7))
                        }
                    }
                }
                .clipped()
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(.white)
                            .frame(width: 6, height: 6)
                        Text("直播中")
                            .font(.caption2.bold())
                        if let viewers = room.viewerCount, !viewers.isEmpty {
                            Text("· \(viewers)")
                                .font(.caption2.monospacedDigit())
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .liquidGlass(Capsule(), tint: Color.accentColor)
                    .padding(10)
                }

            VStack(alignment: .leading, spacing: 8) {
                Text(room.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 6) {
                    AvatarView(author: room.host, size: 20)
                    Text(room.host.nickname)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .liquidGlass(RoundedRectangle(cornerRadius: 14, style: .continuous), interactive: true)
    }
}

// MARK: - Native Live Room Secondary Page

private struct LiveRoomDetailView: View {
    let room: LiveRoom
    let onBack: () -> Void

    @Environment(AuthModel.self) private var auth
    @Environment(ShortcutCenter.self) private var shortcuts
    @State private var detail: LiveRoomDetail?
    @State private var player: AVPlayer?
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var reloadNonce = 0

    private var displayTitle: String { detail?.title?.isEmpty == false ? detail!.title! : room.title }
    private var displayHost: Author { detail?.host ?? room.host }
    private var displayViewers: String? { detail?.viewerCount ?? room.viewerCount }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()

            ZStack {
                Color(white: 0.06)

                if let player {
                    VideoPlayer(player: player)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    if let cover = room.coverURL {
                        RemoteImage(url: cover, contentMode: .fill)
                            .opacity(0.28)
                            .blur(radius: 18)
                    }

                    if isLoading {
                        VStack(spacing: 14) {
                            ProgressView()
                                .controlSize(.large)
                            Text("正在连接直播流…")
                                .font(.callout)
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    } else {
                        VStack(spacing: 14) {
                            Image(systemName: "video.slash")
                                .font(.system(size: 38))
                                .foregroundStyle(.white.opacity(0.75))
                            Text(loadError ?? "直播间暂时无法播放或已下播")
                                .font(.callout)
                                .foregroundStyle(.white.opacity(0.85))
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 420)
                            Button("重新连接") {
                                reloadNonce += 1
                            }
                            .liquidGlassButton(prominent: true)
                        }
                        .padding(28)
                        .liquidGlass(RoundedRectangle(cornerRadius: 18, style: .continuous), clear: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { shortcuts.isPaused = true }
        .onDisappear {
            shortcuts.isPaused = false
            player?.pause()
            player = nil
        }
        .task(id: "\(room.id)-\(reloadNonce)") {
            await loadStream()
        }
    }

    private var topBar: some View {
        GlassContainer(spacing: 12) {
            HStack(spacing: 12) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                        .liquidGlass(Circle(), interactive: true)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .help("返回直播广场 (Esc)")

                AvatarView(author: displayHost, size: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text(displayTitle)
                        .font(.headline)
                        .lineLimit(1)
                    Text(displayHost.nickname)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 7, height: 7)
                    Text("LIVE")
                        .font(.caption2.bold())
                        .foregroundStyle(Color.accentColor)
                    if let viewers = displayViewers, !viewers.isEmpty {
                        Text("· \(viewers)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .liquidGlass(Capsule(), tint: Color.accentColor.opacity(0.18))

                Spacer()

                Button {
                    reloadNonce += 1
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .liquidGlassButton()
                .controlSize(.small)
                .help("重新连接直播")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private func loadStream() async {
        player?.pause()
        player = nil
        isLoading = true
        loadError = nil

        var resolvedURL = room.streamURL
        if let info = try? await auth.client.liveRoomDetail(roomID: room.id) {
            detail = info
            if resolvedURL == nil {
                resolvedURL = info.streamURL
            }
            if !info.isLiving {
                isLoading = false
                loadError = "主播已结束本次直播"
                return
            }
        }

        if resolvedURL == nil {
            resolvedURL = await LiveStreamResolver.shared.resolveStreamURL(roomID: room.id, region: auth.region)
        }

        isLoading = false
        guard let url = resolvedURL else {
            loadError = "未获取到可播放的原生视频流，直播可能已结束或受地区限制"
            return
        }

        let avPlayer = makeXHSAVPlayer(url: url)
        player = avPlayer
        avPlayer.play()
    }
}
