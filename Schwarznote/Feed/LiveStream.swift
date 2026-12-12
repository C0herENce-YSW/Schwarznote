//
//  LiveStream.swift
//  Schwarznote
//

import Foundation

/// One category tab in the live square (`GET /api/sns/red/live/web/feed/category`).
nonisolated struct LiveCategory: Identifiable, Hashable, Sendable, Decodable {
    let id: String
    let name: String

    static let recommend = LiveCategory(id: "0", name: "推荐")

    static let fallbackCategories: [LiveCategory] = [
        .recommend,
        LiveCategory(id: "game", name: "游戏"),
        LiveCategory(id: "chat", name: "聊天"),
        LiveCategory(id: "talent", name: "才艺"),
        LiveCategory(id: "shopping", name: "购物"),
        LiveCategory(id: "food", name: "美食"),
    ]

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = c.string("id", "category_id", "channel_id") ?? "0"
        name = c.string("name", "desc", "title", "category_name") ?? "推荐"
    }
}

/// `GET /api/sns/red/live/web/feed/category` → data
nonisolated struct LiveCategoriesPayload: Decodable, Sendable {
    let categories: [LiveCategory]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        categories = c.value(LossyArray<LiveCategory>.self, "categories", "list", "items")?.elements ?? []
    }
}

/// One live room card from `GET /api/sns/red/live/web/feed/v1/squarefeed`.
nonisolated struct LiveRoom: Identifiable, Hashable, Sendable, Decodable {
    let id: String
    let title: String
    let host: Author
    let coverURL: URL?
    let streamURL: URL?
    let viewerCount: String?
    let cursorScore: String?
    let customURL: URL?

    private struct NotALiveRoom: Error {}

    init(id: String, title: String, host: Author, coverURL: URL? = nil,
         streamURL: URL? = nil, viewerCount: String? = nil, cursorScore: String? = nil,
         customURL: URL? = nil) {
        self.id = id
        self.title = title
        self.host = host
        self.coverURL = coverURL
        self.streamURL = streamURL
        self.viewerCount = viewerCount
        self.cursorScore = cursorScore
        self.customURL = customURL
    }

    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: AnyKey.self)
        let live = root.nested("live") ?? root
        let roomInfo = live.nested("tRoomInfo") ?? live.nested("room_info") ?? live.nested("roomInfo") ?? live
        let hostInfo = live.nested("tHostInfo") ?? live.nested("host_info") ?? live.nested("hostInfo")
            ?? live.nested("host") ?? roomInfo.nested("host") ?? root.nested("user")
        let coverInfo = roomInfo.nested("coverInfo") ?? roomInfo.nested("cover_info") ?? roomInfo.nested("cover")
        let streamInfo = roomInfo.nested("streamInfo") ?? roomInfo.nested("stream_info")
            ?? live.nested("streamInfo") ?? live.nested("stream_info") ?? roomInfo.nested("stream")

        guard let roomID = roomInfo.string("roomIdStr", "room_id_str", "roomId", "room_id", "id")
            ?? live.string("roomIdStr", "room_id_str", "roomId", "room_id", "id")
            ?? root.string("id", "room_id"),
            !roomID.isEmpty
        else { throw NotALiveRoom() }

        id = roomID
        title = roomInfo.string("roomName", "room_name", "title", "name")
            ?? live.string("title", "roomName") ?? "正在直播"

        let hostID = hostInfo?.string("userId", "user_id", "id") ?? ""
        let nickname = hostInfo?.string("nickname", "nick_name", "name") ?? "主播"
        let avatar = URL(webImage: hostInfo?.string("avatar", "image", "images", "avatarUrl", "avatar_url"))
        host = Author(id: hostID, nickname: nickname, avatarURL: avatar)

        coverURL = URL(webImage:
            coverInfo?.string("url", "urlDefault", "url_default", "coverUrl", "cover_url")
            ?? roomInfo.string("cover", "coverUrl", "cover_url")
            ?? live.string("cover", "coverUrl")
        )

        let rawStream = streamInfo?.string("hlsUrl", "hls_url", "hlsPullUrl", "hls_pull_url",
                                           "pullUrl", "pull_url", "streamUrl", "stream_url", "m3u8Url", "m3u8_url")
            ?? roomInfo.string("hlsUrl", "hls_url", "hlsPullUrl", "pullUrl", "pull_url", "streamUrl", "stream_url")
            ?? live.string("hlsUrl", "hls_url", "pullUrl", "streamUrl")
        streamURL = URL(webImage: rawStream)

        viewerCount = roomInfo.string("audienceCountStr", "audience_count_str", "viewerCountStr", "viewer_count_str",
                                      "onlineCountStr", "online_count_str", "audienceCount", "audience_count", "online_count")
            ?? live.string("audienceCountStr", "viewerCount")
        cursorScore = root.string("cursorScore", "cursor_score")
        customURL = nil
    }
}

