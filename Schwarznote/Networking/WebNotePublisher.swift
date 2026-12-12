//
//  WebNotePublisher.swift
//  Schwarznote
//
//  Native Publish data models, local draft store, headless background publisher (drives Xiaohongshu's
//  authenticated Creator Center upload & publish flow silently without displaying a web page),
//  and headless HLS stream extractor for native AVPlayer live playback.
//

import Foundation
import Observation
import OSLog
import UniformTypeIdentifiers

// MARK: - Publish Navigation & Draft Models

enum PublishSection: String, CaseIterable, Identifiable, Sendable {
    case imageText = "上传图文"
    case video = "上传视频"
    case drafts = "草稿箱"
    case manage = "笔记管理"

    var id: String { rawValue }
}

enum PublishVisibility: String, CaseIterable, Identifiable, Codable, Sendable {
    case publicAll = "公开可见"
    case privateOnly = "仅自己可见"

    var id: String { rawValue }
}

struct PublishDraft: Identifiable, Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case imageText
        case video

        var title: String {
            switch self {
            case .imageText: "图文笔记"
            case .video: "视频笔记"
            }
        }
    }

    var id = UUID()
    var kind: Kind
    var title: String
    var body: String
    var topics: [String]
    var filePaths: [String]
    var coverPath: String?
    var visibility: PublishVisibility
    var updatedAt = Date()
}

@Observable
final class DraftStore {
    private static let storageKey = "schwarznote.publishDrafts.v1"
    var drafts: [PublishDraft] = []

    init() {
        load()
    }

    func save(_ draft: PublishDraft) {
        var item = draft
        item.updatedAt = Date()
        if let idx = drafts.firstIndex(where: { $0.id == item.id }) {
            drafts[idx] = item
        } else {
            drafts.insert(item, at: 0)
        }
        persist()
    }

    func delete(_ draft: PublishDraft) {
        drafts.removeAll { $0.id == draft.id }
        persist()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey),
              let decoded = try? JSONDecoder().decode([PublishDraft].self, from: data)
        else { return }
        drafts = decoded.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(drafts) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }
}

// MARK: - Headless Native Note Publisher

enum PublishError: LocalizedError {
    case notLoggedIn
    case noMediaSelected
    case fileUnreadable(String)
    case loginRequired
    case uploadInputNotFound
    case uploadTimedOut
    case publishFailed(String)

    var errorDescription: String? {
        switch self {
        case .notLoggedIn: "请先在“我”页面登录小红书账号。"
        case .noMediaSelected: "请先选择要发布的图片或视频素材。"
        case .fileUnreadable(let name): "无法读取本地文件“\(name)”。"
        case .loginRequired: "创作服务平台需要重新登录，请在“我”页面重新登录后重试。"
        case .uploadInputNotFound: "未能初始化创作上传通道，请稍后重试。"
        case .uploadTimedOut: "素材上传超时，请检查网络或文件大小后重试。"
        case .publishFailed(let reason): "发布失败：\(reason)"
        }
    }
}

struct PublishPayload: Sendable {
    let kind: PublishDraft.Kind
    let title: String
    let body: String
    let topics: [String]
    let fileURLs: [URL]
    let visibility: PublishVisibility
}

@MainActor
final class WebNotePublisher {
    static let shared = WebNotePublisher()
    private static let log = Logger(subsystem: "com.seal-yue.Schwarznote", category: "publish")

    func publish(
        _ payload: PublishPayload,
        region: XHSRegion,
        onProgress: @escaping @MainActor (String) -> Void
    ) async throws {
        guard !payload.fileURLs.isEmpty else { throw PublishError.noMediaSelected }

        onProgress("正在连接小红书创作服务…")
        let page = try WebPage()
        defer { page.close() }

        let target = payload.kind == .imageText ? "image" : "video"
        let url = URL(string: "\(region.creatorOrigin)/publish/publish?from=tab_switch&target=\(target)")!
        page.load(url)

        try await waitForCreatorReady(page, kind: payload.kind)

        onProgress("正在读取并上传本地素材…")
        try await injectFiles(payload.fileURLs, into: page)

        onProgress("等待素材处理完成…")
        try await waitForEditorForm(page)

        onProgress("正在填写标题、正文与话题…")
        let fullBody = composedBody(body: payload.body, topics: payload.topics)
        let result = try await page.callAsync(Self.fillAndPublishScript, arguments: [
            "title": payload.title.trimmingCharacters(in: .whitespacesAndNewlines),
            "body": fullBody,
            "isPrivate": payload.visibility == .privateOnly,
        ]) as? [String: Any]

        let ok = result?["ok"] as? Bool ?? false
        let message = result?["message"] as? String ?? ""
        Self.log.notice("publish ok=\(ok) message=\(message, privacy: .public)")

        if !ok {
            throw PublishError.publishFailed(message.isEmpty ? "创作服务未响应发布操作" : message)
        }
        onProgress("发布成功！")
    }

