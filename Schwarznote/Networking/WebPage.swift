//
//  WebPage.swift
//  Schwarznote
//
//  Native macOS WebKit wrapper for signing requests and sharing cookies with the browser login view.
//

import AppKit
import Foundation
import WebKit

enum WebPageError: LocalizedError {
    case unavailable
    case notReady
    case script(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: "无法初始化系统网页引擎（WebKit），无法连接小红书。"
        case .notReady: "小红书网页加载超时，请检查网络后重试。"
        case .script(let message): "网页脚本出错：\(message)"
        }
    }
}

/// One hidden desktop-sized page of the site in macOS's WebKit. Every page shares the default
/// data store, so the device cookies (`a1`, `webId`, …) and the login are shared across all of them.
@MainActor
final class WebPage {
    /// Sent by the pages and by the app's own requests, so the server sees one browser.
    static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private let webView: WKWebView
    private var hostWindow: NSWindow?

    init() throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.mediaTypesRequiringUserActionForPlayback = .all

        // Desktop-sized, so the site lays out its desktop page.
        let frame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        webView = WKWebView(frame: frame, configuration: config)
        webView.customUserAgent = Self.userAgent

        // Host inside a non-occluded, click-through invisible borderless window at (0, 0) ordered
        // behind normal windows so WebKit stays active without interfering with app windows or focus.
        let window = NSWindow(
            contentRect: frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        window.ignoresMouseEvents = true
        window.alphaValue = 0.001
        window.collectionBehavior = [.transient, .ignoresCycle, .stationary]
        window.contentView = webView
        window.orderBack(nil)
        hostWindow = window
    }

    func close() {
        webView.stopLoading()
        webView.removeFromSuperview()
        hostWindow?.orderOut(nil)
        hostWindow?.close()
        hostWindow = nil
    }

    var url: URL? { webView.url }

    func load(_ url: URL) {
        _ = webView.load(URLRequest(url: url))
    }

    func evaluate(_ script: String) async throws -> Any? {
        try await withCheckedThrowingContinuation { continuation in
            webView.evaluateJavaScript(script) { value, error in
                if let error {
                    continuation.resume(throwing: WebPageError.script(error.localizedDescription))
                } else {
                    continuation.resume(returning: value)
                }
            }
        }
    }

    /// Runs `body` as the body of an async function in the page, with `arguments` as its locals.
    func callAsync(_ body: String, arguments: [String: Any]) async throws -> Any? {
        try await withCheckedThrowingContinuation { continuation in
            webView.callAsyncJavaScript(body, arguments: arguments, in: nil, in: .page) { result in
                switch result {
                case .success(let value):
                    continuation.resume(returning: value)
                case .failure(let error):
                    let message = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
                    continuation.resume(throwing: WebPageError.script(message ?? error.localizedDescription))
                }
            }
        }
    }

    /// Waits until the site's signing script (`mnsv2` or legacy `_webmsxyw`) and webpack modules are ready.
    func waitUntilReady(timeout: Duration = .seconds(30)) async throws {
        let readyScript = """
            (typeof window.mnsv2 === 'function' || typeof window._webmsxyw === 'function')
              && Object.keys(window).some((k) => k.startsWith('webpackChunk'))
            """
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if (try? await evaluate(readyScript)) as? Bool == true { return }
            try await Task.sleep(for: .milliseconds(350))
        }
        throw WebPageError.notReady
    }

    /// The site's registrable domain the page ended up on, e.g. "rednote.com".
    var siteDomain: String? {
        Self.registrableDomain(for: url)
    }

    static func registrableDomain(for url: URL?) -> String? {
        url?.host()?.split(separator: ".").suffix(2).joined(separator: ".")
    }

    // MARK: - Cookies (shared by all pages & BrowserLoginView)

    static var cookieStore: WKHTTPCookieStore {
        WKWebsiteDataStore.default().httpCookieStore
    }

    /// The pages' cookies for `domain` (e.g. "rednote.com") and its subdomains.
    static func cookies(for domain: String) async -> [HTTPCookie] {
        let all = await cookieStore.allCookies()
        return all.filter {
            let host = $0.domain.hasPrefix(".") ? String($0.domain.dropFirst()) : $0.domain
            return host == domain || host.hasSuffix("." + domain)
        }
    }

    static func sessionCookieValue(for domain: String) async -> String? {
        await cookies(for: domain).first { $0.name == SessionStore.sessionCookieName }?.value
    }

    static func setCookies(_ cookies: [HTTPCookie]) async {
        let store = cookieStore
        for cookie in cookies {
            await store.setCookie(cookie)
        }
    }

    static func deleteCookies(named name: String, for domain: String) async {
        let store = cookieStore
        for cookie in await cookies(for: domain) where cookie.name == name {
            await store.deleteCookie(cookie)
        }
    }
}
