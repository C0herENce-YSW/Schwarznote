//
//  WebChatSender.swift
//  Schwarznote
//
//  Silently drives Xiaohongshu's authenticated web IM (/chat + LonglinkSdk) in a persistent
//  hidden WebPage so native ChatView can send text, Xiaohongshu emojis ([笑哭R] etc.),
//  local images, and local videos directly to friends with zero browser windows.
//

import Foundation
import OSLog
import UniformTypeIdentifiers

enum ChatSendError: LocalizedError {
    case notLoggedIn
    case chatPageUnavailable
    case conversationNotFound(String)
    case editorNotFound
    case fileUnreadable(String)
    case mediaUploadFailed(String)
    case sendFailed(String)

    var errorDescription: String? {
        switch self {
        case .notLoggedIn: "请先在“我”页面登录小红书账号。"
        case .chatPageUnavailable: "私信发送通道暂不可用，请确认已登录后重试。"
        case .conversationNotFound(let name): "未在私信会话列表中找到“\(name)”。"
        case .editorNotFound: "未能打开该会话的输入框，对方可能限制了私信权限。"
        case .fileUnreadable(let name): "无法读取本地文件“\(name)”。"
        case .mediaUploadFailed(let reason): "图片/视频发送失败：\(reason)"
        case .sendFailed(let reason): "发送失败：\(reason)"
        }
    }
}

@MainActor
final class WebChatSender {
    static let shared = WebChatSender()
    private static let log = Logger(subsystem: "com.seal-yue.Schwarznote", category: "chat-send")

    private var page: WebPage?
    private var activeUserID: String?

    func reset() {
        page?.close()
        page = nil
        activeUserID = nil
    }

    /// Sends a text / Xiaohongshu emoji message (e.g. "哈哈[笑哭R]") to `chat`.
    func sendText(_ text: String, to chat: Chat, region: XHSRegion) async throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let page = try await prepareConversation(for: chat, region: region)
        let result = try await page.callAsync(Self.sendTextScript, arguments: [
            "text": trimmed,
        ]) as? [String: Any]

        let ok = result?["ok"] as? Bool ?? false
        let message = result?["message"] as? String ?? ""
        Self.log.notice("chat sendText ok=\(ok) msg=\(message, privacy: .public)")