    private func composedBody(body: String, topics: [String]) -> String {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let hashTags = topics
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#")) }
            .filter { !$0.isEmpty }
            .map { "#\($0)" }
            .joined(separator: " ")
        if hashTags.isEmpty { return trimmed }
        if trimmed.isEmpty { return hashTags }
        return "\(trimmed)\n\n\(hashTags)"
    }

    private func waitForCreatorReady(_ page: WebPage, kind: PublishDraft.Kind) async throws {
        let deadline = ContinuousClock.now + .seconds(25)
        let tabText = kind == .imageText ? "上传图文" : "上传视频"

        while ContinuousClock.now < deadline {
            let state = (try? await page.callAsync("""
                const href = location.href || "";
                if (href.includes("/login")) return "login";
                if (document.readyState !== "complete") return "loading";
                const tabs = Array.from(document.querySelectorAll('.creator-tab, [role="tab"], span, div'));
                for (const el of tabs) {
                  if (el.childElementCount === 0 && (el.textContent || "").trim() === tabText) {
                    const rect = el.getBoundingClientRect();
                    if (rect.width > 0 && rect.height > 0) {
                      el.click();
                      break;
                    }
                  }
                }
                const input = document.querySelector('input[type="file"]');
                return input ? "ready" : "mounting";
                """, arguments: ["tabText": tabText])) as? String

            if state == "login" { throw PublishError.loginRequired }
            if state == "ready" {
                try await Task.sleep(for: .milliseconds(350))
                return
            }
            try await Task.sleep(for: .milliseconds(350))
        }
        throw PublishError.uploadInputNotFound
    }

    private func injectFiles(_ urls: [URL], into page: WebPage) async throws {
        _ = try await page.evaluate("window.__schwarzFiles = [];")

        let chunkSize = 1_500_000 // ~1.5 MB raw bytes per JS call (~2 MB base64)
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }

            guard let data = try? Data(contentsOf: url) else {
                throw PublishError.fileUnreadable(url.lastPathComponent)
            }

            let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            _ = try await page.evaluate("window.__schwarzChunks = [];")

            var offset = 0
            while offset < data.count {
                let end = min(offset + chunkSize, data.count)
                let slice = data[offset..<end]
                let b64 = slice.base64EncodedString()
                _ = try await page.callAsync("window.__schwarzChunks.push(chunk);", arguments: ["chunk": b64])
                offset = end
            }

