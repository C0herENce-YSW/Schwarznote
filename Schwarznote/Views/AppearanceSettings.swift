//
//  AppearanceSettings.swift
//  Schwarznote
//
//  Persisted global background tint settings, defaulting to a warm book-paper pale yellow.
//

import AppKit
import Observation
import SwiftUI

enum AppBackgroundPreset: String, CaseIterable, Identifiable, Sendable {
    case paper
    case warmCream
    case sage
    case sky
    case lavender
    case system
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .paper: "纸质淡黄"
        case .warmCream: "暖杏羊皮"
        case .sage: "护眼淡绿"
        case .sky: "晴空淡蓝"
        case .lavender: "雾霭淡紫"
        case .system: "跟随系统"
        case .custom: "自定义"
        }
    }

    /// Preview swatch color shown in Settings.
    var swatchColor: Color {
        switch self {
        case .paper: Color(red: 0.976, green: 0.949, blue: 0.875)      // #F9F2DF
        case .warmCream: Color(red: 0.961, green: 0.914, blue: 0.824)  // #F5E9D2
        case .sage: Color(red: 0.922, green: 0.957, blue: 0.918)       // #EBF4EA
        case .sky: Color(red: 0.925, green: 0.953, blue: 0.984)        // #ECF3FB
        case .lavender: Color(red: 0.953, green: 0.933, blue: 0.980)   // #F3EEFA
        case .system: Color(nsColor: .windowBackgroundColor)
        case .custom: Color(red: 0.976, green: 0.949, blue: 0.875)
        }
    }

    var dynamicNSColor: NSColor {
        switch self {
        case .paper:
            return Self.adaptive(
                light: NSColor(srgbRed: 0.976, green: 0.949, blue: 0.875, alpha: 1),
                dark: NSColor(srgbRed: 0.125, green: 0.118, blue: 0.098, alpha: 1)
            )
        case .warmCream:
            return Self.adaptive(
                light: NSColor(srgbRed: 0.961, green: 0.914, blue: 0.824, alpha: 1),
                dark: NSColor(srgbRed: 0.145, green: 0.125, blue: 0.100, alpha: 1)
            )
        case .sage:
            return Self.adaptive(
                light: NSColor(srgbRed: 0.922, green: 0.957, blue: 0.918, alpha: 1),
                dark: NSColor(srgbRed: 0.094, green: 0.122, blue: 0.102, alpha: 1)
            )
        case .sky:
            return Self.adaptive(
                light: NSColor(srgbRed: 0.925, green: 0.953, blue: 0.984, alpha: 1),
                dark: NSColor(srgbRed: 0.088, green: 0.110, blue: 0.135, alpha: 1)
            )
        case .lavender:
            return Self.adaptive(
                light: NSColor(srgbRed: 0.953, green: 0.933, blue: 0.980, alpha: 1),
                dark: NSColor(srgbRed: 0.115, green: 0.102, blue: 0.140, alpha: 1)
            )
        case .system:
            return .windowBackgroundColor
        case .custom:
            return Self.adaptive(
                light: NSColor(srgbRed: 0.976, green: 0.949, blue: 0.875, alpha: 1),
                dark: NSColor(srgbRed: 0.125, green: 0.118, blue: 0.098, alpha: 1)
            )
        }
    }

    private static func adaptive(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }

    static let selectablePresets: [AppBackgroundPreset] = [.paper, .warmCream, .sage, .sky, .lavender, .system]
}

@Observable
final class AppearanceSettings {
    private enum Key {
        static let preset = "appBackgroundPreset"
        static let customR = "appBackgroundCustomR"
        static let customG = "appBackgroundCustomG"
        static let customB = "appBackgroundCustomB"
    }

    var preset: AppBackgroundPreset {
        didSet { UserDefaults.standard.set(preset.rawValue, forKey: Key.preset) }
    }

    var customRed: Double
    var customGreen: Double
    var customBlue: Double

    init() {
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: Key.preset), let saved = AppBackgroundPreset(rawValue: raw) {
            preset = saved
        } else {
            preset = .paper
        }

        if defaults.object(forKey: Key.customR) != nil {
            customRed = defaults.double(forKey: Key.customR)
            customGreen = defaults.double(forKey: Key.customG)
            customBlue = defaults.double(forKey: Key.customB)
        } else {
            customRed = 0.976
            customGreen = 0.949
            customBlue = 0.875
        }
    }

    var customColor: Color {
        get { Color(red: customRed, green: customGreen, blue: customBlue) }
        set {
            if let rgb = NSColor(newValue).usingColorSpace(.sRGB) {
                customRed = Double(rgb.redComponent)
                customGreen = Double(rgb.greenComponent)
                customBlue = Double(rgb.blueComponent)
                let defaults = UserDefaults.standard
                defaults.set(customRed, forKey: Key.customR)
                defaults.set(customGreen, forKey: Key.customG)
                defaults.set(customBlue, forKey: Key.customB)
                preset = .custom
            }
        }
    }

    var backgroundColor: Color {
        if preset == .custom {
            return Color(red: customRed, green: customGreen, blue: customBlue)
        }
        return Color(nsColor: preset.dynamicNSColor)
    }
}
