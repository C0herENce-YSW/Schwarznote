//
//  WebNoteSharer.swift
//  Schwarznote
//
//  Silently drives Xiaohongshu's own web IM share flow in a hidden WebPage (sharing the logged-in
//  WKWebsiteDataStore.default() and LonglinkSdk WebSocket) so clicking a friend and tapping "发送"
//  in ShareNotePopover delivers the real note card straight to their DM with zero popup windows.
//

import Foundation
import OSLog

enum ShareError: LocalizedError {
    case noteUnavailable
    case shareButtonNotFound
    case friendNotFound(String)
    case sendButtonNotFound
    case sendFailed(String)

    var errorDescription: String? {
        switch self {
        case .noteUnavailable: "笔记页面暂时无法打开，请重试。"
        case .shareButtonNotFound: "未能打开笔记分享面板，请确认已登录后重试。"
        case .friendNotFound(let name): "在私信好友列表中未找到“\(name)”。"
        case .sendButtonNotFound: "已选中好友，但未找到发送按钮，请重试。"
        case .sendFailed(let reason): "发送失败：\(reason)"
        }
    }
}

@MainActor
final class WebNoteSharer {
    static let shared = WebNoteSharer()
    private static let log = Logger(subsystem: "com.seal-yue.Schwarznote", category: "share")

    /// Sends the note at `noteURL` to the selected friend(s) via Xiaohongshu's authenticated web IM.
    func share(noteURL: URL, to recipients: [Chat], message: String = "") async throws {
        guard !recipients.isEmpty else { return }

        let page = try WebPage()
        defer { page.close() }

        page.load(noteURL)
        try await waitForNotePage(page)

        let names = recipients.map(\.user.nickname)
        let result = try await page.callAsync(Self.shareScript, arguments: [
            "nicknames": names,
            "message": message.trimmingCharacters(in: .whitespacesAndNewlines),
        ]) as? [String: Any]

        let step = result?["step"] as? String ?? "-"
        let errText = result?["error"] as? String ?? ""
        Self.log.notice("share result ok=\(result?["ok"] as? Bool ?? false) step=\(step, privacy: .public) err=\(errText, privacy: .public)")

        if let ok = result?["ok"] as? Bool, ok {
            return
        }
        let code = result?["code"] as? String ?? ""
        let detail = errText.isEmpty ? "未知错误（\(step)）" : errText
        switch code {
        case "NOTE_404": throw ShareError.noteUnavailable
        case "NO_SHARE_BTN": throw ShareError.shareButtonNotFound
        case "NO_FRIEND": throw ShareError.friendNotFound(detail)
        case "NO_SEND_BTN": throw ShareError.sendButtonNotFound
        default: throw ShareError.sendFailed(detail)
        }
    }

    /// Waits until the note page finishes loading, stops redirecting, and mounts `.share-wrapper`.
    private func waitForNotePage(_ page: WebPage) async throws {
        let deadline = ContinuousClock.now + .seconds(25)
        while ContinuousClock.now < deadline {
            let state = (try? await page.evaluate("""
                (() => {
                  const href = location.href || "";
                  if (href.includes("/404")) return "404";
                  if (document.readyState !== "complete") return "loading";
                  const btn = document.querySelector(".share-wrapper .share-icon-container, .share-wrapper");
                  return btn ? "ready" : "mounting";
                })()
                """)) as? String
            if state == "ready" { return }
            if state == "404" { throw ShareError.noteUnavailable }
            try await Task.sleep(for: .milliseconds(350))
        }
        throw ShareError.shareButtonNotFound
    }

