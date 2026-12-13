//
//  WebBrowserView.swift
//  Schwarznote
//
//  Shared interactive macOS WKWebView component used by Browser Login, Publish (Creator Center),
//  and Live Streaming rooms. Shares WKWebsiteDataStore.default(), supports native file upload
//  (NSOpenPanel), OAuth popups, element fullscreen, and JS alert/confirm panels.
//

import AppKit
import Observation
import SwiftUI
import WebKit

@Observable
final class WebBrowserController {
    var currentURL: URL?
    var pageTitle: String?
    var isLoading = false
    var canGoBack = false
    var canGoForward = false
    var errorMessage: String?
    var popupWebView: PopupWebViewBox?

    @ObservationIgnored weak var webView: WKWebView?
    @ObservationIgnored var pendingURL: URL?
    @ObservationIgnored var onNavigationFinished: (() -> Void)?

    var currentSiteDomain: String? {
        WebPage.registrableDomain(for: currentURL)
    }

    func load(_ url: URL) {
        errorMessage = nil
        pendingURL = url
        webView?.load(URLRequest(url: url))
    }

    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }
    func reload() {
        errorMessage = nil
        webView?.reload()
    }
    func stopLoading() { webView?.stopLoading() }
}

struct PopupWebViewBox: Identifiable {
    let id = UUID()
    let webView: WKWebView
}

struct InteractiveWebView: NSViewRepresentable {
    let controller: WebBrowserController
    var allowsMediaAutoplay = false
    var allowsFileUpload = true

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller, allowsFileUpload: allowsFileUpload)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.preferences.isElementFullscreenEnabled = true
        config.mediaTypesRequiringUserActionForPlayback = allowsMediaAutoplay ? [] : .all

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = WebPage.userAgent
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        controller.webView = webView

        if let pending = controller.pendingURL {
            webView.load(URLRequest(url: pending))
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.controller = controller
        context.coordinator.allowsFileUpload = allowsFileUpload
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var controller: WebBrowserController
        var allowsFileUpload: Bool

        init(controller: WebBrowserController, allowsFileUpload: Bool) {
            self.controller = controller
            self.allowsFileUpload = allowsFileUpload
        }

        private func syncState(from webView: WKWebView) {
            controller.currentURL = webView.url
            controller.pageTitle = webView.title
            controller.isLoading = webView.isLoading
            controller.canGoBack = webView.canGoBack
            controller.canGoForward = webView.canGoForward
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            syncState(from: webView)
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            syncState(from: webView)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            syncState(from: webView)
            controller.onNavigationFinished?()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            syncState(from: webView)
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
            controller.errorMessage = "网页加载失败：\(error.localizedDescription)"
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            syncState(from: webView)
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
            controller.errorMessage = "无法打开页面：\(error.localizedDescription)"
        }

        // Native macOS Finder file picker for <input type="file"> (publishing photos / videos).
        func webView(
            _ webView: WKWebView,
            runOpenPanelWith parameters: WKOpenPanelParameters,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping ([URL]?) -> Void
        ) {
            guard allowsFileUpload else {
                completionHandler(nil)
                return
            }
            let panel = NSOpenPanel()
            panel.canChooseFiles = true
            panel.canChooseDirectories = parameters.allowsDirectories
            panel.allowsMultipleSelection = parameters.allowsMultipleSelection
            panel.begin { response in
                completionHandler(response == .OK ? panel.urls : nil)
            }
        }

        // Support OAuth popups and target="_blank" windows while preserving window.opener.
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            let popup = WKWebView(frame: .zero, configuration: configuration)
            popup.customUserAgent = WebPage.userAgent
            popup.uiDelegate = self
            controller.popupWebView = PopupWebViewBox(webView: popup)
            return popup
        }

        func webViewDidClose(_ webView: WKWebView) {
            if controller.popupWebView?.webView === webView {
                controller.popupWebView = nil
                controller.onNavigationFinished?()
            }
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping () -> Void
        ) {
            let alert = NSAlert()
            alert.messageText = message
            alert.addButton(withTitle: "好")
            alert.runModal()
            completionHandler()
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (Bool) -> Void
        ) {
            let alert = NSAlert()
            alert.messageText = message
            alert.addButton(withTitle: "确定")
            alert.addButton(withTitle: "取消")
            completionHandler(alert.runModal() == .alertFirstButtonReturn)
        }
    }
}

/// Modal container for popups opened from an InteractiveWebView (e.g. OAuth login or preview windows).
struct PopupBrowserSheet: View {
    let webView: WKWebView
    let title: String
    let close: () -> Void

    init(webView: WKWebView, title: String = "网页窗口", close: @escaping () -> Void) {
        self.webView = webView
        self.title = title
        self.close = close
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .appFont(.headline)
                Spacer()
                Button("关闭", action: close)
                    .liquidGlassButton()
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            Divider()
            ExistingWebViewContainer(webView: webView)
                .frame(minWidth: 560, idealWidth: 680, minHeight: 620, idealHeight: 700)
        }
        .dismissSheetOnOutsideClick(close)
    }
}

private struct ExistingWebViewContainer: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
