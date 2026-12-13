//
//  RichNoteText.swift
//  Schwarznote
//
//  Parses Xiaohongshu note bodies and comments into interactive AttributedStrings with clickable
//  #topics and @mentions, plus a modal TopicSearchSheet for exploring clicked topics or mentions.
//

import AppKit
import SwiftUI

/// An interactive link embedded inside note body or comment text.
enum NoteLink: Hashable {
    case topic(String)
    case mention(Author)

    private static let scheme = "schwarznote"

    var url: URL? {
        var components = URLComponents()
        components.scheme = Self.scheme
        switch self {
        case .topic(let name):
            components.host = "topic"
            components.queryItems = [URLQueryItem(name: "name", value: name)]
        case .mention(let author):
            components.host = "mention"
            var items = [
                URLQueryItem(name: "id", value: author.id),
                URLQueryItem(name: "name", value: author.nickname),
            ]
            if let token = author.xsecToken, !token.isEmpty {
                items.append(URLQueryItem(name: "token", value: token))
            }
            components.queryItems = items
        }
        return components.url
    }

    init?(url: URL) {
        guard url.scheme == Self.scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        let query = Dictionary((components.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { first, _ in first }
        switch components.host {
        case "topic":
            guard let name = query["name"], !name.isEmpty else { return nil }
            self = .topic(name)
        case "mention":
            let id = query["id"] ?? ""
            let name = query["name"] ?? ""
            let token = query["token"].flatMap { $0.isEmpty ? nil : $0 }
            guard !id.isEmpty || !name.isEmpty else { return nil }
            self = .mention(Author(id: id, nickname: name, avatarURL: nil, xsecToken: token))
        default:
            return nil
        }
    }
}

/// Renders note text or comment text with clickable `#话题`, `@用户` inline links,
/// and official Xiaohongshu inline emoji images (e.g. `[笑哭R]`, `[赞R]`, `[doge]`).
struct RichNoteText: View {
    let rawText: String
    var tags: [NoteTag] = []
    var mentions: [Author] = []
    var replyPrefix: (nickname: String, author: Author?)? = nil
    var emojiSize: CGFloat = 18
    let onOpenLink: (NoteLink) -> Void

    /// Pre-compiled regex for the common case (no custom tags/mentions), avoiding per-row compilation.
    private static let baseRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"#([^#\r\n]+)\[话题\]#|\[[^\[\]\r\n]{1,12}\]|@([^\s@#.,!?;:，。！？；：、（）()【】\[\]]{1,30})"#,
        options: []
    )

    private final class SegmentBox: NSObject {
        let segments: [Segment]
        let hasEmoji: Bool
        init(segments: [Segment]) {
            self.segments = segments
            self.hasEmoji = segments.contains {
                if case .emoji = $0 { return true }
                return false
            }
        }
    }

    private static let segmentCache: NSCache<NSString, SegmentBox> = {
        let cache = NSCache<NSString, SegmentBox>()
        cache.countLimit = 400
        return cache
    }()

    var body: some View {
        // Ultra-fast path for plain comments with no special tokens, tags, or reply prefix.
        if tags.isEmpty, replyPrefix == nil,
           !rawText.contains("#"), !rawText.contains("["), !rawText.contains("@")
        {
            Text(rawText)
                .textSelection(.enabled)
        } else {
            let box = Self.cachedSegments(
                rawText: rawText,
                tags: tags,
                mentions: mentions,
                replyPrefix: replyPrefix
            )
            // Only subscribe to emojiStore.revision when this text actually contains official emojis.
            let _ = box.hasEmoji ? XHSEmojiStore.shared.revision : 0
            Self.composeText(from: box.segments, emojiSize: emojiSize)
                .textSelection(.enabled)
                .environment(\.openURL, OpenURLAction { url in
                    if let link = NoteLink(url: url) {
                        onOpenLink(link)
                        return .handled
                    }
                    return .systemAction
                })
        }
    }

    private enum Segment {
        case text(AttributedString)
        case emoji(String)
    }

    private static func composeText(from segments: [Segment], emojiSize: CGFloat) -> Text {
        let emojiStore = XHSEmojiStore.shared
        var combined = Text("")
        for segment in segments {
            switch segment {
            case .text(let attr):
                combined = combined + Text(attr)
            case .emoji(let token):
                if let cgImage = emojiStore.inlineCGImage(for: token, pointSize: emojiSize) {
                    combined = combined + Text(Image(decorative: cgImage, scale: 2.0)).baselineOffset(-3)
                } else {
                    combined = combined + Text(token)
                }
            }
        }
        return combined
    }

    private static func cachedSegments(
        rawText: String,
        tags: [NoteTag],
        mentions: [Author],
        replyPrefix: (nickname: String, author: Author?)?
    ) -> SegmentBox {
        let key: NSString
        if tags.isEmpty && mentions.isEmpty && replyPrefix == nil {
            key = rawText as NSString
        } else {
            let tagKey = tags.map(\.name).joined(separator: ",")
            let mentionKey = mentions.map { "\($0.id):\($0.nickname)" }.joined(separator: ",")
            let replyKey = replyPrefix.map { "\($0.nickname):\($0.author?.id ?? "")" } ?? ""
            key = "\(rawText)\u{1F}\(tagKey)\u{1F}\(mentionKey)\u{1F}\(replyKey)" as NSString
        }

        if let cached = segmentCache.object(forKey: key) {
            return cached
        }
        let built = SegmentBox(
            segments: buildSegments(rawText: rawText, tags: tags, mentions: mentions, replyPrefix: replyPrefix)
        )
        segmentCache.setObject(built, forKey: key)
        return built
    }

    private static func buildSegments(
        rawText: String,
        tags: [NoteTag] = [],
        mentions: [Author] = [],
        replyPrefix: (nickname: String, author: Author?)? = nil
    ) -> [Segment] {
        var segments: [Segment] = []
        var buffer = AttributedString()

        func flushBuffer() {
            if !buffer.characters.isEmpty {
                segments.append(.text(buffer))
                buffer = AttributedString()
            }
        }

        if let replyPrefix {
            var prefix = AttributedString("回复 ")
            prefix.foregroundColor = .secondary
            buffer.append(prefix)

            var target = AttributedString(replyPrefix.nickname)
            target.font = .callout.bold()
            if let author = replyPrefix.author, let url = NoteLink.mention(author).url {
                target.link = url
                target.foregroundColor = Color(nsColor: .linkColor)
            }
            buffer.append(target)

            var colon = AttributedString("：")
            colon.foregroundColor = .secondary
            buffer.append(colon)
        }

        let sortedMentions = mentions
            .filter { !$0.nickname.isEmpty }
            .sorted { $0.nickname.count > $1.nickname.count }
        let mentionByName = Dictionary(sortedMentions.map { ($0.nickname, $0) }) { first, _ in first }

        let sortedTags = tags
            .map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .sorted { $0.count > $1.count }

        let regex: NSRegularExpression?
        if sortedMentions.isEmpty && sortedTags.isEmpty {
            regex = baseRegex
        } else {
            var patterns: [String] = [
                #"#([^#\r\n]+)\[话题\]#"#,
                #"\[[^\[\]\r\n]{1,12}\]"#,
            ]
            for author in sortedMentions {
                patterns.append("@" + NSRegularExpression.escapedPattern(for: author.nickname))
            }
            for tagName in sortedTags {
                patterns.append("#" + NSRegularExpression.escapedPattern(for: tagName) + #"(?!\[话题\]#)"#)
            }
            patterns.append(#"@([^\s@#.,!?;:，。！？；：、（）()【】\[\]]{1,30})"#)
            regex = try? NSRegularExpression(pattern: patterns.joined(separator: "|"), options: [])
        }
        var seenTopics: Set<String> = []

        if let regex {
            let nsText = rawText as NSString
            let fullRange = NSRange(location: 0, length: nsText.length)
            var cursor = 0

            for match in regex.matches(in: rawText, options: [], range: fullRange) {
                let range = match.range
                if range.location > cursor {
                    let plain = nsText.substring(with: NSRange(location: cursor, length: range.location - cursor))
                    buffer.append(AttributedString(plain))
                }

                let token = nsText.substring(with: range)
                if token.hasPrefix("#") && token.hasSuffix("[话题]#") {
                    let topic = String(token.dropFirst().dropLast(5)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !topic.isEmpty {
                        seenTopics.insert(topic)
                        buffer.append(makeLink("#\(topic)", link: .topic(topic)))
                        let nextLoc = range.location + range.length
                        if nextLoc < nsText.length {
                            let nextChar = nsText.substring(with: NSRange(location: nextLoc, length: 1))
                            if nextChar.rangeOfCharacter(from: .whitespacesAndNewlines) == nil {
                                buffer.append(AttributedString(" "))
                            }
                        }
                    }
                } else if token.hasPrefix("[") && token.hasSuffix("]"), XHSEmojiCatalog.urlByToken[token] != nil {
                    flushBuffer()
                    segments.append(.emoji(token))
                } else if token.hasPrefix("@") {
                    let name = String(token.dropFirst())
                    let author = mentionByName[name] ?? Author(id: "", nickname: name, avatarURL: nil)
                    buffer.append(makeLink("@\(name)", link: .mention(author)))
                } else if token.hasPrefix("#") {
                    let topic = String(token.dropFirst())
                    seenTopics.insert(topic)
                    buffer.append(makeLink("#\(topic)", link: .topic(topic)))
                } else {
                    buffer.append(AttributedString(token))
                }

                cursor = range.location + range.length
            }

            if cursor < nsText.length {
                let tail = nsText.substring(with: NSRange(location: cursor, length: nsText.length - cursor))
                buffer.append(AttributedString(tail))
            }
        } else {
            buffer.append(AttributedString(rawText.replacingOccurrences(of: "[话题]#", with: " ")))
        }

        // Append any tags from `tag_list` that weren't already embedded in `desc`.
        let missingTags = tags
            .map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !seenTopics.contains($0) }
        if !missingTags.isEmpty {
            if !segments.isEmpty || !buffer.characters.isEmpty {
                buffer.append(AttributedString("\n"))
            }
            for (offset, name) in missingTags.enumerated() {
                if offset > 0 { buffer.append(AttributedString(" ")) }
                buffer.append(makeLink("#\(name)", link: .topic(name)))
            }
        }

        flushBuffer()
        return segments
    }

    private static func makeLink(_ label: String, link: NoteLink) -> AttributedString {
        var text = AttributedString(label)
        text.foregroundColor = Color(nsColor: .linkColor)
        if let url = link.url {
            text.link = url
        }
        return text
    }
}

// MARK: - Topic / Mention Search Sheet

/// Drives `.sheet(item:)` when a user clicks a `#话题` or an unlinked `@用户` in a note or comment.
struct TopicSearchQuery: Identifiable, Hashable {
    let keyword: String
    let scope: SearchScope

    var id: String { "\(scope.rawValue):\(keyword)" }
    var title: String { scope == .notes ? "#\(keyword)" : "@\(keyword)" }
}

/// Modal search viewer for a clicked `#话题` (notes) or `@用户` fallback (users), so the user
/// can browse related notes or find the mentioned account without losing their place.
struct TopicSearchSheet: View {
    let query: TopicSearchQuery

    @Environment(AuthModel.self) private var auth
    @Environment(AppearanceSettings.self) private var appearance
    @Environment(\.dismiss) private var dismiss
    @State private var model = SearchModel()
    @State private var selectedNote: Note?
    @State private var selectedUser: UserProfileModel?
    @State private var actionError: String?

    private let noteColumns = [GridItem(.adaptive(minimum: 185, maximum: 240), spacing: 16)]
    private let userColumns = [GridItem(.adaptive(minimum: 320, maximum: 480), spacing: 14)]

    var body: some View {
        SecondaryPageContainer(item: selectedNote, hidesTopBar: false) {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Text(query.title)
                        .appFont(.title3Bold)
                        .lineLimit(1)

                    Spacer()

                    if model.scope == .notes {
                        ChipBar(items: SearchSort.allCases, title: \.title, selection: $model.sort)
                            .fixedSize(horizontal: true, vertical: false)
                        Divider().frame(height: 18)
                        ChipBar(items: SearchNoteType.allCases, title: \.title, selection: $model.noteType)
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .contentShape(Circle())
                            .liquidGlass(Circle(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .help("关闭 (Esc)")
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch model.scope {
                        case .notes: noteResults
                        case .users: userResults
                        }
                    }
                    .padding(20)
                }
            }
        } detail: { note in
            NoteDetailView(
                note: note,
                xsecSource: "pc_search",
                onBack: { selectedNote = nil },
                onLikeChange: { liked, likes in
                    model.results.update(note.id) {
                        $0.liked = liked
                        $0.likes = likes
                    }
                }
            )
        }
        .frame(minWidth: 900, idealWidth: 1040, minHeight: 620, idealHeight: 720)
        .background(appearance.backgroundColor)
        .dismissSheetOnOutsideClick { dismiss() }
        .task(id: "\(query.id)-\(model.sort.rawValue)-\(model.noteType.rawValue)") {
            model.scope = query.scope
            await model.search(query.keyword, client: auth.client)
        }
        .sheet(item: $selectedUser) { profile in
            UserProfileView(model: profile)
        }
        .alert("操作失败", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("好") {}
        } message: {
            Text(actionError ?? "")
        }
    }

    @ViewBuilder
    private var noteResults: some View {
        let pager = model.results
        if pager.items.isEmpty, let error = pager.error {
            ErrorView(message: error) { await pager.retry() }
        } else if pager.items.isEmpty, !pager.isLoading {
            ContentUnavailableView("没有找到“\(query.title)”相关的笔记", systemImage: "number")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
        }

        LazyVGrid(columns: noteColumns, spacing: 18) {
            ForEach(pager.items) { note in
                NoteCard(
                    note: note,
                    onOpen: { selectedNote = note },
                    onToggleLike: {
                        guard auth.isLoggedIn else {
                            actionError = "请先在“我”页面登录账号"
                            return
                        }
                        let client = auth.client
                        Task {
                            if let error = await pager.toggleLike(of: note, client: client) {
                                actionError = error
                            }
                        }
                    }
                )
                .task { await pager.loadMoreIfNeeded(current: note) }
            }
        }

        if pager.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        }
    }

    @ViewBuilder
    private var userResults: some View {
        let pager = model.users
        if pager.items.isEmpty, let error = pager.error {
            ErrorView(message: error) { await pager.retry() }
        } else if pager.items.isEmpty, !pager.isLoading {
            ContentUnavailableView("没有找到“\(query.title)”相关的用户", systemImage: "person.slash")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
        }

        LazyVGrid(columns: userColumns, spacing: 14) {
            ForEach(pager.items) { user in
                Button {
                    selectedUser = UserProfileModel(author: user.author, relation: user.relation,
                                                    fallbackToken: nil, xsecSource: "pc_search")
                } label: {
                    HStack(spacing: 14) {
                        AvatarView(author: user.author, size: 48)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(user.author.nickname)
                                .appFont(.headline)
                                .lineLimit(1)
                            let details = [user.redID.map { "小红书号：\($0)" },
                                           user.fans.map { "粉丝 \($0)" },
                                           user.noteCount.map { "笔记 \($0)" }].compactMap { $0 }
                            if !details.isEmpty {
                                Text(details.joined(separator: "  ·  "))
                                    .appFont(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .liquidGlass(RoundedRectangle(cornerRadius: 14, style: .continuous), interactive: true)
                }
                .buttonStyle(NoteCardButtonStyle())
                .task { await pager.loadMoreIfNeeded(current: user) }
            }
        }

        if pager.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        }
    }
}
