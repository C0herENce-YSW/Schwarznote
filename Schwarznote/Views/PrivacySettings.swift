//
//  PrivacySettings.swift
//  Schwarznote
//
//  Real, functional privacy management:
//  - Cloud-synced Xiaohongshu web privacy endpoints (ads personalization, auto-translate,
//    cloud browsing history clear, server-side user blocking & IM muting)
//  - Client-side real-time filtering enforced across Explore, Live, Comments, Messages, and Profile
//  - Real local storage/cache scanner & cleanup utilities
//

import AppKit
import Foundation
import Observation
import WebKit

// MARK: - Xiaohongshu Server Privacy Payloads

nonisolated struct ServerPrivacyConfig: Decodable, Sendable, Hashable {
    let type: String
    let status: Int

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        type = c.string("type") ?? ""
        status = c.value(Int.self, "status") ?? 0
    }
}

nonisolated struct ServerPrivacyConfigsPayload: Decodable, Sendable {
    let configs: [ServerPrivacyConfig]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        configs = c.value([ServerPrivacyConfig].self, "configs") ?? []
    }
}

nonisolated struct WebAutoTranslatePayload: Decodable, Sendable {
    let enabled: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        if let f = c.value(Bool.self, "flag") {
            enabled = f
        } else if let a = c.value(Bool.self, "autoTranslate") {
            enabled = a
        } else {
            enabled = c.value(Bool.self, "auto_translate") ?? false
        }
    }
}

nonisolated struct BrowseHistoryCountPayload: Decodable, Sendable {
    let count: Int

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        count = c.value(Int.self, "count") ?? c.value(Int.self, "total") ?? 0
    }
}

// MARK: - Persisted Blocked / Muted / Hidden User Record

struct PrivacyUserEntry: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let nickname: String
    let avatarURL: String?

    init(id: String, nickname: String, avatarURL: String? = nil) {
        self.id = id
        self.nickname = nickname
        self.avatarURL = avatarURL
    }

    init(author: Author) {
        self.id = author.id
        self.nickname = author.nickname
        self.avatarURL = author.avatarURL?.absoluteString
    }
}

// MARK: - Privacy Settings (Real Server Sync + Real In-App Enforcement)

@Observable
final class PrivacySettings {
    private enum Key {
        static let adsPersonalization = "privacy.v2.adsPersonalization"
        static let webAutoTranslate = "privacy.v2.webAutoTranslate"
        static let sendGPC = "privacy.sendGPC"

        static let blocklist = "privacy.v2.blocklist"
        static let mutedUsers = "privacy.v2.mutedUsers"
        static let hiddenAuthors = "privacy.v2.hiddenAuthors"
        static let blockedKeywords = "privacy.v2.blockedKeywords"

        static let protectionMode = "privacy.v2.protectionMode"
        static let hideSavedTab = "privacy.v2.hideSavedTab"
        static let hideLikedTab = "privacy.v2.hideLikedTab"
    }

    private let defaults = UserDefaults.standard

    // MARK: 云端同步状态
    private(set) var isSyncing = false
    private(set) var cloudSynced = false
    private(set) var browseHistoryCount: Int?
    var syncStatusMessage: String?
    var syncErrorMessage: String?

    // MARK: 云端真实隐私开关
    /// `ads_personalization` via `/api/redtrust/user/privacy/personalization` & `/pc_update`.
    var adsPersonalization: Bool {
        didSet { defaults.set(adsPersonalization, forKey: Key.adsPersonalization) }
    }
    /// `web_auto_translate` via `/api/sns/v1/user/privacy/web_auto_translate/info` & `/set`.
    var webAutoTranslate: Bool {
        didSet { defaults.set(webAutoTranslate, forKey: Key.webAutoTranslate) }
    }
    /// Appends `Sec-GPC: 1` & `DNT: 1` to API requests.
    var sendGPC: Bool {
        didSet { defaults.set(sendGPC, forKey: Key.sendGPC) }
    }

