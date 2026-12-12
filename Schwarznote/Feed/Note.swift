//
//  Note.swift
//  Schwarznote
//

import SwiftUI

nonisolated struct Author: Hashable, Sendable, Decodable {
    let id: String
    let nickname: String
    let avatarURL: URL?
    /// Opens the user's profile; notes carry one for their author.
    let xsecToken: String?

    init(id: String, nickname: String, avatarURL: URL?, xsecToken: String? = nil) {
        self.id = id
        self.nickname = nickname
        self.avatarURL = avatarURL
        self.xsecToken = xsecToken
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = c.string("user_id", "userid") ?? ""
        nickname = c.string("nickname", "nick_name") ?? ""
        avatarURL = URL(webImage: c.string("avatar", "image", "images"))
        xsecToken = c.string("xsec_token")
    }
}

/// One card of `POST /api/sns/web/v1/homefeed` → data.items, or of a user's posted notes
/// (`GET /api/sns/web/v1/user_posted` → data.notes), which has the card's fields at the top level.
nonisolated struct Note: Identifiable, Hashable, Sendable, Decodable {
    let id: String
    /// Needed later to open the note's detail.
    let xsecToken: String?
    let title: String
    let author: Author
    let coverURL: URL?
    /// Cover width / height, used to size cards in the waterfall.
    let coverAspectRatio: CGFloat
    /// Already formatted by the server, e.g. "453" or "1.2万".
    var likes: String
    var liked: Bool
    let isVideo: Bool

    private struct NotANote: Error {}

    init(id: String, xsecToken: String?, title: String, author: Author, coverURL: URL?,
         coverAspectRatio: CGFloat = 3.0 / 4.0, likes: String = "0", liked: Bool = false, isVideo: Bool = false) {
        self.id = id
        self.xsecToken = xsecToken
        self.title = title
        self.author = author
        self.coverURL = coverURL
        self.coverAspectRatio = coverAspectRatio
        self.likes = likes
        self.liked = liked
        self.isVideo = isVideo
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.string("id", "note_id"), c.string("model_type") ?? "note" == "note",
              let card = c.nested("note_card") ?? (c.contains(AnyKey("note_id")) ? c : nil)
        else { throw NotANote() }
        self.id = id
        xsecToken = c.string("xsec_token")
        title = card.string("display_title") ?? ""
        author = try card.decode(Author.self, forKey: AnyKey("user"))
        let cover = card.nested("cover")
        coverURL = URL(webImage: cover?.string("url_default", "url_pre", "url"))
        if let width = cover?.double("width"), let height = cover?.double("height"), width > 0, height > 0 {
            coverAspectRatio = width / height
        } else {
            coverAspectRatio = 3.0 / 4.0
        }
        let interact = card.nested("interact_info")
        likes = interact?.string("liked_count") ?? "0"
        liked = interact?.value(Bool.self, "liked") ?? false
        isVideo = card.string("type") == "video"
    }
}

extension Pager where Item == Note {
    /// Optimistically toggles a note's like state directly from a feed grid, rolling back on failure.
    /// Returns an error description if the request failed, or `nil` on success.
    @discardableResult
    func toggleLike(of note: Note, client: XHSClient) async -> String? {
        let newLiked = !note.liked
        let newLikes = note.likes.adjustedCount(by: newLiked ? 1 : -1)
        update(note.id) {
            $0.liked = newLiked
            $0.likes = newLikes
        }
        do {
            try await client.setLiked(newLiked, noteID: note.id)
            return nil
        } catch {
            update(note.id) {
                $0.liked = note.liked
                $0.likes = note.likes
            }
            return error.localizedDescription
        }
    }
}

/// Feed channels, in the same order as the web explore page.
enum Channel: String, CaseIterable, Identifiable, Sendable {
    case recommend = "推荐"
    case fashion = "穿搭"
    case food = "美食"
    case makeup = "彩妆"
    case movies = "影视"
    case career = "职场"
    case emotion = "情感"
    case home = "家居"
    case games = "游戏"
    case travel = "旅行"
    case fitness = "健身"

    var id: String { rawValue }

    /// `category` for the homefeed request; the same on both sites.
    var category: String {
        switch self {
        case .recommend: "homefeed_recommend"
        case .fashion: "homefeed.fashion_v3"
        case .food: "homefeed.food_v3"
        case .makeup: "homefeed.cosmetics_v3"
        case .movies: "homefeed.movie_and_tv_v3"
        case .career: "homefeed.career_v3"
        case .emotion: "homefeed.love_v3"
        case .home: "homefeed.household_product_v3"
        case .games: "homefeed.gaming_v3"
        case .travel: "homefeed.travel_v3"
        case .fitness: "homefeed.fitness_v3"
        }
    }
}
