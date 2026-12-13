//
//  Chat.swift
//  Schwarznote
//
//  私信, from the web client's IM endpoints (www.xiaohongshu.com/chat).
//

import Foundation

/// `GET /api/im/web/v3/chats` → data
nonisolated struct ChatListPayload: Decodable, Sendable {
    let chats: [Chat]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        chats = c.value(LossyArray<Chat>.self, "chats")?.elements ?? []
    }
}

/// One conversation with another user.
nonisolated struct Chat: Identifiable, Hashable, Sendable, Decodable {
    /// The other user's ID; also what the message history is keyed by.
    let id: String
    let user: Author
    let lastMessage: String
    let time: Date?
    let unreadCount: Int
    /// Newest message's store ID; the history is paged by store ID.
    let maxStoreID: Int
    let isOfficial: Bool
    /// Official `info.is_friend` flag returned by `/api/im/web/v3/chats`.
    let isFriend: Bool?
    /// Official stranger classification (`info.is_friend == false && !isOfficial`).
    let isStranger: Bool
    /// Muted conversation folded into 已折叠的消息.
    let isMute: Bool
    let isTop: Bool
    let isBlocked: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        let info = c.nested("info")
        let id = c.string("chat_user_id", "chatUserId") ?? ""
        self.id = id
        user = Author(
            id: id,
            nickname: info?.string("nickname") ?? "",
            avatarURL: URL(webImage: info?.string("avatar"))
        )
        lastMessage = MessageContent(raw: c.string("last_msg_content", "lastMsgContent")).preview
        time = c.date("last_msg_time", "lastMsgTime", "update_time", "updateTime")
        unreadCount = Int(c.double("unread_count", "unreadCount") ?? 0)
        maxStoreID = Int(c.double("max_store_id", "maxStoreId") ?? 0)
        let official = info?.value(Bool.self, "is_official", "isOfficial") ?? false
        isOfficial = official

        let friendFlag = info?.value(Bool.self, "is_friend", "isFriend")
            ?? c.value(Bool.self, "is_friend", "isFriend")
        isFriend = friendFlag

        let explicitStranger = c.value(Bool.self, "is_stranger", "isStranger")
            ?? info?.value(Bool.self, "is_stranger", "isStranger")
        let followStatus = info?.string("follow_status", "followStatus") ?? ""

        if let explicitStranger {
            isStranger = explicitStranger && !official
        } else if let friendFlag {
            // Exact Xiaohongshu official PC Web rule: `isStranger = (info.isFriend === false)`
            isStranger = !friendFlag && !official
        } else if !followStatus.isEmpty {
            isStranger = (followStatus != "follows" && followStatus != "both") && !official
        } else {
            isStranger = false
        }

        isMute = c.value(Bool.self, "is_mute", "isMute")
            ?? info?.value(Bool.self, "is_mute", "isMute")
            ?? false
        isTop = c.value(Bool.self, "is_top", "isTop")
            ?? info?.value(Bool.self, "is_top", "isTop")
            ?? false
        isBlocked = c.value(Bool.self, "is_blocked", "isBlocked")
            ?? info?.value(Bool.self, "is_blocked", "isBlocked")
            ?? false
    }
}

/// `POST /api/im/web/users/filterUser/stranger` → data
nonisolated struct StrangerFilterPayload: Decodable, Sendable {
    let strangerUserIDs: [String]

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let array = try? single.decode([String].self)
        {
            strangerUserIDs = array
            return
        }
        let c = try decoder.container(keyedBy: AnyKey.self)
        strangerUserIDs = c.value([String].self, "userIds", "user_ids", "strangerUserIds", "stranger_user_ids", "list") ?? []
    }
}

/// `GET /api/im/web/messages/history` → data
nonisolated struct ChatHistoryPayload: Decodable, Sendable {
    let messages: [ChatMessage]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        messages = c.value(LossyArray<ChatMessage>.self, "out_message_list", "outMessageList")?.elements ?? []
    }
}

nonisolated struct QuotedMessage: Hashable, Sendable {
    let id: String
    let senderID: String
    let senderName: String
    let content: MessageContent
    let revoked: Bool
}