    // MARK: 黑名单 / 免打扰 / 内容屏蔽（云端拉黑 + 本地实时过滤）
    var blocklist: [PrivacyUserEntry] {
        didSet { saveEntries(blocklist, forKey: Key.blocklist) }
    }
    var mutedUsers: [PrivacyUserEntry] {
        didSet { saveEntries(mutedUsers, forKey: Key.mutedUsers) }
    }
    var hiddenAuthors: [PrivacyUserEntry] {
        didSet { saveEntries(hiddenAuthors, forKey: Key.hiddenAuthors) }
    }
    var blockedKeywords: [String] {
        didSet { defaults.set(blockedKeywords, forKey: Key.blockedKeywords) }
    }

    // MARK: 防打扰与防窥（应用内实时生效）
    /// Filters out unfollowed/stranger DMs & notifications in MessagesView.
    var protectionMode: Bool {
        didSet { defaults.set(protectionMode, forKey: Key.protectionMode) }
    }
    /// Hides the 收藏 tab in 我的主页.
    var hideSavedTab: Bool {
        didSet { defaults.set(hideSavedTab, forKey: Key.hideSavedTab) }
    }
    /// Hides the 赞过 tab in 我的主页.
    var hideLikedTab: Bool {
        didSet { defaults.set(hideLikedTab, forKey: Key.hideLikedTab) }
    }

    init() {
        let d = UserDefaults.standard
        adsPersonalization = d.object(forKey: Key.adsPersonalization) as? Bool ?? true
        webAutoTranslate = d.object(forKey: Key.webAutoTranslate) as? Bool ?? false
        sendGPC = d.object(forKey: Key.sendGPC) as? Bool ?? true

        blocklist = Self.loadEntries(from: d, forKey: Key.blocklist)
        mutedUsers = Self.loadEntries(from: d, forKey: Key.mutedUsers)
        hiddenAuthors = Self.loadEntries(from: d, forKey: Key.hiddenAuthors)
        blockedKeywords = d.stringArray(forKey: Key.blockedKeywords) ?? []

        protectionMode = d.object(forKey: Key.protectionMode) as? Bool ?? false
        hideSavedTab = d.object(forKey: Key.hideSavedTab) as? Bool ?? false
        hideLikedTab = d.object(forKey: Key.hideLikedTab) as? Bool ?? false
    }

    // MARK: - Cloud Sync Actions

    func syncFromServer(client: XHSClient) async {
        isSyncing = true
        syncErrorMessage = nil
        defer { isSyncing = false }

        var anySucceeded = false

        if let configs = try? await client.fetchPrivacyPersonalization() {
            if let ads = configs.first(where: { $0.type == "ads_personalization" }) {
                adsPersonalization = (ads.status == 1)
            }
            anySucceeded = true
        }

        if let translate = try? await client.fetchWebAutoTranslate() {
            webAutoTranslate = translate
            anySucceeded = true
        }

        if let count = try? await client.fetchBrowseHistoryCount() {
            browseHistoryCount = count
            anySucceeded = true
        }

        cloudSynced = anySucceeded
        if anySucceeded {
            syncStatusMessage = "已与小红书云端隐私状态同步"
        }
    }

    func updateAdsPersonalization(_ enabled: Bool, client: XHSClient, isLoggedIn: Bool) async {
        let previous = adsPersonalization
        adsPersonalization = enabled
        guard isLoggedIn else {
            syncErrorMessage = "请先登录后再同步到小红书云端"
            adsPersonalization = previous
            return
        }
        isSyncing = true
        syncErrorMessage = nil
        defer { isSyncing = false }
        do {
            try await client.setPrivacyPersonalization(type: "ads_personalization", enabled: enabled)
            syncStatusMessage = enabled ? "已开启个性化广告推荐（云端已生效）" : "已关闭个性化广告推荐（云端已生效）"
        } catch {
            adsPersonalization = previous
            syncErrorMessage = "云端同步失败：\(error.localizedDescription)"
        }
    }

    func updateWebAutoTranslate(_ enabled: Bool, client: XHSClient, isLoggedIn: Bool) async {
        let previous = webAutoTranslate
        webAutoTranslate = enabled
        guard isLoggedIn else {
            syncErrorMessage = "请先登录后再同步到小红书云端"
            webAutoTranslate = previous
            return
        }
        isSyncing = true
        syncErrorMessage = nil
        defer { isSyncing = false }
        do {
            try await client.setWebAutoTranslate(enabled)
            syncStatusMessage = enabled ? "已开启网页自动翻译（云端已生效）" : "已关闭网页自动翻译（云端已生效）"
        } catch {
            webAutoTranslate = previous
            syncErrorMessage = "云端同步失败：\(error.localizedDescription)"
        }
    }

