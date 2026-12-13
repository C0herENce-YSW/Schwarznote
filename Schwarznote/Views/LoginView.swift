//
//  LoginView.swift
//  Schwarznote
//
//  Direct in-app browser login: opens xiaohongshu.com in a real macOS WKWebView
//  sharing WKWebsiteDataStore.default(), and automatically reads the logged-in account once
//  authentication completes.
//

import AppKit
import SwiftUI

struct LoginView: View {
    @Environment(AuthModel.self) private var auth
    @State private var controller = WebBrowserController()
    @State private var statusMessage = "请在下方浏览器中登录小红书，登录完成后会自动同步账号"
    @State private var isSyncing = false
    @State private var ignoredGuestSessions: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            statusBanner
            Divider()

            InteractiveWebView(controller: controller)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            controller.onNavigationFinished = {
                Task { await checkForLogin(manual: false) }
            }
            if controller.currentURL == nil, let url = URL(string: auth.region.webOrigin + "/login") {
                controller.load(url)
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1500))
                guard !Task.isCancelled else { break }
                await checkForLogin(manual: false)
            }
        }
        .sheet(item: $controller.popupWebView) { box in
            PopupBrowserSheet(webView: box.webView, title: "登录小红书") {
                controller.popupWebView = nil
            }
        }
    }

    private var toolbar: some View {
        GlassContainer(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Button { controller.goBack() } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(!controller.canGoBack)

                    Button { controller.goForward() } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(!controller.canGoForward)

                    Button { controller.reload() } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .liquidGlassButton()
                .controlSize(.small)

                Text(controller.currentURL?.absoluteString ?? auth.region.webOrigin + "/login")
                    .appFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .liquidGlass(Capsule())

                Button {
                    Task { await checkForLogin(manual: true) }
                } label: {
                    if isSyncing {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("读取登录账号", systemImage: "person.crop.circle.badge.checkmark")
                    }
                }
                .liquidGlassButton(prominent: true)
                .controlSize(.small)
                .disabled(isSyncing)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var statusBanner: some View {
        HStack(spacing: 8) {
            if isSyncing || controller.isLoading {
                ProgressView()
                    .controlSize(.small)
            } else if controller.errorMessage != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            } else {
                Image(systemName: "globe")
                    .foregroundStyle(.secondary)
            }

            Text(controller.errorMessage ?? statusMessage)
                .appFont(.caption)
                .foregroundStyle(controller.errorMessage != nil ? .orange : .secondary)
                .lineLimit(2)

            Spacer()

            if controller.errorMessage != nil {
                Button("清除提示") {
                    controller.errorMessage = nil
                }
                .buttonStyle(.link)
                .appFont(.caption)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
    }

    private func checkForLogin(manual: Bool) async {
        guard !isSyncing, !auth.isLoggedIn else { return }

        var domains = [auth.region.siteDomain]
        if let active = controller.currentSiteDomain, !domains.contains(active) {
            domains.append(active)
        }

        var foundSession: (domain: String, value: String)?
        for domain in domains {
            if let value = await WebPage.sessionCookieValue(for: domain), !value.isEmpty {
                if manual || !ignoredGuestSessions.contains(value) {
                    foundSession = (domain, value)
                    break
                }
            }
        }

        guard let session = foundSession else {
            if manual {
                controller.errorMessage = "还没有检测到登录凭证，请先在下方浏览器中完成登录。"
            }
            return
        }

        isSyncing = true
        controller.errorMessage = nil
        statusMessage = "检测到登录状态，正在读取账号信息…"
        defer { isSyncing = false }

        do {
            try await auth.completeBrowserLogin(preferredDomain: session.domain)
        } catch BrowserLoginError.guestSession {
            ignoredGuestSessions.insert(session.value)
            statusMessage = "请在下方浏览器中登录小红书，登录完成后会自动同步账号"
            if manual {
                controller.errorMessage = BrowserLoginError.guestSession.localizedDescription
            }
        } catch BrowserLoginError.noSession {
            statusMessage = "请在下方浏览器中登录小红书，登录完成后会自动同步账号"
            if manual {
                controller.errorMessage = BrowserLoginError.noSession.localizedDescription
            }
        } catch {
            statusMessage = "请在下方浏览器中登录小红书，登录完成后会自动同步账号"
            if manual {
                controller.errorMessage = "读取账号失败：\(error.localizedDescription)"
            }
        }
    }
}
