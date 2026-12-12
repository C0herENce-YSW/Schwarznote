//
//  NoteLayoutSettings.swift
//  Schwarznote
//
//  Persisted note detail split layout preferences (horizontal vs. vertical split,
//  draggable divider ratios) plus the Settings secondary page with interactive preview.
//

import AppKit
import Observation
import SwiftUI

enum NoteLayoutMode: String, CaseIterable, Identifiable, Sendable {
    case horizontal
    case vertical

    var id: String { rawValue }

    var title: String {
        switch self {
        case .horizontal: "左右分屏浏览"
        case .vertical: "上下分屏浏览"
        }
    }

    var subtitle: String {
        switch self {
        case .horizontal: "左侧展示图片或视频，右侧展示文案与评论"
        case .vertical: "上方展示图片或视频，下方展示文案与评论"
        }
    }

    var systemImage: String {
        switch self {
        case .horizontal: "rectangle.split.2x1"
        case .vertical: "rectangle.split.1x2"
        }
    }
}

@Observable
final class NoteLayoutSettings {
    static let defaultHorizontalRatio: Double = 0.58
    static let defaultVerticalRatio: Double = 0.50
    static let horizontalRange: ClosedRange<Double> = 0.30...0.75
    static let verticalRange: ClosedRange<Double> = 0.28...0.72

    private enum Key {
        static let mode = "noteLayoutMode"
        static let horizontalRatio = "noteLayoutHorizontalRatio"
        static let verticalRatio = "noteLayoutVerticalRatio"
    }

    var mode: NoteLayoutMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: Key.mode) }
    }

    var horizontalMediaRatio: Double {
        didSet {
            let clamped = Self.clamp(horizontalMediaRatio, to: Self.horizontalRange)
            if clamped != horizontalMediaRatio {
                horizontalMediaRatio = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Key.horizontalRatio)
        }
    }

    var verticalMediaRatio: Double {
        didSet {
            let clamped = Self.clamp(verticalMediaRatio, to: Self.verticalRange)
            if clamped != verticalMediaRatio {
                verticalMediaRatio = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Key.verticalRatio)
        }
    }

    init() {
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: Key.mode), let saved = NoteLayoutMode(rawValue: raw) {
            mode = saved
        } else {
            mode = .horizontal
        }

        if defaults.object(forKey: Key.horizontalRatio) != nil {
            horizontalMediaRatio = Self.clamp(defaults.double(forKey: Key.horizontalRatio), to: Self.horizontalRange)
        } else {
            horizontalMediaRatio = Self.defaultHorizontalRatio
        }

        if defaults.object(forKey: Key.verticalRatio) != nil {
            verticalMediaRatio = Self.clamp(defaults.double(forKey: Key.verticalRatio), to: Self.verticalRange)
        } else {
            verticalMediaRatio = Self.defaultVerticalRatio
        }
    }

    var activeRatio: Double {
        get { mode == .horizontal ? horizontalMediaRatio : verticalMediaRatio }
        set {
            switch mode {
            case .horizontal: horizontalMediaRatio = newValue
            case .vertical: verticalMediaRatio = newValue
            }
        }
    }

    var activeRange: ClosedRange<Double> {
        mode == .horizontal ? Self.horizontalRange : Self.verticalRange
    }

    var summaryText: String {
        let mediaPct = Int((activeRatio * 100).rounded())
        let textPct = 100 - mediaPct
        let shortMode = mode == .horizontal ? "左右分屏" : "上下分屏"
        return "\(shortMode) · 媒体 \(mediaPct)% / 文案 \(textPct)%"
    }

    func resetCurrentRatio() {
        switch mode {
        case .horizontal: horizontalMediaRatio = Self.defaultHorizontalRatio
        case .vertical: verticalMediaRatio = Self.defaultVerticalRatio
        }
    }

    static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

// MARK: - Reusable Draggable Split Divider

/// Draggable Liquid Glass divider used both in the Settings live preview and in NoteDetailView.
struct SplitDragDivider: View {
    enum Axis { case horizontal, vertical }

    let axis: Axis
    @Binding var ratio: Double
    let totalLength: CGFloat
    let range: ClosedRange<Double>
    let coordinateSpaceName: String

    @State private var isHovered = false
    @State private var isDragging = false