    func clearCloudBrowseHistory(client: XHSClient, isLoggedIn: Bool) async {
        guard isLoggedIn else {
            syncErrorMessage = "请先登录后再清空云端浏览记录"
            return
        }
        isSyncing = true
        syncErrorMessage = nil
        defer { isSyncing = false }
        do {
            try await client.clearBrowseHistory(type: "note")
            try? await client.clearBrowseHistory(type: "live")
            browseHistoryCount = 0
            syncStatusMessage = "已清空小红书云端浏览记录"
        } catch {
            syncErrorMessage = "清空失败：\(error.localizedDescription)"
        }
    }

    /// Blocks a user on Xiaohongshu's server AND adds them to local real-time filtering.
    func blockUser(_ entry: PrivacyUserEntry, client: XHSClient, isLoggedIn: Bool) async {
        syncErrorMessage = nil
        if isLoggedIn && !entry.id.isEmpty {
            isSyncing = true
            defer { isSyncing = false }
            do {
                try await client.setUserBlocked(true, userID: entry.id)
                if !blocklist.contains(where: { $0.id == entry.id }) {
                    blocklist.insert(entry, at: 0)
                }
                syncStatusMessage = "已拉黑「\(entry.nickname)」（云端与本地均已生效）"
            } catch {
                syncErrorMessage = "拉黑失败：\(error.localizedDescription)"
            }
        } else {
            if !blocklist.contains(where: { $0.id == entry.id && $0.nickname == entry.nickname }) {
                blocklist.insert(entry, at: 0)
            }
            syncStatusMessage = "已将「\(entry.nickname)」加入本地屏蔽名单"
        }
    }

    /// Unblocks a user on Xiaohongshu's server AND removes them from local filtering.
    func unblockUser(_ entry: PrivacyUserEntry, client: XHSClient, isLoggedIn: Bool) async {
        syncErrorMessage = nil
        if isLoggedIn && !entry.id.isEmpty {
            isSyncing = true
            defer { isSyncing = false }
            do {
                try await client.setUserBlocked(false, userID: entry.id)
                blocklist.removeAll { $0.id == entry.id }
                syncStatusMessage = "已将「\(entry.nickname)」移出黑名单（云端已生效）"
            } catch {
                syncErrorMessage = "移出黑名单失败：\(error.localizedDescription)"
            }
        } else {
            blocklist.removeAll { $0.id == entry.id && $0.nickname == entry.nickname }
        }
    }

    /// Mutes a user's IM messages on Xiaohongshu's server AND filters locally.
    func muteUser(_ entry: PrivacyUserEntry, client: XHSClient, isLoggedIn: Bool) async {
        syncErrorMessage = nil
        if isLoggedIn && !entry.id.isEmpty {
            isSyncing = true
            defer { isSyncing = false }
            do {
                try await client.setUserMuted(true, userID: entry.id)
                if !mutedUsers.contains(where: { $0.id == entry.id }) {
                    mutedUsers.insert(entry, at: 0)
                }
                syncStatusMessage = "已将「\(entry.nickname)」设为消息免打扰（云端已生效）"
            } catch {
                syncErrorMessage = "设置免打扰失败：\(error.localizedDescription)"
            }
        } else {
            if !mutedUsers.contains(where: { $0.id == entry.id && $0.nickname == entry.nickname }) {
                mutedUsers.insert(entry, at: 0)
            }
        }
    }

    func unmuteUser(_ entry: PrivacyUserEntry, client: XHSClient, isLoggedIn: Bool) async {
        syncErrorMessage = nil
        if isLoggedIn && !entry.id.isEmpty {
            isSyncing = true
            defer { isSyncing = false }
            do {
                try await client.setUserMuted(false, userID: entry.id)
                mutedUsers.removeAll { $0.id == entry.id }
                syncStatusMessage = "已取消「\(entry.nickname)」消息免打扰（云端已生效）"
            } catch {
                syncErrorMessage = "取消免打扰失败：\(error.localizedDescription)"
            }
        } else {
            mutedUsers.removeAll { $0.id == entry.id && $0.nickname == entry.nickname }
        }
    }