/// Room detail returned by `GET /api/sns/red/live/web/room/info`.
nonisolated struct LiveRoomDetail: Sendable, Decodable {
    let title: String?
    let host: Author?
    let viewerCount: String?
    let streamURL: URL?
    let isLiving: Bool

    init(title: String? = nil, host: Author? = nil, viewerCount: String? = nil,
         streamURL: URL? = nil, isLiving: Bool = true) {
        self.title = title
        self.host = host
        self.viewerCount = viewerCount
        self.streamURL = streamURL
        self.isLiving = isLiving
    }

    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: AnyKey.self)
        let room = root.nested("roomInfo") ?? root.nested("room_info") ?? root.nested("tRoomInfo") ?? root
        let hostInfo = root.nested("hostInfo") ?? root.nested("host_info") ?? root.nested("tHostInfo") ?? room.nested("host")
        let streamInfo = root.nested("streamInfo") ?? root.nested("stream_info")
            ?? room.nested("streamInfo") ?? room.nested("stream_info") ?? room.nested("liveStream")

        title = room.string("roomName", "room_name", "title", "name")
        if let hostInfo {
            host = Author(
                id: hostInfo.string("userId", "user_id", "id") ?? "",
                nickname: hostInfo.string("nickname", "nick_name", "name") ?? "主播",
                avatarURL: URL(webImage: hostInfo.string("avatar", "avatarUrl", "avatar_url", "image"))
            )
        } else {
            host = nil
        }
        viewerCount = room.string("audienceCountStr", "audience_count_str", "onlineCountStr",
                                  "viewerCountStr", "audienceCount", "online_count")
        let rawStream = streamInfo?.string("hlsUrl", "hls_url", "hlsPullUrl", "hls_pull_url",
                                           "m3u8Url", "m3u8_url", "pullUrl", "pull_url", "streamUrl", "stream_url")
            ?? room.string("hlsUrl", "hls_url", "hlsPullUrl", "pullUrl", "streamUrl")
            ?? root.string("hlsUrl", "hls_url", "pullUrl", "streamUrl")
        streamURL = URL(webImage: rawStream)
        let status = room.value(Int.self, "status", "roomStatus", "room_status")
        isLiving = status.map { $0 == 1 || $0 == 2 } ?? true
    }
}

/// `GET /api/sns/red/live/web/feed/v1/squarefeed` → data
nonisolated struct LiveSquarePayload: Decodable, Sendable {
    let rooms: [LiveRoom]
    let cursor: String
    let hasMore: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        let list = c.value(LossyArray<LiveRoom>.self, "feeds", "items", "rooms", "list")?.elements ?? []
        rooms = list
        cursor = list.last?.cursorScore ?? c.string("cursorScore", "cursor_score", "cursor") ?? ""
        hasMore = c.value(Bool.self, "hasMore", "has_more") ?? !list.isEmpty
    }
}

/// Parses a user-entered room ID or pasted Xiaohongshu / rednote live URL into a `LiveRoom`.
enum LiveRoomLink {
    static func parse(_ raw: String, region: XHSRegion) -> LiveRoom? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Look for an embedded URL in pasted share text first.
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue),
           let match = detector.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let url = match.url {
            let parts = url.pathComponents.filter { $0 != "/" }
            if let idx = parts.firstIndex(of: "livestream"), parts.indices.contains(idx + 1) {
                let roomID = parts[idx + 1]
                return LiveRoom(id: roomID, title: "直播间 \(roomID)",
                                host: Author(id: "", nickname: "小红书直播", avatarURL: nil),
                                customURL: url)
            }
            return LiveRoom(id: url.absoluteString, title: "小红书直播间",
                            host: Author(id: "", nickname: "小红书直播", avatarURL: nil),
                            customURL: url)
        }

        // Otherwise treat alphanumeric room ID directly.
        let cleaned = trimmed.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        guard !cleaned.isEmpty else { return nil }
        return LiveRoom(
            id: cleaned,
            title: "直播间 \(cleaned)",
            host: Author(id: "", nickname: "小红书直播", avatarURL: nil),
            customURL: region.liveRoomURL(roomID: cleaned)
        )
    }
}
