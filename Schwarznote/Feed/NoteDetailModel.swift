//
//  NoteDetailModel.swift
//  Schwarznote
//

import Foundation
import Observation

/// State of one open note: detail, comments, and the like / collect / comment actions.
/// Actions update the screen first and roll back if the server refuses.
@Observable
final class NoteDetailModel: Identifiable {
    let note: Note
    /// Where the note was opened from: "pc_feed" for feed cards, the share link's source for 私信.
    private(set) var xsecSource: String
    /// Optional comment ID to pin to the top of the comment list (when opened from a shared comment).
    let topCommentID: String
    private(set) var detail: NoteDetail?
    private(set) var loadError: String?
    /// Shown as an alert when an action fails.
    var actionError: String?
    /// Notifies the parent feed when the note's like state changes so cards stay in sync.
    var onLikeChange: ((Bool, String) -> Void)?
    let comments = Pager<Comment>()

    private var xsecToken: String { note.xsecToken ?? "" }

    init(note: Note, xsecSource: String = "pc_feed", topCommentID: String = "") {
        self.note = note
        self.xsecSource = xsecSource
        self.topCommentID = topCommentID
    }

    /// Detail and comments.
    func load(client: XHSClient) async {
        await loadDetail(client: client)
        let id = note.id
        let token = xsecToken
        let source = xsecSource
        let pinnedCommentID = topCommentID
        await comments.reset { cursor, _ in
            try await client.comments(
                noteID: id,
                xsecToken: token,
                xsecSource: source,
                cursor: cursor,
                topCommentID: pinnedCommentID
            )
        }
    }

    /// Just the detail, once; enough for the 私信 viewer.
    func loadDetail(client: XHSClient) async {
        guard detail == nil else { return }
        loadError = nil
        do {
            detail = try await client.noteDetail(id: note.id, xsecToken: xsecToken, xsecSource: xsecSource)
        } catch let firstError {
            // Shared comment / DM links occasionally omit `xsec_source`; retry common sources with the same token.
            if !xsecToken.isEmpty {
                let fallbacks = ["app_share", "pc_chat", "pc_share", "pc_feed"].filter { $0 != xsecSource }
                for candidate in fallbacks {
                    if let recovered = try? await client.noteDetail(id: note.id, xsecToken: xsecToken, xsecSource: candidate) {
                        xsecSource = candidate
                        detail = recovered
                        return
                    }
                }
            }
            loadError = firstError.localizedDescription
        }
    }

    func toggleLike(client: XHSClient) async {
        guard let before = detail else { return }
        let liked = !before.liked
        let likes = before.likes.adjustedCount(by: liked ? 1 : -1)
        detail?.liked = liked
        detail?.likes = likes
        onLikeChange?(liked, likes)
        do {
            try await client.setLiked(liked, noteID: note.id)
        } catch {
            detail = before
            onLikeChange?(before.liked, before.likes)
            actionError = error.localizedDescription
        }
    }

    func toggleCollect(client: XHSClient) async {
        guard let before = detail else { return }
        let collected = !before.collected
        detail?.collected = collected
        detail?.collects = before.collects.adjustedCount(by: collected ? 1 : -1)
        do {
            try await client.setCollected(collected, noteID: note.id)
        } catch {
            detail = before
            actionError = error.localizedDescription
        }
    }

    /// Follows or unfollows the note's author.
    func setFollowing(_ following: Bool, client: XHSClient) async {
        guard let before = detail?.relation else { return }
        // Read the ID first: assigning `detail?.relation` while the right-hand side still reads
        // `detail` is an overlapping access, which crashes.
        let userID = detail?.author.id ?? note.author.id
        detail?.relation = before.with(following: following)
        do {
            let relation = try await client.setFollowing(following, userID: userID, current: before)
            detail?.relation = relation
        } catch {
            detail?.relation = before
            actionError = error.localizedDescription
        }
    }

    /// The author's profile, which keeps this note's follow button in step.
    func makeAuthorProfile() -> UserProfileModel {
        let profile = UserProfileModel(author: detail?.author ?? note.author, relation: detail?.relation ?? .none,
                                       fallbackToken: note.xsecToken)
        profile.onRelationChange = { [weak self] relation in self?.detail?.relation = relation }
        return profile
    }

    func toggleLike(of comment: Comment, client: XHSClient) async {
        let liked = !comment.liked
        editComment(comment.id) {
            $0.liked = liked
            $0.likes = comment.likes.adjustedCount(by: liked ? 1 : -1)
        }
        do {
            try await client.setCommentLiked(liked, noteID: note.id, commentID: comment.id)
        } catch {
            editComment(comment.id) {
                $0.liked = comment.liked
                $0.likes = comment.likes
            }
            actionError = error.localizedDescription
        }
    }

    /// Returns true when the comment was posted.
    func post(_ text: String, replyingTo target: Comment?, atUsers: [Author] = [], client: XHSClient) async -> Bool {
        do {
            let comment = try await client.postComment(
                noteID: note.id,
                content: text,
                replyTo: target?.id,
                atUsers: atUsers
            )
            if let target {
                comments.update(rootID(of: target.id)) { $0.replies.append(comment) }
            } else {
                comments.prepend(comment)
            }
            let count = detail?.commentCount.adjustedCount(by: 1) ?? "1"
            detail?.commentCount = count
            return true
        } catch {
            actionError = error.localizedDescription
            return false
        }
    }

    func loadMoreReplies(for root: Comment, client: XHSClient) async {
        do {
            let page = try await client.replies(
                noteID: note.id, rootID: root.id, xsecToken: xsecToken, cursor: root.repliesCursor
            )
            comments.update(root.id) { root in
                let known = Set(root.replies.map(\.id))
                root.replies += page.comments.filter { !known.contains($0.id) }
                root.repliesCursor = page.cursor
                root.hasMoreReplies = page.hasMore
            }
        } catch {
            actionError = error.localizedDescription
        }
    }

    /// The top-level comment that is `id` or contains it as a reply.
    private func rootID(of id: String) -> String {
        comments.items.first { $0.id == id || $0.replies.contains { $0.id == id } }?.id ?? id
    }

    private func editComment(_ id: String, _ change: (inout Comment) -> Void) {
        comments.update(rootID(of: id)) { root in
            if root.id == id {
                change(&root)
            } else if let index = root.replies.firstIndex(where: { $0.id == id }) {
                change(&root.replies[index])
            }
        }
    }
}
