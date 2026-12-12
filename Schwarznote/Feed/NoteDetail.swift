//
//  NoteDetail.swift
//  Schwarznote
//

import Foundation

/// One topic/tag attached to a note (`note_card.tag_list`).
nonisolated struct NoteTag: Identifiable, Hashable, Sendable, Decodable {
    let id: String
    let name: String
    let type: String?

    init(id: String, name: String, type: String? = nil) {
        self.id = id
        self.name = name
        self.type = type
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = c.string("id") ?? c.string("name") ?? ""
        name = c.string("name") ?? ""
        type = c.string("type")
    }
}

/// `POST /api/sns/web/v1/feed` → data.items[0]
nonisolated struct NoteDetail: Sendable, Decodable {
    let id: String
    let title: String
    /// Raw `desc` keeping `#topic[话题]#` markers for rich link parsing.
    let rawText: String
    /// Plain readable text without `[话题]#` markers.
    let text: String
    let tags: [NoteTag]
    let mentions: [Author]
    let author: Author
    let media: [MediaItem]
    let time: Date?
    let ipLocation: String?
    var liked: Bool
    var likes: String
    var collected: Bool
    var collects: String
    var commentCount: String
    /// Whether the account follows the note's author.
    var relation: FollowRelation

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        let card = try c.nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey("note_card"))
        id = c.string("id") ?? card.string("note_id") ?? ""
        title = card.string("title") ?? ""
        let desc = card.string("desc") ?? ""
        rawText = desc
        // Topics arrive as "#洞洞板[话题]#"; show them as "#洞洞板".
        text = desc.replacingOccurrences(of: "[话题]#", with: " ")
        tags = (card.value(LossyArray<NoteTag>.self, "tag_list")?.elements ?? []).filter { !$0.name.isEmpty }
        mentions = (card.value(LossyArray<Author>.self, "at_user_list")?.elements ?? []).filter { !$0.nickname.isEmpty }
        author = try card.decode(Author.self, forKey: AnyKey("user"))
        time = card.date("time")
        ipLocation = card.string("ip_location")

        let interact = card.nested("interact_info")
        liked = interact?.value(Bool.self, "liked") ?? false
        likes = interact?.string("liked_count") ?? "0"
        collected = interact?.value(Bool.self, "collected") ?? false
        collects = interact?.string("collected_count") ?? "0"
        commentCount = interact?.string("comment_count") ?? "0"
        relation = FollowRelation(rawValue: interact?.string("relation") ?? "")
            ?? (interact?.value(Bool.self, "followed") == true ? .follows : .none)

        let images = card.value([ImageEntry].self, "image_list") ?? []
        if let video = Self.extractVideoStream(from: card) {
            media = [MediaItem(id: 0, kind: .video, imageURL: images.first?.url, videoURL: video.url,
                               fallbackVideoURLs: video.backupURLs,
                               aspectRatio: video.aspectRatio ?? images.first?.aspectRatio ?? 16.0 / 9.0)]
        } else {
            media = images.enumerated().map { index, image in
                MediaItem(id: index, kind: image.liveURL == nil ? .image : .livePhoto, imageURL: image.url,
                          videoURL: image.liveURL, aspectRatio: image.aspectRatio ?? 3.0 / 4.0)
            }
        }
    }

    private static func extractVideoStream(from card: KeyedDecodingContainer<AnyKey>) -> StreamEntry? {
        guard let video = card.nested("video") else { return nil }

        // 1. Current Xiaohongshu / rednote format: `video.media_v2` is a JSON-encoded string.
        if let rawV2 = video.string("media_v2", "mediaV2"),
           let data = rawV2.data(using: .utf8),
           let parsed = try? JSONDecoder().decode(VideoMediaEnvelope.self, from: data),
           let stream = parsed.stream {
            return stream
        }

        // 2. Legacy / alternate format: `video.media.stream`.
        if let stream = video.nested("media")?.nested("stream")?.firstStream() {
            return stream
        }

        // 3. Fallback: `video.consumer.origin_video_key`.
        if let key = video.nested("consumer")?.string("origin_video_key", "originVideoKey"),
           !key.isEmpty,
           let url = URL(string: "https://sns-video-bd.xhscdn.com/\(key)") {
            return StreamEntry(url: url, aspectRatio: nil)
        }

        return nil
    }
}

/// One page of a note's media: a photo, a live photo, or the note's video.
struct MediaItem: Identifiable, Hashable, Sendable {
    enum Kind: Sendable { case image, livePhoto, video }

    let id: Int
    let kind: Kind
    /// The photo, the live photo's still frame, or the video's cover.
    let imageURL: URL?
    let videoURL: URL?
    let fallbackVideoURLs: [URL]
    let aspectRatio: CGFloat

    init(id: Int, kind: Kind, imageURL: URL?, videoURL: URL?, fallbackVideoURLs: [URL] = [], aspectRatio: CGFloat) {
        self.id = id
        self.kind = kind
        self.imageURL = imageURL
        self.videoURL = videoURL
        self.fallbackVideoURLs = fallbackVideoURLs
        self.aspectRatio = aspectRatio
    }

    var allVideoURLs: [URL] {
        var urls: [URL] = []
        if let videoURL { urls.append(videoURL) }
        for fallback in fallbackVideoURLs where !urls.contains(fallback) {
            urls.append(fallback)
        }
        return urls
    }
}