    private var isActive: Bool { isHovered || isDragging }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color.primary.opacity(isActive ? 0.14 : 0.07))
                .frame(
                    width: axis == .horizontal ? 1 : nil,
                    height: axis == .vertical ? 1 : nil
                )

            Capsule()
                .fill(isActive ? Color.accentColor.opacity(0.85) : Color.secondary.opacity(0.45))
                .frame(
                    width: axis == .horizontal ? (isActive ? 5 : 4) : (isActive ? 46 : 36),
                    height: axis == .horizontal ? (isActive ? 46 : 36) : (isActive ? 5 : 4)
                )
                .padding(axis == .horizontal ? .horizontal : .vertical, 3)
                .liquidGlass(Capsule(), interactive: true)
                .animation(.easeOut(duration: 0.14), value: isActive)
        }
        .frame(
            width: axis == .horizontal ? 12 : nil,
            height: axis == .vertical ? 12 : nil
        )
        .frame(
            maxWidth: axis == .vertical ? .infinity : nil,
            maxHeight: axis == .horizontal ? .infinity : nil
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
            if hovering {
                (axis == .horizontal ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push()
            } else if !isDragging {
                NSCursor.pop()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named(coordinateSpaceName))
                .onChanged { value in
                    if !isDragging { isDragging = true }
                    guard totalLength > 0 else { return }
                    let position = axis == .horizontal ? value.location.x : value.location.y
                    ratio = NoteLayoutSettings.clamp(Double(position / totalLength), to: range)
                }
                .onEnded { _ in
                    isDragging = false
                    if !isHovered {
                        NSCursor.pop()
                    }
                }
        )
    }
}

// MARK: - Settings Secondary Page: 笔记页排版

struct NoteLayoutSettingsView: View {
    @Environment(NoteLayoutSettings.self) private var layout
    let onBack: () -> Void

