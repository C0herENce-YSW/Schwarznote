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
    /// Author's real server-side media save permission (false when author disabled image/video saving).
    let canSaveMedia: Bool
    /// Official server audio payload for voice notes (`note_card.audio_info`), including `asr_text`.
    let audioInfo: CommentAudioInfo?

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
        audioInfo = card.value(CommentAudioInfo.self, "audio_info", "audioInfo")

        let interact = card.nested("interact_info")
        liked = interact?.value(Bool.self, "liked") ?? false
        likes = interact?.string("liked_count") ?? "0"
        collected = interact?.value(Bool.self, "collected") ?? false
        collects = interact?.string("collected_count") ?? "0"
        commentCount = interact?.string("comment_count") ?? "0"
        relation = FollowRelation(rawValue: interact?.string("relation") ?? "")
            ?? (interact?.value(Bool.self, "followed") == true ? .follows : .none)
        canSaveMedia = Self.resolveSavePermission(card: card, interact: interact)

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

    /// Evaluates Xiaohongshu's server-side save/download restriction flags across `note_card`,
    /// `share_info`, `interact_info`, and `video.capa`.
    private static func resolveSavePermission(
        card: KeyedDecodingContainer<AnyKey>,
        interact: KeyedDecodingContainer<AnyKey>?
    ) -> Bool {
        let forbidKeys = [
            "disable_save", "disableSave",
            "forbid_save", "forbidSave",
            "disallow_save", "disallowSave",
            "not_allow_save", "notAllowSave",
            "forbid_download", "forbidDownload",
            "image_download_disabled", "video_download_disabled",
            "ban_save", "no_save",
        ]
        for key in forbidKeys {
            if card.value(Bool.self, key) == true { return false }
            if interact?.value(Bool.self, key) == true { return false }
        }
        let allowKeys = ["allow_save", "allowSave", "can_save", "canSave", "allow_download", "allowDownload"]
        for key in allowKeys {
            if card.value(Bool.self, key) == false { return false }
            if interact?.value(Bool.self, key) == false { return false }
        }

        if let shareInfo = card.nested("share_info") ?? card.nested("shareInfo") {
            if shareInfo.value(Bool.self, "un_share", "unShare") == true { return false }
            for key in forbidKeys where shareInfo.value(Bool.self, key) == true { return false }
            for key in allowKeys where shareInfo.value(Bool.self, key) == false { return false }
            if let entries = shareInfo.value([ShareFunctionEntry].self, "function_entries", "functionEntries") {
                for entry in entries {
                    let t = entry.type.lowercased()
                    if t.contains("disallow_save") || t.contains("forbid_save") || t.contains("disable_save") {
                        return false
                    }
                    if (t.contains("download") || t.contains("save")) && (entry.disabled == true || entry.allow == false) {
                        return false
                    }
                }
            }
        }

        if let video = card.nested("video") {
            for key in forbidKeys where video.value(Bool.self, key) == true { return false }
            if let capa = video.nested("capa") {
                for key in forbidKeys where capa.value(Bool.self, key) == true { return false }
                for key in allowKeys where capa.value(Bool.self, key) == false { return false }
            }
        }

        return true
    }

    private struct ShareFunctionEntry: Decodable {
        let type: String
        let disabled: Bool?
        let allow: Bool?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            type = c.string("type", "name") ?? ""
            disabled = c.value(Bool.self, "disabled", "disable", "is_disabled")
            allow = c.value(Bool.self, "allow", "enable", "enabled")
        }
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

// MARK: - Audio (Voice Comments & Voice Notes)

/// Official Xiaohongshu `audio_info` payload returned by `/api/sns/web/v2/comment/page`,
/// `/comment/sub/page`, and `/api/sns/web/v1/feed`, containing both the playable audio URL
/// and Xiaohongshu's server-transcribed `asr_text`.
nonisolated struct CommentAudioInfo: Hashable, Sendable, Decodable {
    let url: URL?
    /// Duration in milliseconds (as returned by Xiaohongshu API).
    let durationMs: Int
    /// Server-side speech-to-text transcript (`asr_text` / `asrText`).
    let asrText: String?
    /// Optional status/label text (`tag_text` / `tagText`).
    let tagText: String?

    init(url: URL?, durationMs: Int, asrText: String?, tagText: String? = nil) {
        self.url = url
        self.durationMs = durationMs
        self.asrText = asrText
        self.tagText = tagText
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        let rawURL = c.nested("play_info")?.string("url", "audio_url", "play_url")
            ?? c.nested("playInfo")?.string("url", "audioUrl", "playUrl")
            ?? c.string("url", "audio_url", "audioUrl", "link")
        url = URL(webImage: rawURL)
        let rawDuration = c.double("duration", "audio_duration", "audioDuration") ?? 0
        durationMs = Int(rawDuration)
        let rawAsr = c.string("asr_text", "asrText")?.trimmingCharacters(in: .whitespacesAndNewlines)
        asrText = (rawAsr?.isEmpty == false) ? rawAsr : nil
        let rawTag = c.string("tag_text", "tagText")?.trimmingCharacters(in: .whitespacesAndNewlines)
        tagText = (rawTag?.isEmpty == false) ? rawTag : nil
    }
}

// MARK: - Comments

nonisolated struct Comment: Identifiable, Sendable, Decodable {
    let id: String
    let content: String
    let audioInfo: CommentAudioInfo?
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
        if let decodedAudio = c.value(CommentAudioInfo.self, "audio_info", "audioInfo"),
           decodedAudio.url != nil || decodedAudio.asrText != nil || decodedAudio.tagText != nil
        {
            audioInfo = decodedAudio
        } else {
            audioInfo = nil
        }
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
