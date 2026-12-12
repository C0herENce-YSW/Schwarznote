//
//  Shortcuts.swift
//  Schwarznote
//

import AppKit
import Carbon.HIToolbox
import Foundation
import Observation

enum ShortcutAction: String, CaseIterable, Identifiable, Codable {
    case like, collect, comment, backToTop

    var id: String { rawValue }

    var title: String {
        switch self {
        case .like: "点赞"
        case .collect: "收藏"
        case .comment: "评论"
        case .backToTop: "返回顶部"
        }
    }

    var detail: String {
        switch self {
        case .like: "在笔记详情或分享查看器中点赞"
        case .collect: "在笔记详情或分享查看器中收藏"
        case .comment: "在笔记详情中聚焦评论输入框"
        case .backToTop: "在发现、搜索或消息列表回到顶部"
        }
    }
}

/// A macOS keyboard shortcut: virtual key code + modifier mask + human-readable label.
struct ShortcutKey: Codable, Hashable {
    let keyCode: UInt16
    let modifiers: UInt
    let name: String

    static let defaultLike = ShortcutKey(keyCode: UInt16(kVK_ANSI_L), modifiers: 0, name: "L")
    static let defaultCollect = ShortcutKey(keyCode: UInt16(kVK_ANSI_S), modifiers: 0, name: "S")
    static let defaultComment = ShortcutKey(keyCode: UInt16(kVK_ANSI_C), modifiers: 0, name: "C")
    static let defaultBackToTop = ShortcutKey(keyCode: UInt16(kVK_ANSI_T), modifiers: 0, name: "T")

    var hasCommandOrControlOrOption: Bool {
        let flags = NSEvent.ModifierFlags(rawValue: modifiers)
        return !flags.intersection([.command, .control, .option]).isEmpty
    }

    init(keyCode: UInt16, modifiers: UInt, name: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.name = name
    }

    /// Builds a shortcut from a key-down event. Returns `nil` for bare navigation keys.
    init?(_ event: NSEvent) {
        let relevant = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let code = event.keyCode

        // Don't bind bare navigation or editing keys without a command/control/option modifier.
        let hasPrimaryModifier = !relevant.intersection([.command, .control, .option]).isEmpty
        if !hasPrimaryModifier && Self.reservedBareKeyCodes.contains(code) {
            return nil
        }

        let keyLabel = Self.label(for: code, characters: event.charactersIgnoringModifiers)
        guard !keyLabel.isEmpty else { return nil }

        var prefix = ""
        if relevant.contains(.control) { prefix += "⌃" }
        if relevant.contains(.option) { prefix += "⌥" }
        if relevant.contains(.shift) { prefix += "⇧" }
        if relevant.contains(.command) { prefix += "⌘" }

        self.init(keyCode: code, modifiers: relevant.rawValue, name: prefix + keyLabel)
    }

    private static let reservedBareKeyCodes: Set<UInt16> = [
        UInt16(kVK_UpArrow), UInt16(kVK_DownArrow), UInt16(kVK_LeftArrow), UInt16(kVK_RightArrow),
        UInt16(kVK_Return), UInt16(kVK_ANSI_KeypadEnter), UInt16(kVK_Escape), UInt16(kVK_Tab),
        UInt16(kVK_Delete), UInt16(kVK_ForwardDelete),
    ]

    private static func label(for keyCode: UInt16, characters: String?) -> String {
        switch Int(keyCode) {
        case kVK_Space: return "空格"
        case kVK_Return, kVK_ANSI_KeypadEnter: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_Home: return "Home"
        case kVK_End: return "End"
        case kVK_PageUp: return "PageUp"
        case kVK_PageDown: return "PageDown"
        default:
            guard let raw = characters, !raw.isEmpty else { return "" }
            return raw.uppercased()
        }
    }
}

/// Key bindings, the key event router, and the "press a key to assign it" mode.
@Observable
final class ShortcutCenter {
    private(set) var bindings: [ShortcutAction: ShortcutKey]
    /// Set while Settings waits for the user to press the new key for this action.
    var recording: ShortcutAction?
    /// Paused while something else owns keys, e.g. the full-screen video player.
    var isPaused = false
    /// Installed by the active detail screen (note detail / shared content viewer).
    @ObservationIgnored var handler: ((ShortcutAction) -> Void)?
    /// Installed by top-level list screens for actions like `.backToTop`.
    @ObservationIgnored var backToTopHandler: (() -> Void)?

    static let defaults: [ShortcutAction: ShortcutKey] = [
        .like: .defaultLike,
        .collect: .defaultCollect,
        .comment: .defaultComment,
        .backToTop: .defaultBackToTop,
    ]
    private static let storageKey = "macosShortcutBindings"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode([ShortcutAction: ShortcutKey].self, from: data) {
            bindings = saved
        } else {
            bindings = Self.defaults
        }
    }

    func assign(_ key: ShortcutKey, to action: ShortcutAction) {
        // One key, one action: take it away from whatever had it.
        for (other, bound) in bindings where bound == key { bindings[other] = nil }
        bindings[action] = key
        save()
    }

    func clear(_ action: ShortcutAction) {
        bindings[action] = nil
        save()
    }

    func resetToDefaults() {
        bindings = Self.defaults
        save()
    }

    /// Attempts to handle a key press. Returns `true` if the event was consumed.
    @discardableResult
    func handle(_ key: ShortcutKey) -> Bool {
        if let action = recording {
            assign(key, to: action)
            recording = nil
            return true
        }
        guard !isPaused, let action = bindings.first(where: { $0.value == key })?.key else {
            return false
        }
        if action == .backToTop, let backToTopHandler {
            backToTopHandler()
            return true
        }
        if let handler {
            handler(action)
            return true
        }
        return false
    }

    private func save() {
        if let data = try? JSONEncoder().encode(bindings) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