    func addHiddenAuthor(_ entry: PrivacyUserEntry) {
        guard !hiddenAuthors.contains(where: { $0.id == entry.id && $0.nickname == entry.nickname }) else { return }
        hiddenAuthors.insert(entry, at: 0)
        syncStatusMessage = "已屏蔽「\(entry.nickname)」，其笔记与评论已隐藏"
    }

    func removeHiddenAuthor(_ entry: PrivacyUserEntry) {
        hiddenAuthors.removeAll { $0.id == entry.id && $0.nickname == entry.nickname }
    }

    func addBlockedKeyword(_ keyword: String) {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !blockedKeywords.contains(trimmed) else { return }
        blockedKeywords.insert(trimmed, at: 0)
    }

    func removeBlockedKeyword(_ keyword: String) {
        blockedKeywords.removeAll { $0 == keyword }
    }

    // MARK: - Real-Time In-App Content Filtering

    private func isUserFiltered(id: String, nickname: String) -> Bool {
        let combined = blocklist + hiddenAuthors
        guard !combined.isEmpty else { return false }
        return combined.contains { entry in
            (!entry.id.isEmpty && entry.id == id)
                || (!entry.nickname.isEmpty && entry.nickname == nickname)
        }
    }

    private func matchesBlockedKeyword(_ text: String) -> Bool {
        guard !blockedKeywords.isEmpty, !text.isEmpty else { return false }
        return blockedKeywords.contains { text.localizedCaseInsensitiveContains($0) }
    }

    func shouldHide(note: Note) -> Bool {
        if isUserFiltered(id: note.author.id, nickname: note.author.nickname) { return true }
        if matchesBlockedKeyword(note.title) { return true }
        return false
    }

    func shouldHide(room: LiveRoom) -> Bool {
        if isUserFiltered(id: room.host.id, nickname: room.host.nickname) { return true }
        if matchesBlockedKeyword(room.title) { return true }
        return false
    }

    func shouldHide(comment: Comment) -> Bool {
        if isUserFiltered(id: comment.author.id, nickname: comment.author.nickname) { return true }
        if matchesBlockedKeyword(comment.content) { return true }
        return false
    }

    func shouldHide(chat: Chat) -> Bool {
        if isUserFiltered(id: chat.user.id, nickname: chat.user.nickname) { return true }
        if mutedUsers.contains(where: { !$0.id.isEmpty && $0.id == chat.user.id }) { return true }
        return false
    }

    func shouldHide(notification: NotificationMessage) -> Bool {
        if let user = notification.user, isUserFiltered(id: user.id, nickname: user.nickname) { return true }
        if let content = notification.content, matchesBlockedKeyword(content) { return true }
        return false
    }

    // MARK: - Persistence Helpers

    private func saveEntries(_ entries: [PrivacyUserEntry], forKey key: String) {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        defaults.set(data, forKey: key)
    }

    private static func loadEntries(from defaults: UserDefaults, forKey key: String) -> [PrivacyUserEntry] {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([PrivacyUserEntry].self, from: data)
        else { return [] }
        return decoded
    }
}

// MARK: - Storage & Cache Manager

@Observable
final class StorageManager {
    private(set) var imageCacheBytes: Int64 = 0
    private(set) var webAndChatCacheBytes: Int64 = 0
    private(set) var draftsBytes: Int64 = 0
    private(set) var draftCount: Int = 0
    private(set) var isScanning = false
    private(set) var isCleaning = false
    var lastCleanedMessage: String?

    var totalBytes: Int64 {
        imageCacheBytes + webAndChatCacheBytes + draftsBytes
    }