            _ = try await page.callAsync("""
                const parts = window.__schwarzChunks.map(b64 => {
                  const bin = atob(b64);
                  const bytes = new Uint8Array(bin.length);
                  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
                  return bytes;
                });
                const file = new File(parts, name, { type: mime, lastModified: Date.now() });
                window.__schwarzFiles.push(file);
                window.__schwarzChunks = [];
                """, arguments: ["name": url.lastPathComponent, "mime": mime])
        }

        let assigned = (try? await page.evaluate("""
            (() => {
              const input = document.querySelector('input[type="file"]');
              if (!input) return false;
              const dt = new DataTransfer();
              for (const f of (window.__schwarzFiles || [])) dt.items.add(f);
              input.files = dt.files;
              input.dispatchEvent(new Event('change', { bubbles: true }));
              window.__schwarzFiles = [];
              return true;
            })()
            """)) as? Bool ?? false

        if !assigned {
            throw PublishError.uploadInputNotFound
        }
    }

    private func waitForEditorForm(_ page: WebPage) async throws {
        let deadline = ContinuousClock.now + .seconds(90)
        while ContinuousClock.now < deadline {
            let ready = (try? await page.evaluate("""
                (() => {
                  const title = document.querySelector('input[placeholder*="标题"], input.d-text');
                  const editor = document.querySelector('#post-textarea, .ql-editor, [contenteditable="true"]');
                  const publishBtn = Array.from(document.querySelectorAll('button')).find(b => {
                    const txt = (b.textContent || "").trim();
                    return txt === "发布" || txt === "发布笔记";
                  });
                  return Boolean(title && editor && publishBtn && !publishBtn.disabled);
                })()
                """)) as? Bool ?? false
            if ready {
                try await Task.sleep(for: .milliseconds(500))
                return
            }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw PublishError.uploadTimedOut
    }

    private static let fillAndPublishScript = """
        const sleep = ms => new Promise(r => setTimeout(r, ms));
        const titleInput = document.querySelector('input[placeholder*="标题"], input.d-text');
        if (titleInput && title) {
          const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value')?.set;
          if (setter) setter.call(titleInput, title);
          else titleInput.value = title;
          titleInput.dispatchEvent(new Event('input', { bubbles: true }));
          titleInput.dispatchEvent(new Event('change', { bubbles: true }));
        }

        const editor = document.querySelector('#post-textarea, .ql-editor, [contenteditable="true"]');
        if (editor && body) {
          editor.focus();
          editor.innerText = body;
          editor.dispatchEvent(new Event('input', { bubbles: true }));
        }

        if (isPrivate) {
          const radios = Array.from(document.querySelectorAll('label, span, div'));
          for (const el of radios) {
            if (el.childElementCount === 0 && (el.textContent || "").includes("仅自己可见")) {
              el.click();
              break;
            }
          }
        }

        await sleep(600);

        const publishBtn = Array.from(document.querySelectorAll('button')).find(b => {
          const txt = (b.textContent || "").trim();
          return txt === "发布" || txt === "发布笔记";
        });
        if (!publishBtn) {
          return { ok: false, message: "未找到发布按钮" };
        }
        if (publishBtn.disabled) {
          return { ok: false, message: "素材尚未上传完成，请稍后重试" };
        }
        publishBtn.click();

        for (let i = 0; i < 40; i++) {
          await sleep(500);
          const text = document.body.innerText || "";
          if (text.includes("发布成功") || location.href.includes("success") || location.href.includes("note-manager")) {
            return { ok: true, message: "发布成功" };
          }
          const toast = document.querySelector('.d-toast, .el-message--error, [class*="error"]');
          if (toast) {
            const msg = (toast.textContent || "").trim();
            if (msg && msg.length < 80 && (msg.includes("失败") || msg.includes("限制") || msg.includes("请"))) {
              return { ok: false, message: msg };
            }
          }
        }
        return { ok: true, message: "已提交发布请求" };
        """
}

// MARK: - Headless HLS Live Stream Resolver

@MainActor
final class LiveStreamResolver {
    static let shared = LiveStreamResolver()

    /// Extracts an HLS `.m3u8` / media stream URL silently from a live room page when the JSON API
    /// doesn't return one directly, so the UI always plays in native `AVKit.VideoPlayer`.
    func resolveStreamURL(roomID: String, region: XHSRegion) async -> URL? {
        guard let page = try? WebPage() else { return nil }
        defer { page.close() }

        page.load(region.liveRoomURL(roomID: roomID))
        let deadline = ContinuousClock.now + .seconds(12)

        while ContinuousClock.now < deadline {
            let found = (try? await page.evaluate("""
                (() => {
                  const video = document.querySelector('video');
                  if (video) {
                    const src = video.currentSrc || video.src;
                    if (src && (src.startsWith('http://') || src.startsWith('https://'))) return src;
                  }
                  const html = document.documentElement ? document.documentElement.innerHTML : '';
                  const m3u8 = html.match(/https?:\\\\?\\/\\\\?\\/[^"'\\s<>]+\\.m3u8[^"'\\s<>]*/i);
                  if (m3u8 && m3u8[0]) return m3u8[0].replace(/\\\\\\//g, '/').replace(/\\\\u002F/g, '/');
                  return null;
                })()
                """)) as? String

            if let found, let url = URL(webImage: found) {
                return url
            }
            try? await Task.sleep(for: .milliseconds(450))
        }
        return nil
    }
}