nonisolated struct ChatMessage: Identifiable, Hashable, Sendable, Decodable {
    let id: String
    let storeID: Int
    let senderID: String
    let time: Date?
    let content: MessageContent
    /// Quoted / replied-to message from `ref_message` (e.g. replying to a shared note, image, or text).
    let quoted: QuotedMessage?
    /// Fallback reference message ID (`ref_id`) when `ref_message` isn't embedded inline.
    let refID: String?

    init(
        id: String,
        storeID: Int,
        senderID: String,
        time: Date?,
        content: MessageContent,
        quoted: QuotedMessage? = nil,
        refID: String? = nil
    ) {
        self.id = id
        self.storeID = storeID
        self.senderID = senderID
        self.time = time
        self.content = content
        self.quoted = quoted
        self.refID = refID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        storeID = Int(c.double("store_id", "storeId") ?? 0)
        id = c.string("id", "uuid") ?? String(storeID)
        senderID = c.string("sender_id", "senderId") ?? ""
        time = c.date("created_at", "createdAt")
        let rawContent = c.string("content")
        content = MessageContent(raw: rawContent)

        // Decode inline `ref_message` / `refMessage` (nested object or JSON string).
        if let ref = c.nested("ref_message") ?? c.nested("refMessage") {
            let qID = ref.string("id", "uuid", "message_id", "messageId") ?? ""
            let qSenderID = ref.string("sender_id", "senderId") ?? ""
            let qRawContent = ref.string("content")
            let qNickname = ref.string("nickname", "sender_nickname", "senderNickname")
                ?? MessageContent.extractNickname(from: qRawContent)
                ?? ""
            let qRevoked = ref.value(Bool.self, "revoked", "is_revoked", "isRevoked") ?? false
            let qContent = MessageContent(raw: qRawContent)
            quoted = QuotedMessage(
                id: qID,
                senderID: qSenderID,
                senderName: qNickname,
                content: qContent,
                revoked: qRevoked
            )
            refID = qID.isEmpty ? c.string("ref_id", "refId") : qID
        } else if let refJSON = c.string("ref_message", "refMessage", "ref_content", "refContent"),
                  let parsed = Self.parseQuoted(fromJSON: refJSON)
        {
            quoted = parsed
            refID = parsed.id.isEmpty ? c.string("ref_id", "refId") : parsed.id
        } else if let extra = c.string("msg_extra_info", "msgExtraInfo", "extra_info", "extraInfo"),
                  let noteQuote = Self.parseAssociatedNote(fromJSON: extra)
        {
            quoted = noteQuote
            refID = c.string("ref_id", "refId")
        } else {
            quoted = nil
            refID = c.string("ref_id", "refId")
        }
    }

    private static func parseQuoted(fromJSON json: String) -> QuotedMessage? {
        guard let data = json.data(using: .utf8),
              let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return nil }
        let qID = (dict["id"] ?? dict["uuid"] ?? dict["message_id"] ?? dict["messageId"]) as? String ?? ""
        let qSenderID = (dict["sender_id"] ?? dict["senderId"]) as? String ?? ""
        let qRawContent = dict["content"] as? String
        let qNickname = (dict["nickname"] ?? dict["sender_nickname"] ?? dict["senderNickname"]) as? String
            ?? MessageContent.extractNickname(from: qRawContent)
            ?? ""
        let qRevoked = (dict["revoked"] ?? dict["is_revoked"] ?? dict["isRevoked"]) as? Bool ?? false
        guard qRawContent != nil || !qID.isEmpty || qRevoked else { return nil }
        return QuotedMessage(
            id: qID,
            senderID: qSenderID,
            senderName: qNickname,
            content: MessageContent(raw: qRawContent),
            revoked: qRevoked
        )
    }

    /// Parses note association metadata sometimes attached via `msg_extra_info` when DMing from a note.
    private static func parseAssociatedNote(fromJSON json: String) -> QuotedMessage? {
        guard let data = json.data(using: .utf8),
              let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return nil }
        let noteObj = (dict["note"] ?? dict["note_info"] ?? dict["noteInfo"] ?? dict["associated_note"]) as? [String: Any] ?? dict
        let noteID = (noteObj["note_id"] ?? noteObj["noteId"] ?? noteObj["id"]) as? String ?? ""
        guard !noteID.isEmpty else { return nil }
        let title = (noteObj["title"] ?? noteObj["desc"] ?? noteObj["note_title"] ?? noteObj["noteTitle"]) as? String ?? "相关笔记"
        let token = (noteObj["xsec_token"] ?? noteObj["xsecToken"]) as? String ?? ""
        let coverStr = (noteObj["image"] ?? noteObj["cover"] ?? noteObj["cover_url"] ?? noteObj["coverUrl"]) as? String
        let card = ChatCard(
            title: title.isEmpty ? "相关笔记" : title,
            imageURL: URL(webImage: coverStr),
            note: SharedNoteLink(id: noteID, xsecToken: token, xsecSource: "pc_chat")
        )
        return QuotedMessage(id: noteID, senderID: "", senderName: "", content: .card(card), revoked: false)
    }
}

