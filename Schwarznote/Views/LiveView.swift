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
    @Environment(PrivacySettings.self) private var privacy
    @State private var feed = Pager<LiveRoom>()
    @State private var activeRoom: LiveRoom?
    @State private var refreshNonce = 0

    private let columns = [GridItem(.adaptive(minimum: 205, maximum: 265), spacing: 18)]

    private var filteredRooms: [LiveRoom] {
        let visible = feed.items.filter { !privacy.shouldHide(room: $0) }
        let q = navigation.liveSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return visible }
        return visible.filter {
            $0.title.localizedCaseInsensitiveContains(q)
                || $0.host.nickname.localizedCaseInsensitiveContains(q)
                || $0.id.localizedCaseInsensitiveContains(q)
        }
    }

    private var looksLikeDirectRoom: Bool {
        let q = navigation.liveSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return false }
        return q.contains("xiaohongshu.com") || q.contains("xhslink.com")
            || (q.count >= 6 && q.allSatisfy { $0.isNumber })
    }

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
                        } else if filteredRooms.isEmpty, !feed.isLoading {
                            ContentUnavailableView {
                                Label(
                                    navigation.liveSearchText.isEmpty ? "暂无直播内容" : "未找到匹配的直播间",
                                    systemImage: "dot.radiowaves.left.and.right"
                                )
                            } description: {
                                Text(
                                    navigation.liveSearchText.isEmpty
                                        ? "当前暂无正在直播的房间，试试刷新或直接输入直播间号进入"
                                        : "可按回车直接进入输入的直播间号或直播链接"
                                )
                            } actions: {
                                if !navigation.liveSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Button("尝试直接进入直播间") {
                                        openDirectRoom()
                                    }
                                    .liquidGlassButton(prominent: true)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 64)
                        }

                        LazyVGrid(columns: columns, spacing: 20) {
                            ForEach(filteredRooms) { room in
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
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                    .padding(.top, 70)
                }
                .trackScrollAtTop { atTop in
                    navigation.isLiveAtTop = atTop
                }
                .overlay(alignment: .bottomTrailing) {
                    GlassContainer(spacing: 8) {
                        HStack(spacing: 8) {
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
                            .help("刷新直播 (⌘R)")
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
                .onChange(of: navigation.scrollToTopNonce) { _, _ in
                    guard isActive && activeRoom == nil else { return }
                    withAnimation(.snappy(duration: 0.28)) {
                        scroll.scrollTo(ScrollTop.id, anchor: .top)
                    }
                }
                .onChange(of: navigation.refreshNonce) { _, _ in
                    guard isActive && activeRoom == nil else { return }
                    refreshNonce += 1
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
        .onChange(of: navigation.liveSearchSubmitNonce) { _, _ in
            if looksLikeDirectRoom || filteredRooms.isEmpty {
                openDirectRoom()
            } else if let first = filteredRooms.first {
                activeRoom = first
            }
        }
        .task(id: "\(auth.contentKey ?? "")-\(refreshNonce)") {
            guard auth.contentKey != nil else { return }
            await reloadSquare()
        }
    }

    private func openDirectRoom() {
        guard let room = LiveRoomLink.parse(navigation.liveSearchText, region: auth.region) else { return }
        activeRoom = room
    }

    private func reloadSquare() async {
        let client = auth.client
        await feed.reset { cursor, _ in
            try await client.liveFeed(category: LiveCategory.recommend.id, cursor: cursor)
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
                        CachedAsyncImage(url: url, maxPixelSize: 520, contentMode: .fill) {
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
                            .appFont(.custom(size: 10.5, bold: true))
                        if let viewers = room.viewerCount, !viewers.isEmpty {
                            Text("· \(viewers)")
                                .appFont(.caption2).monospacedDigit()
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.88), in: Capsule())
                    .padding(10)
                }

            VStack(alignment: .leading, spacing: 8) {
                Text(room.title)
                    .appFont(.callout)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 6) {
                    AvatarView(author: room.host, size: 20)
                    Text(room.host.nickname)
                        .appFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.76))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .compositingGroup()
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
                                .appFont(.callout)
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    } else {
                        VStack(spacing: 14) {
                            Image(systemName: "video.slash")
                                .font(.system(size: 38))
                                .foregroundStyle(.white.opacity(0.75))
                            Text(loadError ?? "直播间暂时无法播放或已下播")
                                .appFont(.callout)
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
                .help("返回直播 (Esc)")

                AvatarView(author: displayHost, size: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text(displayTitle)
                        .appFont(.headline)
                        .lineLimit(1)
                    Text(displayHost.nickname)
                        .appFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 7, height: 7)
                    Text("LIVE")
                        .appFont(.custom(size: 10.5, bold: true))
                        .foregroundStyle(Color.accentColor)
                    if let viewers = displayViewers, !viewers.isEmpty {
                        Text("· \(viewers)")
                            .appFont(.caption2).monospacedDigit()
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
        .padding(.leading, 82)
        .padding(.trailing, 18)
        .padding(.vertical, 10)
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
