//
//  AuthModel.swift
//  Schwarznote
//

import Foundation
import Observation

/// Owns the API client and the login state for the whole app.
@Observable
final class AuthModel {
    enum State: Equatable {
        case restoring
        case loggedOut
        case loggedIn(XHSUser?)
    }

    private(set) var state: State = .restoring
    private(set) var client: XHSClient
    let region: XHSRegion = .china

    var isLoggedIn: Bool {
        if case .loggedIn = state { true } else { false }
    }

    /// The signed-in account, when its profile has loaded.
    var currentUser: XHSUser? {
        if case .loggedIn(let user) = state { user } else { nil }
    }

    /// Changes whenever content should be reloaded (e.g. login state changes).
    /// `nil` while the saved session is still being restored.
    var contentKey: String? {
        state == .restoring ? nil : "\(ObjectIdentifier(client).hashValue)-\(isLoggedIn)"
    }

    private let store = SessionStore()

    init() {
        self.client = XHSClient(region: .china, signer: WebSigner.shared)
    }

    /// Restores saved cookies and checks whether the session is still valid.
    func restore() async {
        let saved = store.load()
        guard saved.contains(where: { $0.name == SessionStore.sessionCookieName }) else {
            state = .loggedOut
            return
        }
        saved.forEach { HTTPCookieStorage.shared.setCookie($0) }
        // Sync to WebKit too, before pages load, so device & session cookies stay consistent.
        await WebPage.setCookies(saved)
        do {
            let user = try await client.currentUser()
            state = user.guest == true ? .loggedOut : .loggedIn(user)
        } catch XHSError.notLoggedIn {
            logOut()
        } catch {
            // Offline or temporary error: keep the saved session instead of discarding it.
            state = .loggedIn(nil)
        }
    }

    /// Reads the authenticated cookies directly from the embedded browser (`WKWebsiteDataStore.default()`),
    /// fetches the account profile, and persists the session.
    func completeBrowserLogin(preferredDomain: String? = nil) async throws {
        var cookies = await WebPage.cookies(for: region.siteDomain)
        if !cookies.contains(where: { $0.name == SessionStore.sessionCookieName }),
           let preferredDomain, preferredDomain != region.siteDomain {
            let other = await WebPage.cookies(for: preferredDomain)
            if other.contains(where: { $0.name == SessionStore.sessionCookieName }) {
                cookies = other
            }
        }

        guard cookies.contains(where: { $0.name == SessionStore.sessionCookieName }) else {
            throw BrowserLoginError.noSession
        }

        cookies.forEach { HTTPCookieStorage.shared.setCookie($0) }
        WebSigner.shared.reset()

        let user: XHSUser
        do {
            user = try await client.currentUser()
            guard user.guest != true else { throw BrowserLoginError.guestSession }
        } catch {
            client.cookies.filter { $0.name == SessionStore.sessionCookieName }
                .forEach { HTTPCookieStorage.shared.deleteCookie($0) }
            throw error
        }

        store.save(cookies)
        state = .loggedIn(user)
    }

    func logOut() {
        store.clear()
        WebSigner.shared.reset()
        WebChatSender.shared.reset()
        Task {
            await WebPage.deleteCookies(named: SessionStore.sessionCookieName, for: region.siteDomain)
        }
        HTTPCookieStorage.shared.cookies?.forEach { HTTPCookieStorage.shared.deleteCookie($0) }
        state = .loggedOut
    }
}

enum BrowserLoginError: LocalizedError {
    case noSession
    case guestSession

    var errorDescription: String? {
        switch self {
        case .noSession: "还没有检测到登录凭证，请先在浏览器中完成登录。"
        case .guestSession: "当前仍为游客状态，请完成账号登录后重试。"
        }
    }
}