/// A message's `content`: a JSON string `{"contentType": 1, "content": "…"}`, where the inner
/// content is plain text for text messages and another JSON object for images, cards and so on.
nonisolated enum MessageContent: Hashable, Sendable {
    case text(String)
    case image(URL?)
    case video(coverURL: URL?, videoURL: URL?)
    case voice(url: URL?, durationMs: Int, asrText: String?)
    case card(ChatCard)
    case sharedComment(SharedCommentCard)
    /// System line such as "你撤回了一条消息".
    case hint(String)
    /// A type we can't show natively yet; carries a short label like "[暂不支持的消息]".
    case unsupported(String)

    init(raw: String?) {
        guard let raw, !raw.isEmpty else { self = .text(""); return }
        guard let outer = Self.object(raw) else { self = .text(raw); return }
        let type = (outer["contentType"] ?? outer["content_type"]).flatMap { Int("\($0)") } ?? 1
        let content = outer["content"] as? String ?? ""
        let inner = Self.object(content) ?? [:]

        switch type {
        case 1: self = .text(content)
        case 2: self = .image(Self.url(in: inner))
        case 3, 6, 14, 18, 23, 25:
            // Shared notes, shared comments, and rich note cards.
            let cardType = inner["type"] as? String ?? ""
            if cardType == "shareComment" || inner["commentContent"] != nil || inner["comment_content"] != nil {
                let authorName = Self.string(in: inner, "nickname", "userName", "user_name", "authorName")
                let commentText = Self.string(in: inner, "commentContent", "comment_content", "content", "desc")
                let noteTitle = Self.string(in: inner, "title", "noteTitle", "note_title")
                let noteCover = Self.url(in: inner, keys: ["cover", "noteCover", "note_cover", "image"])
                let commentImg = Self.extractCommentImageURL(in: inner)
                let link = Self.extractNoteLink(in: inner)
                let commentID = Self.extractCommentID(in: inner, excludingNoteID: link?.id)
                self = .sharedComment(SharedCommentCard(
                    authorName: authorName,
                    commentText: commentText,
                    commentImageURL: commentImg,
                    noteTitle: noteTitle,
                    noteCoverURL: noteCover,
                    note: link,
                    commentID: commentID
                ))
                return
            }

            var title = Self.string(in: inner, "title", "commentContent", "desc", "content", "name")
            if title.isEmpty {
                if cardType == "note" { title = "分享了一篇笔记" }
                else if let fc = Self.string(in: outer, "front_chain", "frontChain").nonEmpty { title = fc }
            }
            let link = Self.extractNoteLink(in: inner)
            if title.isEmpty && link == nil && Self.url(in: inner) == nil {
                self = .unsupported("[卡片]")
            } else {
                self = .card(ChatCard(title: title, imageURL: Self.url(in: inner), note: link))
            }
        case 4, 5, 10: self = .hint(Self.string(in: inner, "content", "text", "desc").nonEmpty ?? content)
        case 7, 13, 16:
            if let img = Self.url(in: inner) {
                self = .image(img)
            } else {
                self = .unsupported("[表情]")
            }
        case 9, 27:
            let audioURL = Self.url(in: inner, keys: ["link", "url", "audioUrl", "audio_url", "voiceUrl", "voice_url"])
            let durationMs = Int(Self.number(in: inner, "duration", "audioDuration", "audio_duration") ?? 0)
            let transcript = Self.string(in: inner, "asrText", "asr_text", "text", "convertText", "convert_text").nonEmpty
            self = .voice(url: audioURL, durationMs: durationMs, asrText: transcript)
        case 11:
            let cover = Self.url(in: inner, keys: ["cover", "coverUrl", "cover_url", "thumbnail", "image"])
            let video = Self.url(in: inner, keys: ["videoUrl", "video_url", "playUrl", "play_url", "url", "link"])
            self = .video(coverURL: cover, videoURL: video)
        default: self = .unsupported("[暂不支持的消息]")
        }
    }

    private static func extractCommentImageURL(in object: [String: Any]) -> URL? {
        if let list = (object["commentImages"] ?? object["comment_images"]) as? [[String: Any]],
           let first = list.first,
           let urlStr = (first["url"] ?? first["image"] ?? first["url_default"]) as? String,
           let url = URL(webImage: urlStr)
        {
            return url
        }
        if let pic = object["picture"] as? [String: Any],
           let urlStr = (pic["url"] ?? pic["image"]) as? String,
           let url = URL(webImage: urlStr)
        {
            return url
        }
        return nil
    }

    static func extractNickname(from raw: String?) -> String? {
        guard let raw, let outer = object(raw) else { return nil }
        return (outer["nickname"] as? String)?.nonEmpty
    }

    private static func extractNoteLink(in object: [String: Any]) -> SharedNoteLink? {
        let linkCandidates = [
            object["link"],
            object["noteLink"],
            object["note_link"],
            object["jumpUrl"],
            object["jump_url"],
            object["schema"],
            object["url"],
            object["href"],
        ].compactMap { $0 as? String }.filter { !$0.isEmpty }

        // 1. Collect query parameters from ANY link regardless of scheme/host (matches XHS web module 96471).
        var linkQuery: [String: String] = [:]
        var parsedFromLink: SharedNoteLink?
        for linkStr in linkCandidates {
            if parsedFromLink == nil, let parsed = SharedNoteLink(linkStr) {
                parsedFromLink = parsed
            }
            let params = SharedNoteLink.parseQueryParams(from: linkStr)
            for (k, v) in params where linkQuery[k] == nil && !v.isEmpty {
                linkQuery[k] = v
            }
        }

        let explicitNoteID = [
            object["noteId"],
            object["note_id"],
            object["itemId"],
            object["item_id"],
            object["source_note_id"],
            object["sourceNoteId"],
        ].compactMap { $0 as? String }.first { !$0.isEmpty }

        let resolvedID = explicitNoteID
            ?? parsedFromLink?.id
            ?? linkQuery["note_id"]
            ?? linkQuery["noteId"]
            ?? linkQuery["item_id"]
            ?? linkQuery["itemId"]
            ?? linkQuery["source_note_id"]

        let directToken = [
            linkQuery["xsec_token"],
            linkQuery["xsecToken"],
            linkQuery["note_xsec_token"],
            linkQuery["noteXsecToken"],
            parsedFromLink?.xsecToken,
            object["xsec_token"] as? String,
            object["xsecToken"] as? String,
            object["note_xsec_token"] as? String,
            object["noteXsecToken"] as? String,
        ].compactMap { $0 }.first { !$0.isEmpty } ?? ""

        let directSource = [
            linkQuery["xsec_source"],
            linkQuery["xsecSource"],
            linkQuery["note_xsec_source"],
            parsedFromLink?.xsecSource,
            object["xsec_source"] as? String,
            object["xsecSource"] as? String,
            object["note_xsec_source"] as? String,
        ].compactMap { $0 }.first { !$0.isEmpty }

        if let id = resolvedID, !id.isEmpty {
            // If token wasn't on top-level or link query, scan nested objects for xsec_token/xsec_source.
            let nestedToken = directToken.isEmpty ? findStringValue(in: object, keys: ["xsec_token", "xsecToken", "note_xsec_token", "noteXsecToken"]) : nil
            let nestedSource = directSource == nil ? findStringValue(in: object, keys: ["xsec_source", "xsecSource", "note_xsec_source"]) : nil
            let isAppScheme = linkCandidates.contains { $0.hasPrefix("xhsdiscover://") }
            let finalSource = directSource ?? nestedSource ?? (isAppScheme ? "app_share" : "pc_share")
            return SharedNoteLink(id: id, xsecToken: directToken.isEmpty ? (nestedToken ?? "") : directToken, xsecSource: finalSource)
        }

        for value in object.values {
            if let nested = value as? [String: Any], let found = extractNoteLink(in: nested) {
                return found
            }
        }
        return nil
    }

    private static func extractCommentID(in object: [String: Any], excludingNoteID noteID: String?) -> String? {
        if let direct = Self.string(
            in: object,
            "commentId", "comment_id", "targetCommentId", "target_comment_id",
            "topCommentId", "top_comment_id", "cid"
        ).nonEmpty {
            return direct
        }
        let linkCandidates = [
            object["link"],
            object["noteLink"],
            object["note_link"],
            object["jumpUrl"],
            object["jump_url"],
            object["url"],
        ].compactMap { $0 as? String }.filter { !$0.isEmpty }
        for linkStr in linkCandidates {
            let params = SharedNoteLink.parseQueryParams(from: linkStr)
            for key in ["comment_id", "commentId", "top_comment_id", "topCommentId", "target_comment_id", "cid"] {
                if let val = params[key], !val.isEmpty {
                    return val
                }
            }
            if let components = URLComponents(string: linkStr), components.host == "comment" {
                let pathID = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if !pathID.isEmpty, pathID != noteID {
                    return pathID
                }
            }
        }
        if let fallbackID = Self.string(in: object, "id").nonEmpty, fallbackID != noteID {
            return fallbackID
        }
        for value in object.values {
            if let nested = value as? [String: Any],
               let found = extractCommentID(in: nested, excludingNoteID: noteID)
            {
                return found
            }
        }
        return nil
    }

    private static func findStringValue(in object: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let str = object[key] as? String, !str.isEmpty { return str }
        }
        for value in object.values {
            if let nested = value as? [String: Any], let found = findStringValue(in: nested, keys: keys) {
                return found
            }
        }
        return nil
    }

    /// One-line text for the conversation list.
    var preview: String {
        switch self {
        case .text(let text), .hint(let text), .unsupported(let text): text
        case .image: "[图片]"
        case .video: "[视频]"
        case .voice(_, let durationMs, _):
            durationMs > 0 ? "[语音] \(max(1, Int((Double(durationMs) / 1000.0).rounded())))\"" : "[语音]"
        case .card(let card): card.title.isEmpty ? "[卡片]" : "[卡片] \(card.title)"
        case .sharedComment(let c): c.commentText.isEmpty ? "[分享评论]" : "[分享评论] \(c.commentText)"
        }
    }

    /// Images and cards, which open in the shared-content viewer.
    var isShared: Bool {
        switch self {
        case .image, .card: true
        default: false
        }
    }

    private static func object(_ string: String) -> [String: Any]? {
        guard string.hasPrefix("{"), let data = string.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func string(in object: [String: Any], _ keys: String...) -> String {
        keys.lazy.compactMap { object[$0] as? String }.first { !$0.isEmpty } ?? ""
    }

    private static func number(in object: [String: Any], _ keys: String...) -> Double? {
        for key in keys {
            if let num = object[key] as? NSNumber { return num.doubleValue }
            if let str = object[key] as? String, let val = Double(str) { return val }
        }
        return nil
    }

    /// The first web URL in a payload, searching nested objects too.
    private static func url(
        in object: [String: Any],
        keys: [String] = ["image", "cover", "url", "thumbnail", "original", "link"]
    ) -> URL? {
        for key in keys {
            if let value = object[key] as? String, let url = URL(webImage: value),
               url.scheme == "https" { return url }
        }
        for value in object.values {
            if let nested = value as? [String: Any], let url = url(in: nested, keys: keys) { return url }
            if let list = value as? [[String: Any]], let first = list.first, let url = url(in: first, keys: keys) { return url }
        }
        return nil
    }
}

