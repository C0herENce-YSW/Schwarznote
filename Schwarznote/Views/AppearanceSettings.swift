//
//  AppearanceSettings.swift
//  Schwarznote
//
//  Persisted global appearance settings:
//  - Global background tint (defaults to warm book-paper pale yellow)
//  - Global font family (defaults to classic iOS 7 thin: Helvetica Neue Light + STHeitiSC-Light)
//

import AppKit
import Observation
import SwiftUI

// MARK: - Global Font Presets

enum AppFontPreset: String, CaseIterable, Identifiable, Sendable {
    case ios7Thin
    case hiragino
    case pingFangLight
    case pingFangRegular
    case songti
    case kaiti
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ios7Thin: "iOS 7 经典细体"
        case .hiragino: "冬青黑体"
        case .pingFangLight: "苹方细体"
        case .pingFangRegular: "苹方常规"
        case .songti: "书卷宋体"
        case .kaiti: "手写楷体"
        case .system: "跟随系统"
        }
    }

    var subtitle: String {
        switch self {
        case .ios7Thin: "Helvetica Neue Light + 华文细黑"
        case .hiragino: "Hiragino Sans GB W3"
        case .pingFangLight: "PingFang SC Light"
        case .pingFangRegular: "PingFang SC Regular"
        case .songti: "宋体-简 细体"
        case .kaiti: "楷体-简"
        case .system: "macOS 默认系统字体"
        }
    }

    func font(size: CGFloat, bold: Bool = false) -> Font {
        switch self {
        case .ios7Thin:
            let latin = bold ? "HelveticaNeue-Medium" : "HelveticaNeue-Light"
            let cjk = bold ? "STHeitiSC-Medium" : "STHeitiSC-Light"
            return Self.cascadedFont(primary: latin, fallback: cjk, size: size)
        case .hiragino:
            let name = bold ? "HiraginoSansGB-W6" : "HiraginoSansGB-W3"
            return Self.namedFont(name, size: size)
        case .pingFangLight:
            let name = bold ? "PingFangSC-Medium" : "PingFangSC-Light"
            return Self.namedFont(name, size: size)
        case .pingFangRegular:
            let name = bold ? "PingFangSC-Semibold" : "PingFangSC-Regular"
            return Self.namedFont(name, size: size)
        case .songti:
            let name = bold ? "STSongti-SC-Bold" : "STSongti-SC-Light"
            return Self.namedFont(name, size: size)
        case .kaiti:
            let name = bold ? "STKaitiSC-Bold" : "STKaitiSC-Regular"
            return Self.namedFont(name, size: size)
        case .system:
            return .system(size: size, weight: bold ? .semibold : .regular)
        }
    }

    private static func cascadedFont(primary: String, fallback: String, size: CGFloat) -> Font {
        let fallbackDesc = NSFontDescriptor(name: fallback, size: size)
        let primaryDesc = NSFontDescriptor(name: primary, size: size)
            .addingAttributes([.cascadeList: [fallbackDesc]])
        if let nsFont = NSFont(descriptor: primaryDesc, size: size) {
            return Font(nsFont)
        }
        return namedFont(fallback, size: size)
    }

    private static func namedFont(_ name: String, size: CGFloat) -> Font {
        if let nsFont = NSFont(name: name, size: size) {
            return Font(nsFont)
        }
        return .system(size: size)
    }
}

enum AppTextStyle: Sendable {
    case title
    case title2
    case title3Bold
    case headline
    case body
    case callout
    case calloutMedium
    case subheadline
    case caption
    case captionBold
    case caption2
    case custom(size: CGFloat, bold: Bool = false)

    var spec: (size: CGFloat, bold: Bool) {
        switch self {
        case .title: (26, true)
        case .title2: (20, true)
        case .title3Bold: (17, true)
        case .headline: (14.5, true)
        case .body: (14, false)
        case .callout: (13, false)
        case .calloutMedium: (13, true)
        case .subheadline: (12.5, false)
        case .caption: (11.5, false)
        case .captionBold: (11.5, true)
        case .caption2: (10.5, false)
        case .custom(let size, let bold): (size, bold)
        }
    }
}

private struct AppFontModifier: ViewModifier {
    @Environment(AppearanceSettings.self) private var appearance
    let style: AppTextStyle

    func body(content: Content) -> some View {
        let spec = style.spec
        content.font(appearance.font(size: spec.size, bold: spec.bold))
    }
}

extension View {
    /// Applies the user's selected global font preset (default: iOS 7 classic thin) at the given style.
    func appFont(_ style: AppTextStyle) -> some View {
        modifier(AppFontModifier(style: style))
    }
}

// MARK: - Global Background Presets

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
    static let fontScaleRange: ClosedRange<Double> = 0.78...1.38
    static let defaultFontScale: Double = 1.0

    private enum Key {
        static let preset = "appBackgroundPreset"
        static let customR = "appBackgroundCustomR"
        static let customG = "appBackgroundCustomG"
        static let customB = "appBackgroundCustomB"
        static let fontPreset = "appFontPreset"
        static let fontScale = "appFontScale"
    }

    var preset: AppBackgroundPreset {
        didSet { UserDefaults.standard.set(preset.rawValue, forKey: Key.preset) }
    }

    var fontPreset: AppFontPreset {
        didSet { UserDefaults.standard.set(fontPreset.rawValue, forKey: Key.fontPreset) }
    }

    /// Stepless continuous global font size multiplier (0.78× ... 1.38×).
    var fontScale: Double {
        didSet {
            let clamped = min(max(fontScale, Self.fontScaleRange.lowerBound), Self.fontScaleRange.upperBound)
            if clamped != fontScale {
                fontScale = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Key.fontScale)
        }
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

        if let rawFont = defaults.string(forKey: Key.fontPreset), let savedFont = AppFontPreset(rawValue: rawFont) {
            fontPreset = savedFont
        } else {
            fontPreset = .ios7Thin
        }

        if defaults.object(forKey: Key.fontScale) != nil {
            let savedScale = defaults.double(forKey: Key.fontScale)
            fontScale = min(max(savedScale, Self.fontScaleRange.lowerBound), Self.fontScaleRange.upperBound)
        } else {
            fontScale = Self.defaultFontScale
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

    func font(size: CGFloat, bold: Bool = false) -> Font {
        fontPreset.font(size: size * CGFloat(fontScale), bold: bold)
    }

    func font(_ style: AppTextStyle) -> Font {
        let spec = style.spec
        return fontPreset.font(size: spec.size * CGFloat(fontScale), bold: spec.bold)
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