nonisolated private struct ImageEntry: Decodable {
    let url: URL?
    let liveURL: URL?
    let aspectRatio: CGFloat?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        url = URL(webImage: c.string("url_default", "url_pre", "url"))
        liveURL = c.value(Bool.self, "live_photo") == true ? c.nested("stream")?.firstStream()?.url : nil
        aspectRatio = ratio(c.double("width"), c.double("height"))
    }
}

nonisolated private struct VideoMediaEnvelope: Decodable {
    let stream: StreamEntry?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        let streamContainer = c.nested("stream") ?? c.nested("media")?.nested("stream")
        stream = streamContainer?.firstStream()
    }
}

nonisolated private struct StreamEntry: Decodable {
    let url: URL?
    let backupURLs: [URL]
    let aspectRatio: CGFloat?

    init(url: URL?, backupURLs: [URL] = [], aspectRatio: CGFloat?) {
        self.url = url
        self.backupURLs = backupURLs
        self.aspectRatio = aspectRatio
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        let master = URL(webImage: c.string("master_url", "masterUrl"))
        let backups = (c.value([String].self, "backup_urls", "backupUrls") ?? [])
            .compactMap { URL(webImage: $0) }
        url = master ?? backups.first
        backupURLs = backups.filter { $0 != (master ?? backups.first) }
        aspectRatio = ratio(c.double("width"), c.double("height"))
    }
}

nonisolated private func ratio(_ width: Double?, _ height: Double?) -> CGFloat? {
    guard let width, let height, width > 0, height > 0 else { return nil }
    return width / height
}

nonisolated private extension KeyedDecodingContainer where Key == AnyKey {
    /// First playable stream: prefers H.264 / EF4, then HEVC / EF5, then AV1 / EF6 / EF7,
    /// and finally falls back to scanning any remaining codec key in `stream`.
    func firstStream() -> StreamEntry? {
        let preferred = ["h264", "EF4", "h265", "EF5", "av1", "EF6", "EF7"]
        for codec in preferred {
            if let stream = value([StreamEntry].self, codec)?.first(where: { $0.url != nil }) {
                return stream
            }
        }
        for key in allKeys where !preferred.contains(key.stringValue) {
            if let stream = value([StreamEntry].self, key.stringValue)?.first(where: { $0.url != nil }) {
                return stream
            }
        }
        return nil
    }
}

nonisolated struct NoteDetailPayload: Decodable, Sendable {
    let note: NoteDetail

    private struct NotFound: LocalizedError {
        var errorDescription: String? { "笔记不存在或已被删除" }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let note = c.value(LossyArray<NoteDetail>.self, "items")?.elements.first else { throw NotFound() }
        self.note = note
    }
}

// MARK: - Comments

nonisolated struct Comment: Identifiable, Sendable, Decodable {
    let id: String
    let content: String
    let author: Author
    let mentions: [Author]
    let time: Date?
    let ipLocation: String?
    let isByNoteAuthor: Bool
    /// Nickname of the comment this one replies to (replies only).
    let replyTo: String?
    let replyToAuthor: Author?
    let replyCount: Int
    var liked: Bool
    var likes: String
    var replies: [Comment]
    var repliesCursor: String
    var hasMoreReplies: Bool

    private struct Invalid: Error {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.string("id") else { throw Invalid() }
        self.id = id
        content = c.string("content") ?? ""
        author = try c.decode(Author.self, forKey: AnyKey("user_info"))
        mentions = (c.value(LossyArray<Author>.self, "at_users")?.elements ?? []).filter { !$0.nickname.isEmpty }
        time = c.date("create_time")
        ipLocation = c.string("ip_location")
        isByNoteAuthor = c.value([String].self, "show_tags")?.contains("is_author") ?? false
        let targetUser = c.nested("target_comment")?.value(Author.self, "user_info")
        replyToAuthor = targetUser
        replyTo = targetUser?.nickname ?? c.nested("target_comment")?.nested("user_info")?.string("nickname")
        replyCount = Int(c.string("sub_comment_count") ?? "") ?? 0
        liked = c.value(Bool.self, "liked") ?? false
        likes = c.string("like_count") ?? "0"
        replies = c.value(LossyArray<Comment>.self, "sub_comments")?.elements ?? []
        repliesCursor = c.string("sub_comment_cursor") ?? ""
        hasMoreReplies = c.value(Bool.self, "sub_comment_has_more") ?? false
    }
}

/// `GET /api/sns/web/v2/comment/page` and `/comment/sub/page` → data
nonisolated struct CommentPage: Decodable, Sendable {
    let comments: [Comment]
    let cursor: String
    let hasMore: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        comments = c.value(LossyArray<Comment>.self, "comments")?.elements ?? []
        cursor = c.string("cursor") ?? ""
        hasMore = c.value(Bool.self, "has_more") ?? false
    }
}

/// `POST /api/sns/web/v1/comment/post` → data
nonisolated struct CommentPostPayload: Decodable, Sendable {
    let comment: Comment
}

extension String {
    /// "453" → "454". Leaves rounded counts such as "1.2万" or "10+" unchanged.
    func adjustedCount(by delta: Int) -> String {
        guard let count = Int(self) else { return self }
        return String(max(0, count + delta))
    }
}