    func refresh() async {
        isScanning = true
        defer { isScanning = false }

        let decodedBytes = await ImageDecodeCache.shared.estimatedBytes()
        let sharedURLCacheBytes = Int64(URLCache.shared.currentDiskUsage + URLCache.shared.currentMemoryUsage)

        let (appCacheDirBytes, webKitCacheBytes) = await Task.detached(priority: .utility) {
            let fm = FileManager.default
            let cachesURL = fm.urls(for: .cachesDirectory, in: .userDomainMask).first
            let bundleID = Bundle.main.bundleIdentifier ?? "com.seal-yue.Zwartnote"
            let appCache = cachesURL?.appendingPathComponent(bundleID, isDirectory: true)
            let webKitCache = cachesURL?.appendingPathComponent("WebKit", isDirectory: true)

            let appBytes = appCache.map { Self.directorySize(at: $0) } ?? 0
            let wkBytes = webKitCache.map { Self.directorySize(at: $0) } ?? 0
            return (appBytes, wkBytes)
        }.value

        let draftData = UserDefaults.standard.data(forKey: "schwarznote.publishDrafts.v1")
        let decodedDrafts = draftData.flatMap { try? JSONDecoder().decode([PublishDraft].self, from: $0) } ?? []

        imageCacheBytes = max(decodedBytes + sharedURLCacheBytes, appCacheDirBytes)
        webAndChatCacheBytes = webKitCacheBytes
        draftsBytes = Int64(draftData?.count ?? 0)
        draftCount = decodedDrafts.count
    }

    /// Clears image decode cache, URLCache, and app caches (preserves login cookies).
    func clearImageCache() async {
        isCleaning = true
        defer { isCleaning = false }

        await ImageDecodeCache.shared.clearCache()
        await Task.detached(priority: .utility) {
            let fm = FileManager.default
            let bundleID = Bundle.main.bundleIdentifier ?? "com.seal-yue.Zwartnote"
            if let cachesURL = fm.urls(for: .cachesDirectory, in: .userDomainMask).first {
                let appCache = cachesURL.appendingPathComponent(bundleID, isDirectory: true)
                Self.removeChildren(of: appCache)
            }
        }.value

        await refresh()
        lastCleanedMessage = "已清理图片与网络缓存"
    }

    /// Clears WebKit disk/memory caches & chat local session data while strictly preserving login cookies.
    func clearWebAndChatCache() async {
        isCleaning = true
        defer { isCleaning = false }

        WebChatSender.shared.reset()
        let types: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeOfflineWebApplicationCache,
            WKWebsiteDataTypeFetchCache,
            WKWebsiteDataTypeIndexedDBDatabases,
            WKWebsiteDataTypeLocalStorage,
            WKWebsiteDataTypeSessionStorage,
        ]
        await WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast)

        await refresh()
        lastCleanedMessage = "已清理聊天记录与网页缓存（登录状态已保留）"
    }

    /// Clears local saved publish drafts.
    func clearDrafts() async {
        isCleaning = true
        defer { isCleaning = false }

        UserDefaults.standard.removeObject(forKey: "schwarznote.publishDrafts.v1")
        await refresh()
        lastCleanedMessage = "已清空本地草稿箱"
    }

    /// One-click cleanup of image + web/chat caches (keeps drafts and login cookies).
    func clearAllCaches() async {
        isCleaning = true
        defer { isCleaning = false }

        await ImageDecodeCache.shared.clearCache()
        WebChatSender.shared.reset()

        let types: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeOfflineWebApplicationCache,
            WKWebsiteDataTypeFetchCache,
            WKWebsiteDataTypeIndexedDBDatabases,
            WKWebsiteDataTypeLocalStorage,
            WKWebsiteDataTypeSessionStorage,
        ]
        await WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast)

        await Task.detached(priority: .utility) {
            let fm = FileManager.default
            let bundleID = Bundle.main.bundleIdentifier ?? "com.seal-yue.Zwartnote"
            if let cachesURL = fm.urls(for: .cachesDirectory, in: .userDomainMask).first {
                let appCache = cachesURL.appendingPathComponent(bundleID, isDirectory: true)
                Self.removeChildren(of: appCache)
            }
        }.value

        await refresh()
        lastCleanedMessage = "已一键清理全部缓存（登录状态与草稿已保留）"
    }

    static func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }

    private nonisolated static func directorySize(at url: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                  values.isRegularFile == true
            else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }

    private nonisolated static func removeChildren(of url: URL) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) else { return }
        for item in items {
            try? fm.removeItem(at: item)
        }
    }
}