/// A card message: usually a shared note, sometimes a profile or another link.
nonisolated struct ChatCard: Hashable, Sendable {
    let title: String
    let imageURL: URL?
    /// Set when the card is a note that can be loaded in full.
    let note: SharedNoteLink?
}

/// A shared comment card (`type == "shareComment"`), showing the comment author, comment body/photo,
/// and the parent note it belongs to.
nonisolated struct SharedCommentCard: Hashable, Sendable {
    let authorName: String
    let commentText: String
    let commentImageURL: URL?
    let noteTitle: String
    let noteCoverURL: URL?
    let note: SharedNoteLink?
    let commentID: String?
}

/// `xhsdiscover://item/<note id>?…&xsec_source=…&xsec_token=…` or web `/explore/<id>` note link.
nonisolated struct SharedNoteLink: Hashable, Sendable {
    let id: String
    let xsecToken: String
    let xsecSource: String

    init(id: String, xsecToken: String, xsecSource: String = "pc_share") {
        self.id = id
        self.xsecToken = xsecToken
        self.xsecSource = xsecSource.isEmpty ? "pc_share" : xsecSource
    }

    init?(_ link: String) {
        let query = Self.parseQueryParams(from: link)
        var resolvedID: String?

        if let components = URLComponents(string: link) {
            let host = components.host ?? ""
            let parts = components.path.split(separator: "/").map(String.init)
            if host == "item" || host == "note" || host == "video_feed" {
                resolvedID = parts.first
            } else if host.contains("xiaohongshu.com") {
                if let idx = parts.firstIndex(where: { $0 == "explore" || $0 == "item" || $0 == "note" }),
                   idx + 1 < parts.count
                {
                    resolvedID = parts[idx + 1]
                }
            }
        }

        if resolvedID == nil || resolvedID?.isEmpty == true {
            resolvedID = query["note_id"] ?? query["noteId"] ?? query["item_id"] ?? query["itemId"] ?? query["source_note_id"]
        }

        guard let id = resolvedID, !id.isEmpty else { return nil }
        self.id = id
        xsecToken = query["xsec_token"] ?? query["xsecToken"] ?? query["note_xsec_token"] ?? ""
        let defaultSource = link.hasPrefix("xhsdiscover://") ? "app_share" : "pc_share"
        xsecSource = (query["xsec_source"] ?? query["xsecSource"]).flatMap { $0.isEmpty ? nil : $0 } ?? defaultSource
    }

    /// Parses query parameters from any URL or deep link string, matching Xiaohongshu's
    /// `extractLinkParams` (works even when the URL contains unescaped characters or custom schemes).
    static func parseQueryParams(from link: String) -> [String: String] {
        var result: [String: String] = [:]
        if let components = URLComponents(string: link), let items = components.queryItems {
            for item in items where result[item.name] == nil {
                result[item.name] = item.value ?? ""
            }
        }
        if result.isEmpty, let qIndex = link.firstIndex(of: "?") {
            let afterQ = link[link.index(after: qIndex)...]
            let queryPart = afterQ.split(separator: "#", maxSplits: 1).first.map(String.init) ?? String(afterQ)
            for pair in queryPart.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                guard let rawKey = kv.first else { continue }
                let key = String(rawKey).removingPercentEncoding ?? String(rawKey)
                let rawVal = kv.count > 1 ? String(kv[1]) : ""
                let val = rawVal.removingPercentEncoding ?? rawVal
                if result[key] == nil {
                    result[key] = val
                }
            }
        }
        // Check one level of nested redirect/target URL if xsec_token wasn't at the outer level.
        if result["xsec_token"] == nil {
            for nestedKey in ["url", "link", "target_url", "redirect_url", "schema"] {
                if let nested = result[nestedKey], nested.contains("?") {
                    for (k, v) in parseQueryParams(from: nested) where result[k] == nil && !v.isEmpty {
                        result[k] = v
                    }
                }
            }
        }
        return result
    }
}

nonisolated private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