    var body: some View {
        @Bindable var layout = layout

        VStack(spacing: 0) {
            topBar
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    modePickerSection
                    previewSection
                }
                .frame(maxWidth: 920)
                .frame(maxWidth: .infinity)
                .padding(24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var topBar: some View {
        GlassContainer(spacing: 12) {
            HStack(spacing: 12) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                        .liquidGlass(Circle(), interactive: true)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .help("返回设置 (Esc)")

                Text("笔记页排版")
                    .font(.headline)

                Spacer()

                Button("恢复默认比例") {
                    withAnimation(.spring(duration: 0.25)) {
                        layout.resetCurrentRatio()
                    }
                }
                .liquidGlassButton()
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var modePickerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("分屏方式")
                .font(.headline)

            GlassContainer(spacing: 14) {
                HStack(spacing: 14) {
                    ForEach(NoteLayoutMode.allCases) { option in
                        let isSelected = layout.mode == option
                        Button {
                            withAnimation(.spring(duration: 0.25)) {
                                layout.mode = option
                            }
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: option.systemImage)
                                    .font(.title2)
                                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                    .frame(width: 36)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(option.title)
                                        .font(.callout.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text(option.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }

                                Spacer(minLength: 0)

                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(isSelected ? Color.accentColor : .secondary.opacity(0.45))
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .liquidGlass(
                                RoundedRectangle(cornerRadius: 16, style: .continuous),
                                tint: isSelected ? Color.accentColor.opacity(0.22) : nil,
                                interactive: true
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var previewSection: some View {
        let mediaPercent = Int((layout.activeRatio * 100).rounded())
        let textPercent = 100 - mediaPercent

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("排版示例预览")
                    .font(.headline)

                Text("拖动中间分界线可自由调整两个模块大小")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                GlassContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Text("媒体区 \(mediaPercent)%")
                            .font(.caption.monospacedDigit().weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .liquidGlass(Capsule())

                        Text("文案区 \(textPercent)%")
                            .font(.caption.monospacedDigit().weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .liquidGlass(Capsule())
                    }
                }
            }

            NoteLayoutPreviewCanvas()
                .frame(height: 460)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .liquidGlass(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
        }
    }
}

/// Interactive mock of NoteDetailView inside Settings -> 笔记页排版.
private struct NoteLayoutPreviewCanvas: View {
    @Environment(NoteLayoutSettings.self) private var layout
    @Environment(AppearanceSettings.self) private var appearance
    private let spaceName = "NoteLayoutPreviewSpace"

    var body: some View {
        @Bindable var layout = layout

        GeometryReader { geo in
            if layout.mode == .horizontal {
                let dividerWidth: CGFloat = 12
                let available = max(geo.size.width - dividerWidth, 1)
                let mediaWidth = available * layout.horizontalMediaRatio

                HStack(spacing: 0) {
                    mockMediaPane
                        .frame(width: mediaWidth, height: geo.size.height)

                    SplitDragDivider(
                        axis: .horizontal,
                        ratio: $layout.horizontalMediaRatio,
                        totalLength: available,
                        range: NoteLayoutSettings.horizontalRange,
                        coordinateSpaceName: spaceName
                    )

                    mockTextPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                let dividerHeight: CGFloat = 12
                let available = max(geo.size.height - dividerHeight, 1)
                let mediaHeight = available * layout.verticalMediaRatio

                VStack(spacing: 0) {
                    mockMediaPane
                        .frame(width: geo.size.width, height: mediaHeight)

                    SplitDragDivider(
                        axis: .vertical,
                        ratio: $layout.verticalMediaRatio,
                        totalLength: available,
                        range: NoteLayoutSettings.verticalRange,
                        coordinateSpaceName: spaceName
                    )

                    mockTextPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .coordinateSpace(name: spaceName)
    }

    private var mockMediaPane: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.13, green: 0.14, blue: 0.18), Color(red: 0.08, green: 0.09, blue: 0.12)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.accentColor.opacity(0.55), Color.orange.opacity(0.4)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(maxWidth: 220, maxHeight: 220)
                    .aspectRatio(3.0 / 4.0, contentMode: .fit)
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 32))
                                .foregroundStyle(.white.opacity(0.9))
                            Text("图片 / 视频区域")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    }

                HStack(spacing: 6) {
                    ForEach(0..<4, id: \.self) { idx in
                        Capsule()
                            .fill(idx == 0 ? Color.white : Color.white.opacity(0.3))
                            .frame(width: idx == 0 ? 18 : 6, height: 5)
                    }
                }
            }
            .padding(20)
        }
        .overlay(alignment: .topTrailing) {
            Text("1 / 4")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .liquidGlass(Capsule(), clear: true)
                .padding(12)
        }
        .clipped()
    }

    private var mockTextPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.left")
                    .font(.caption.weight(.semibold))
                    .frame(width: 24, height: 24)
                    .liquidGlass(Circle())

                Circle()
                    .fill(Color.accentColor.opacity(0.3))
                    .frame(width: 24, height: 24)
                    .overlay {
                        Image(systemName: "person.fill")
                            .font(.caption2)
                            .foregroundStyle(Color.accentColor)
                    }

                Text("小红书博主")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)

                Spacer()

                Text("关注")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .liquidGlass(Capsule(), tint: Color.accentColor)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("沉浸式笔记详情排版示例")
                        .font(.callout.bold())

                    Text("这里展示笔记正文内容、#话题标签 与 @用户提及。拖动中间分界线可以自由调节图片与文案的占比，设置会立即同步到所有笔记详情页。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)

                    Divider()

                    HStack(spacing: 8) {
                        Label("1.2万", systemImage: "heart.fill")
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .liquidGlass(Capsule(), tint: Color.accentColor.opacity(0.2))

                        Label("3420", systemImage: "star")
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .liquidGlass(Capsule())

                        Label("分享", systemImage: "arrowshape.turn.up.right")
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .liquidGlass(Capsule())

                        Spacer()
                    }
                    .font(.caption2)

                    HStack(spacing: 6) {
                        Text("说点什么…")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .liquidGlass(Capsule())

                        Text("发送")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .liquidGlass(Capsule(), tint: Color.accentColor)
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        Text("共 128 条评论")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)

                        mockCommentRow(author: "路人甲", text: "这个排版太舒服了，左右上下都能自己调！")
                        mockCommentRow(author: "设计控", text: "液态玻璃的质感配沉浸浏览体验很赞～")
                    }
                }
                .padding(14)
            }
        }
        .background(appearance.backgroundColor)
    }

    private func mockCommentRow(author: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(Color.secondary.opacity(0.25))
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(author)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(text)
                    .font(.caption2)
            }
            Spacer(minLength: 0)
        }
    }
}
