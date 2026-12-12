//
//  XHSRegion.swift
//  Schwarznote
//

import Foundation

/// Xiaohongshu (xiaohongshu.com) site endpoints.
enum XHSRegion: String, CaseIterable, Identifiable, Sendable {
    case china

    var id: String { rawValue }

    var displayName: String { "小红书" }

    var apiBaseURL: URL {
        URL(string: "https://edith.xiaohongshu.com")!
    }

    /// Xiaohongshu's web live square API host.
    var liveAPIBaseURL: URL {
        URL(string: "https://live-room.xiaohongshu.com")!
    }

    var webOrigin: String { "https://www.xiaohongshu.com" }

    var creatorOrigin: String { "https://creator.xiaohongshu.com" }

    var publishURL: URL {
        URL(string: creatorOrigin + "/publish/publish")!
    }

    var noteManagerURL: URL {
        URL(string: creatorOrigin + "/new/note-manager")!
    }

    var creatorHomeURL: URL {
        URL(string: creatorOrigin + "/new/home")!
    }

    var liveListURL: URL {
        URL(string: webOrigin + "/livelist")!
    }

    var liveCenterURL: URL {
        URL(string: creatorOrigin + "/live_center")!
    }

    func liveRoomURL(roomID: String) -> URL {
        URL(string: webOrigin + "/livestream/\(roomID)")!
    }

    /// The site's registrable domain, which its cookies belong to.
    var siteDomain: String { "xiaohongshu.com" }
}