    private static let shareScript = """
        try {
          const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
          const isVisible = (el) => {
            if (!el || !el.getBoundingClientRect) return false;
            const r = el.getBoundingClientRect();
            const st = getComputedStyle(el);
            return r.width > 0 && r.height > 0 && st.visibility !== "hidden" && st.display !== "none" && st.opacity !== "0";
          };
          const fire = (el) => {
            if (!el) return;
            for (const ev of ["pointerover", "pointerenter", "mouseover", "mouseenter", "pointerdown", "mousedown", "pointerup", "mouseup", "click"]) {
              try { el.dispatchEvent(new MouseEvent(ev, { bubbles: true, cancelable: true })); } catch (e) {}
            }
          };
          const findByText = (text, root = document) => {
            const all = Array.from(root.querySelectorAll("button, a, div, span, p, li"));
            return all.find((el) => isVisible(el) && el.children.length <= 2 && (el.innerText || "").trim() === text);
          };
          const waitFor = async (fn, timeout = 7000, step = 250) => {
            const end = Date.now() + timeout;
            while (Date.now() < end) {
              const v = fn();
              if (v) return v;
              await sleep(step);
            }
            return null;
          };

          if ((location.href || "").includes("/404")) {
            return { ok: false, code: "NOTE_404", step: "init", error: location.href };
          }

          // 1. Open the note's real share popover (`.share-wrapper .share-icon-container`).
          const shareContainer = await waitFor(() =>
            document.querySelector(".share-wrapper .share-icon-container") || document.querySelector(".share-wrapper"),
            8000
          );
          if (!shareContainer) return { ok: false, code: "NO_SHARE_BTN", step: "findShareBtn", error: "share-wrapper missing" };

          fire(shareContainer);
          if (shareContainer.parentElement) fire(shareContainer.parentElement);

          // 2. Wait for `.share-popup-container` ("分享至").
          const panel = await waitFor(() => {
            const popup = document.querySelector(".share-popup-container");
            if (popup && isVisible(popup)) return popup;
            return Array.from(document.querySelectorAll("div")).find((el) =>
              isVisible(el) && (el.innerText || "").includes("分享至") && (el.innerText || "").includes("复制链接")
            );
          }, 6000);
          if (!panel) return { ok: false, code: "NO_SHARE_BTN", step: "openPanel", error: "share-popup-container did not appear" };

          const findFriendElement = (name, root) => {
            const scope = root || document;
            // Prefer an item with an <img> avatar whose text matches the exact nickname.
            const withImg = Array.from(scope.querySelectorAll("div, li, button")).find((el) => {
              if (!isVisible(el) || !el.querySelector("img")) return false;
              const t = (el.innerText || "").trim();
              return t === name;
            });
            if (withImg) return withImg;

            const leaves = Array.from(scope.querySelectorAll("div, span, p, li")).filter((el) =>
              isVisible(el) && el.children.length === 0 && (el.innerText || "").trim() === name
            );
            if (leaves.length === 0) return null;
            const leaf = leaves[leaves.length - 1];
            return (leaf.closest && leaf.closest("li, button, [class*='user'], [class*='item'], [class*='friend'], [class*='avatar']")) || leaf;
          };

          // 3. Select each target friend (expanding via "查看更多" / "私信好友" if needed).
          let openedFullList = false;
          for (const name of nicknames) {
            let target = findFriendElement(name, panel);
            if (!target && !openedFullList) {
              const moreBtn = findByText("查看更多", panel) || findByText("私信好友", panel);
              if (moreBtn) {
                fire(moreBtn);
                openedFullList = true;
                await sleep(700);
                target = await waitFor(() => findFriendElement(name, document), 4000);
              }
            }
            if (!target) {
              const searchInput = Array.from(document.querySelectorAll("input")).find((i) =>
                isVisible(i) && ((i.placeholder || "").includes("搜索") || i.type === "search")
              );
              if (searchInput) {
                const desc = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value");
                if (desc && desc.set) desc.set.call(searchInput, name);
                else searchInput.value = name;
                searchInput.dispatchEvent(new Event("input", { bubbles: true }));
                await sleep(700);
                target = await waitFor(() => findFriendElement(name, document), 3500);
              }
            }
            if (!target) {
              return { ok: false, code: "NO_FRIEND", step: "findFriend", error: name };
            }
            fire(target);
            await sleep(350);
          }

          // 4. Optional message if an input box is available.
          if (message && message.length > 0) {
            const msgInput = Array.from(document.querySelectorAll("textarea, input[type='text']")).find((el) =>
              isVisible(el) && !((el.placeholder || "").includes("搜索"))
            );
            if (msgInput) {
              const proto = msgInput.tagName === "TEXTAREA" ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
              const desc = Object.getOwnPropertyDescriptor(proto, "value");
              if (desc && desc.set) desc.set.call(msgInput, message);
              else msgInput.value = message;
              msgInput.dispatchEvent(new Event("input", { bubbles: true }));
              await sleep(200);
            }
          }

          // 5. Click the real "发送" button (`button.xhs-note-share-popup-footer-btn`).
          const sendBtn = await waitFor(() => {
            const exact = document.querySelector("button.xhs-note-share-popup-footer-btn");
            if (exact && isVisible(exact)) return exact;
            return Array.from(document.querySelectorAll("button")).find((el) => {
              if (!isVisible(el)) return false;
              const t = (el.innerText || "").trim();
              return t === "发送" || t.startsWith("发送(") || t.startsWith("发送 (");
            });
          }, 4000);

          if (!sendBtn) {
            return { ok: false, code: "NO_SEND_BTN", step: "findSendBtn", error: "xhs-note-share-popup-footer-btn missing" };
          }
          fire(sendBtn);

          // Wait briefly for the WebSocket / LonglinkSdk frame to flush.
          await sleep(1500);
          return { ok: true, step: "done" };
        } catch (err) {
          return { ok: false, code: "JS_ERR", step: "catch", error: String(err && err.message ? err.message : err) };
        }
        """
}