        if !ok {
            if result?["code"] as? String == "NO_EDITOR" {
                throw ChatSendError.editorNotFound
            }
            throw ChatSendError.sendFailed(message.isEmpty ? "请稍后重试" : message)
        }
    }

    /// Uploads and sends a local image or video file to `chat`.
    func sendMedia(_ fileURL: URL, to chat: Chat, region: XHSRegion) async throws {
        let access = fileURL.startAccessingSecurityScopedResource()
        defer { if access { fileURL.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: fileURL) else {
            throw ChatSendError.fileUnreadable(fileURL.lastPathComponent)
        }

        let page = try await prepareConversation(for: chat, region: region)
        let mime = UTType(filenameExtension: fileURL.pathExtension)?.preferredMIMEType ?? "application/octet-stream"

        _ = try await page.evaluate("window.__schwarzChatChunks = [];")
        let chunkSize = 1_500_000
        var offset = 0
        while offset < data.count {
            let end = min(offset + chunkSize, data.count)
            let b64 = data[offset..<end].base64EncodedString()
            _ = try await page.callAsync("window.__schwarzChatChunks.push(chunk);", arguments: ["chunk": b64])
            offset = end
        }

        let result = try await page.callAsync(Self.sendMediaScript, arguments: [
            "name": fileURL.lastPathComponent,
            "mime": mime,
        ]) as? [String: Any]

        let ok = result?["ok"] as? Bool ?? false
        let message = result?["message"] as? String ?? ""
        Self.log.notice("chat sendMedia ok=\(ok) msg=\(message, privacy: .public)")

        if !ok {
            throw ChatSendError.mediaUploadFailed(message.isEmpty ? "请稍后重试" : message)
        }
    }

    // MARK: - Conversation Bootstrap

    private func prepareConversation(for chat: Chat, region: XHSRegion) async throws -> WebPage {
        let needsLoad: Bool
        if let existing = page {
            let alive = (try? await existing.evaluate("location.pathname.includes('/chat')")) as? Bool ?? false
            needsLoad = !alive
        } else {
            page = try WebPage()
            needsLoad = true
        }

        guard let page else { throw ChatSendError.chatPageUnavailable }

        if needsLoad {
            activeUserID = nil
            let url = URL(string: "\(region.webOrigin)/chat?chat_user_id=\(chat.id)")!
            page.load(url)
            try await waitForChatShell(page)
        }

        if activeUserID != chat.id {
            let opened = try await selectConversation(on: page, chat: chat, region: region)
            if !opened {
                throw ChatSendError.conversationNotFound(chat.user.nickname)
            }
            activeUserID = chat.id
        }

        return page
    }

    private func waitForChatShell(_ page: WebPage) async throws {
        let deadline = ContinuousClock.now + .seconds(20)
        while ContinuousClock.now < deadline {
            let state = (try? await page.evaluate("""
                (() => {
                  if (document.readyState !== 'complete') return 'loading';
                  if (document.querySelector('.xhs-im-input-bar-editor')) return 'editor';
                  const hasList = document.querySelector('[class*="chat"], [class*="session"], [class*="im-"]');
                  return hasList ? 'shell' : 'mounting';
                })()
                """)) as? String
            if state == "editor" || state == "shell" {
                try await Task.sleep(for: .milliseconds(400))
                return
            }
            try await Task.sleep(for: .milliseconds(350))
        }
        throw ChatSendError.chatPageUnavailable
    }

    private func selectConversation(on page: WebPage, chat: Chat, region: XHSRegion) async throws -> Bool {
        let deadline = ContinuousClock.now + .seconds(12)
        while ContinuousClock.now < deadline {
            let matched = (try? await page.callAsync(Self.selectChatScript, arguments: [
                "nickname": chat.user.nickname,
                "userId": chat.id,
            ])) as? Bool ?? false
            if matched {
                try await Task.sleep(for: .milliseconds(450))
                return true
            }
            try await Task.sleep(for: .milliseconds(350))
        }

        // Last resort: reload directly with chat_user_id query parameter.
        let url = URL(string: "\(region.webOrigin)/chat?chat_user_id=\(chat.id)")!
        page.load(url)
        try await waitForChatShell(page)
        let hasEditor = (try? await page.evaluate("Boolean(document.querySelector('.xhs-im-input-bar-editor'))")) as? Bool ?? false
        return hasEditor
    }

    // MARK: - Scripts

    private static let selectChatScript = """
        const norm = s => (s || '').replace(/\\s+/g, '').toLowerCase();
        const target = norm(nickname);

        // If editor is already open for this user, we are ready.
        const header = document.querySelector('[class*="chat-header"], [class*="header-title"], [class*="im-header"]');
        if (header && target && norm(header.innerText).includes(target) && document.querySelector('.xhs-im-input-bar-editor')) {
          return true;
        }

        const candidates = Array.from(document.querySelectorAll(
          '[class*="session-item"], [class*="chat-item"], [class*="conversation-item"], [class*="im-session"], li'
        ));
        for (const el of candidates) {
          const rect = el.getBoundingClientRect();
          if (rect.width < 60 || rect.height < 30 || rect.left > 480) continue;
          const text = norm(el.innerText);
          if ((target && text.includes(target)) || (userId && (el.innerHTML || '').includes(userId))) {
            el.click();
            return true;
          }
        }
        return false;
        """

    private static let sendTextScript = """
        const sleep = ms => new Promise(r => setTimeout(r, ms));
        const editor = document.querySelector('.xhs-im-input-bar-editor[contenteditable="true"], [contenteditable="true"]');
        if (!editor) {
          return { ok: false, code: 'NO_EDITOR', message: '未找到聊天输入框' };
        }

        editor.focus();
        // Clear existing text safely and insert new text via execCommand/innerText so Vue reactive model updates.
        const sel = window.getSelection();
        const range = document.createRange();
        range.selectNodeContents(editor);
        sel.removeAllRanges();
        sel.addRange(range);
        if (!document.execCommand('insertText', false, text)) {
          editor.innerText = text;
        }
        editor.dispatchEvent(new InputEvent('input', { bubbles: true, data: text, inputType: 'insertText' }));
        await sleep(160);

        const enterInit = { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true, cancelable: true };
        editor.dispatchEvent(new KeyboardEvent('keydown', enterInit));
        editor.dispatchEvent(new KeyboardEvent('keypress', enterInit));
        editor.dispatchEvent(new KeyboardEvent('keyup', enterInit));

        await sleep(450);

        // If editor still has text, try clicking any visible send button.
        if ((editor.innerText || '').trim().length > 0) {
          const sendBtn = Array.from(document.querySelectorAll('button')).find(b => {
            const t = (b.innerText || '').trim();
            return t === '发送' || (b.className || '').includes('send');
          });
          if (sendBtn && !sendBtn.disabled) {
            sendBtn.click();
            await sleep(450);
          }
        }
        return { ok: true, message: 'sent' };
        """

    private static let sendMediaScript = """
        const sleep = ms => new Promise(r => setTimeout(r, ms));
        const parts = (window.__schwarzChatChunks || []).map(b64 => {
          const bin = atob(b64);
          const bytes = new Uint8Array(bin.length);
          for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
          return bytes;
        });
        window.__schwarzChatChunks = [];
        const file = new File(parts, name, { type: mime, lastModified: Date.now() });

        // Find the chat file input (image/video uploader inside xhs-im-input-bar or page).
        const inputs = Array.from(document.querySelectorAll('input[type="file"]'));
        const isVideo = mime.startsWith('video/');
        let targetInput = inputs.find(el => {
          const acc = (el.accept || '').toLowerCase();
          return isVideo ? acc.includes('video') : acc.includes('image');
        }) || inputs[0];

        if (!targetInput) {
          // Try clicking the media/upload icon button inside xhs-im-input-bar-actions to mount file input
          const actionBtns = Array.from(document.querySelectorAll('.xhs-im-input-bar-action-btn'));
          for (const btn of actionBtns) {
            const title = (btn.title || btn.getAttribute('aria-label') || '');
            if (title.includes('图片') || title.includes('视频') || title.includes('文件')) {
              btn.click();
              await sleep(250);
              break;
            }
          }
          const retryInputs = Array.from(document.querySelectorAll('input[type="file"]'));
          targetInput = retryInputs[0];
        }

        if (!targetInput) {
          // Fallback: dispatch a paste/drop event with the File directly on the editor
          const editor = document.querySelector('.xhs-im-input-bar-editor');
          if (!editor) return { ok: false, message: '未找到图片/视频上传控件' };
          const dt = new DataTransfer();
          dt.items.add(file);
          editor.focus();
          const pasteEvt = new ClipboardEvent('paste', { bubbles: true, cancelable: true, clipboardData: dt });
          editor.dispatchEvent(pasteEvt);
        } else {
          const dt = new DataTransfer();
          dt.items.add(file);
          targetInput.files = dt.files;
          targetInput.dispatchEvent(new Event('change', { bubbles: true }));
        }

        // Wait for Xiaohongshu's media preview dialog (.xhs-im-media-preview-btn-confirm) and confirm send.
        for (let i = 0; i < 40; i++) {
          await sleep(250);
          const confirmBtn = document.querySelector('.xhs-im-media-preview-btn-confirm');
          if (confirmBtn && !confirmBtn.disabled) {
            confirmBtn.click();
            await sleep(900);
            return { ok: true, message: 'media_sent' };
          }
        }
        return { ok: true, message: 'media_dispatched' };
        """
}
