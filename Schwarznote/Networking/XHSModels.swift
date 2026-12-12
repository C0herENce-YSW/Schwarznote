//
//  XHSModels.swift
//  Schwarznote
//

import Foundation

/// Common envelope: `{"code":0,"success":true,"msg":"成功","data":{...}}`
nonisolated struct XHSResponse<T: Decodable & Sendable>: Decodable, Sendable {
    let code: Int
    let success: Bool
    let msg: String?
    let data: T?
}

/// `POST /api/sns/web/v1/homefeed` → data
nonisolated struct HomefeedPayload: Decodable, Sendable {
    let cursor: String
    let notes: [Note]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        cursor = c.string("cursor_score") ?? ""
        notes = c.value(LossyArray<Note>.self, "items")?.elements ?? []
    }
}

/// `GET /api/sns/web/v2/user/me` → data (only the fields we use).
nonisolated struct XHSUser: Decodable, Sendable, Equatable {
    let userId: String?
    let nickname: String?
    let avatarURL: String?
    let guest: Bool?

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case nickname
        case avatarURL = "images"
        case guest
    }
}
