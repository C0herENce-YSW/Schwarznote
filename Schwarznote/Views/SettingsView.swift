//
//  SettingsView.swift
//  Schwarznote
//
//  Clean macOS System Settings window organized into four top-level sections:
//  - 通用: unified Appearance & Layout live preview (background tone + split layout + font + stepless font size),
//          Storage usage & cache cleanup, and Keyboard shortcuts (empty by default)
//  - 隐私: 100% functional cloud-synced & locally enforced privacy controls
//  - 账号管理: compact avatar list with top-right × remove badge + circular + button to sign in
//  - 关于 Schwarznote: reserved empty page
//

import AppKit
import SwiftUI

struct SettingsView: View {
    enum Category: String, CaseIterable, Identifiable {
        case general = "通用"
        case privacy = "隐私"
        case accounts = "账号管理"
        case about = "关于 Schwarznote"

        var id: String { rawValue }

        var systemImage: String {
            switch self {
            case .general: "gearshape"
            case .privacy: "hand.raised"
            case .accounts: "person.crop.circle"
            case .about: "info.circle"
            }
        }
    }

    @Environment(AuthModel.self) private var auth
    @Environment(ShortcutCenter.self) private var shortcuts
    @Environment(NoteLayoutSettings.self) private var layout
    @Environment(AppearanceSettings.self) private var appearance
    @Environment(PrivacySettings.self) private var privacy

    @State private var selectedCategory: Category = .general
    @State private var storage = StorageManager()
    @State private var editingListKind: PrivacyListKind?
    @State private var showingKeywordsSheet = false
    @State private var showingLoginSheet = false
    @State private var confirmingRemoveAccount = false
    @State private var confirmingClearHistory = false

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detailPane
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(appearance.backgroundColor)
        .task {
            await storage.refresh()
        }
        .task(id: "\(selectedCategory.rawValue)-\(auth.isLoggedIn)") {
            if selectedCategory == .privacy && auth.isLoggedIn {
                await privacy.syncFromServer(client: auth.client)
            }
        }
        .sheet(item: Binding(get: { shortcuts.recording }, set: { shortcuts.recording = $0 })) { action in
            KeyRecordingPrompt(action: action) { shortcuts.recording = nil }
        }
        .sheet(item: $editingListKind) { kind in
            PrivacyUserManagerSheet(kind: kind, privacy: privacy)
        }
        .sheet(isPresented: $showingKeywordsSheet) {
            BlockedKeywordsSheet(privacy: privacy)
        }
        .sheet(isPresented: $showingLoginSheet) {
            SettingsLoginSheet {
                showingLoginSheet = false
            }
        }
        .confirmationDialog(
            "移除账号“\(auth.currentUser?.nickname ?? "当前账号")”并退出登录？",
            isPresented: $confirmingRemoveAccount,
            titleVisibility: .visible
        ) {
            Button("移除并退出登录", role: .destructive) {
                auth.logOut()
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog(
            "确定清空小红书云端浏览记录？",
            isPresented: $confirmingClearHistory,
            titleVisibility: .visible
        ) {
            Button("清空浏览记录", role: .destructive) {
                Task { await privacy.clearCloudBrowseHistory(client: auth.client, isLoggedIn: auth.isLoggedIn) }
            }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: - Left Category Sidebar

    private var sidebar: some View {
        let accent = Color(nsColor: .controlAccentColor)
        return VStack(alignment: .leading, spacing: 6) {
            Text("设置")
                .appFont(.custom(size: 18, bold: true))
                .padding(.horizontal, 10)
                .padding(.bottom, 6)

            GlassContainer(spacing: 4) {
                VStack(spacing: 4) {
                    ForEach(Category.allCases) { category in
                        let isSelected = selectedCategory == category
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                selectedCategory = category
                            }
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: category.systemImage)
                                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                                    .frame(width: 18)
                                Text(category.rawValue)
                                    .appFont(.custom(size: 13.5, bold: isSelected))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(isSelected ? .white : .primary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .liquidGlass(
                                RoundedRectangle(cornerRadius: 10, style: .continuous),
                                tint: isSelected ? accent : nil,
                                interactive: true
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Spacer()
        }
        .padding(14)
        .frame(width: 186)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.primary.opacity(0.025))
    }

    // MARK: - Right Detail Pane

    @ViewBuilder
    private var detailPane: some View {
        switch selectedCategory {
        case .general:
            generalPane
        case .privacy:
            privacyPane
        case .accounts:
            accountsPane
        case .about:
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - 1. 通用 (Appearance & Layout Unified Preview + Font Size + Storage + Shortcuts)

    private var generalPane: some View {
        @Bindable var appearance = appearance
        @Bindable var layout = layout
        let accent = Color(nsColor: .controlAccentColor)
        let mediaPct = Int((layout.activeRatio * 100).rounded())
        let textPct = 100 - mediaPct
        let scalePct = Int((appearance.fontScale * 100).rounded())

        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("通用")
                    .appFont(.title2)

                // Subsection A: 外观与排版 (Unified Live Preview for Background + Split Layout + Font + Font Size)
                settingsCard(title: "外观与排版", icon: "paintbrush") {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 8) {
                            Text("实时预览")
                                .appFont(.custom(size: 13, bold: true))
                            Text("拖动分界线调比例，切换底色、字体或字号即时生效")
                                .appFont(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("媒体 \(mediaPct)% / 文案 \(textPct)%")
                                .appFont(.caption2)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .liquidGlass(Capsule())
                            Button("恢复默认比例") {
                                withAnimation(.spring(duration: 0.24)) {
                                    layout.resetCurrentRatio()
                                }
                            }
                            .liquidGlassButton()
                            .controlSize(.mini)
                        }

                        // Unified interactive live preview
                        NoteLayoutPreviewCanvas()
                            .frame(height: 310)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.75)
                            )
                            .shadow(color: .black.opacity(0.08), radius: 8, y: 3)

                        // Split mode pills
                        HStack(spacing: 10) {
                            Text("笔记页排版")
                                .appFont(.callout)
                                .foregroundStyle(.secondary)
                                .frame(width: 78, alignment: .leading)

                            GlassContainer(spacing: 8) {
                                HStack(spacing: 8) {
                                    ForEach(NoteLayoutMode.allCases) { mode in
                                        let isSelected = layout.mode == mode
                                        Button {
                                            withAnimation(.spring(duration: 0.24)) {
                                                layout.mode = mode
                                            }
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: mode.systemImage)
                                                    .font(.system(size: 12, weight: .semibold))
                                                Text(mode.title)
                                                    .appFont(.custom(size: 12.5, bold: isSelected))
                                            }
                                            .foregroundStyle(isSelected ? .white : .primary)
                                            .padding(.horizontal, 12)
                                            .frame(height: 28)
                                            .contentShape(Capsule())
                                            .liquidGlass(
                                                Capsule(),
                                                tint: isSelected ? accent : nil,
                                                interactive: true
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            Spacer()
                        }

                        Divider().opacity(0.5)

                        // Global background tone swatches
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("全局背景色调")
                                    .appFont(.callout)
                                    .foregroundStyle(.secondary)
                                Text("· \(appearance.preset.title)")
                                    .appFont(.caption)
                                    .foregroundStyle(.tertiary)
                                Spacer()
                                HStack(spacing: 6) {
                                    Text("自定义")
                                        .appFont(.caption)
                                        .foregroundStyle(.secondary)
                                    ColorPicker("自定义", selection: $appearance.customColor, supportsOpacity: false)
                                        .labelsHidden()
                                }
                            }

                            GlassContainer(spacing: 8) {
                                HStack(spacing: 8) {
                                    ForEach(AppBackgroundPreset.selectablePresets) { preset in
                                        let isSelected = appearance.preset == preset
                                        Button {
                                            withAnimation(.snappy(duration: 0.2)) {
                                                appearance.preset = preset
                                            }
                                        } label: {
                                            VStack(spacing: 5) {
                                                ZStack {
                                                    Circle()
                                                        .fill(preset.swatchColor)
                                                        .frame(width: 28, height: 28)
                                                        .overlay(
                                                            Circle()
                                                                .strokeBorder(
                                                                    isSelected ? accent : Color.primary.opacity(0.18),
                                                                    lineWidth: isSelected ? 2.2 : 1
                                                                )
                                                        )
                                                    if isSelected {
                                                        Image(systemName: "checkmark")
                                                            .font(.system(size: 10, weight: .bold))
                                                            .foregroundStyle(accent)
                                                    }
                                                }
                                                Text(preset.title)
                                                    .appFont(.caption2)
                                                    .foregroundStyle(isSelected ? .primary : .secondary)
                                                    .lineLimit(1)
                                            }
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 6)
                                            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                            .liquidGlass(
                                                RoundedRectangle(cornerRadius: 10, style: .continuous),
                                                tint: isSelected ? accent.opacity(0.14) : nil,
                                                interactive: true
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        Divider().opacity(0.5)

                        // Global font selector
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("全局字体")
                                    .appFont(.callout)
                                    .foregroundStyle(.secondary)
                                Text("· \(appearance.fontPreset.title)（\(appearance.fontPreset.subtitle)）")
                                    .appFont(.caption)
                                    .foregroundStyle(.tertiary)
                                Spacer()
                            }

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155, maximum: 220), spacing: 8)], spacing: 8) {
                                ForEach(AppFontPreset.allCases) { fontOption in
                                    let isSelected = appearance.fontPreset == fontOption
                                    Button {
                                        withAnimation(.snappy(duration: 0.2)) {
                                            appearance.fontPreset = fontOption
                                        }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack {
                                                Text(fontOption.title)
                                                    .font(fontOption.font(size: 13, bold: true))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Spacer(minLength: 4)
                                                if isSelected {
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .font(.caption)
                                                        .foregroundStyle(accent)
                                                }
                                            }
                                            Text("落霞与孤鹜齐飞 2026")
                                                .font(fontOption.font(size: 11.5, bold: false))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 8)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .liquidGlass(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous),
                                            tint: isSelected ? accent.opacity(0.16) : nil,
                                            interactive: true
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Divider().opacity(0.5)

                        // Stepless continuous font size slider (live-bound to the same preview above)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("字号无极调节")
                                    .appFont(.callout)
                                    .foregroundStyle(.secondary)
                                Text("· \(scalePct)%")
                                    .appFont(.caption).monospacedDigit()
                                    .foregroundStyle(.tertiary)
                                Spacer()
                                if abs(appearance.fontScale - AppearanceSettings.defaultFontScale) > 0.005 {
                                    Button("恢复 100%") {
                                        withAnimation(.snappy(duration: 0.2)) {
                                            appearance.fontScale = AppearanceSettings.defaultFontScale
                                        }
                                    }
                                    .liquidGlassButton()
                                    .controlSize(.mini)
                                }
                            }

                            HStack(spacing: 12) {
                                Text("A")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)

                                Slider(
                                    value: $appearance.fontScale,
                                    in: AppearanceSettings.fontScaleRange
                                )

                                Text("A")
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                // Subsection B: 存储空间占用
                settingsCard(title: "存储空间占用", icon: "internaldrive") {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("已占用 \(StorageManager.formatBytes(storage.totalBytes))")
                                    .appFont(.headline)
                                Text("清理缓存不会退出当前已登录的小红书账号")
                                    .appFont(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if storage.isScanning || storage.isCleaning {
                                ProgressView()
                                    .controlSize(.small)
                                    .padding(.trailing, 4)
                            }

                            Button("重新计算") {
                                Task { await storage.refresh() }
                            }
                            .liquidGlassButton()
                            .controlSize(.small)
                            .disabled(storage.isScanning || storage.isCleaning)

                            Button("一键清理缓存") {
                                Task { await storage.clearAllCaches() }
                            }
                            .liquidGlassButton(prominent: true)
                            .controlSize(.small)
                            .disabled(storage.isCleaning || (storage.imageCacheBytes + storage.webAndChatCacheBytes == 0))
                        }

                        storageBar

                        Divider().opacity(0.5)

                        storageRow(
                            color: .blue,
                            title: "图片与网络缓存",
                            subtitle: "首页瀑布流缩略图与网络请求缓存",
                            bytes: storage.imageCacheBytes,
                            actionTitle: "清理",
                            disabled: storage.isCleaning || storage.imageCacheBytes == 0
                        ) {
                            Task { await storage.clearImageCache() }
                        }

                        Divider().opacity(0.45)

                        storageRow(
                            color: .orange,
                            title: "聊天记录与网页缓存",
                            subtitle: "私信本地会话缓存、媒体临时文件与网页缓存",
                            bytes: storage.webAndChatCacheBytes,
                            actionTitle: "清理",
                            disabled: storage.isCleaning || storage.webAndChatCacheBytes == 0
                        ) {
                            Task { await storage.clearWebAndChatCache() }
                        }

                        Divider().opacity(0.45)

                        storageRow(
                            color: .purple,
                            title: "本地草稿箱（\(storage.draftCount) 篇）",
                            subtitle: "尚未发布的图文 / 视频草稿记录",
                            bytes: storage.draftsBytes,
                            actionTitle: "清空",
                            disabled: storage.isCleaning || storage.draftCount == 0
                        ) {
                            Task { await storage.clearDrafts() }
                        }

                        if let msg = storage.lastCleanedMessage {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                    .appFont(.caption)
                                Text(msg)
                                    .appFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                // Subsection C: 快捷键 (empty by default)
                settingsCard(title: "快捷键", icon: "keyboard") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("默认不绑定快捷键，可按需录制自定义单键或组合键。")
                                .appFont(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            if !shortcuts.bindings.isEmpty {
                                Button("清空全部") {
                                    shortcuts.recording = nil
                                    shortcuts.resetToDefaults()
                                }
                                .buttonStyle(.link)
                                .appFont(.caption)
                            }
                        }

                        Divider().opacity(0.5)

                        ForEach(Array(ShortcutAction.allCases.enumerated()), id: \.element.id) { idx, action in
                            shortcutRow(for: action)
                            if idx < ShortcutAction.allCases.count - 1 {
                                Divider().opacity(0.35)
                            }
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private var storageBar: some View {
        let total = max(Double(storage.totalBytes), 1)
        let imgRatio = Double(storage.imageCacheBytes) / total
        let chatRatio = Double(storage.webAndChatCacheBytes) / total
        let draftRatio = Double(storage.draftsBytes) / total

        return GeometryReader { geo in
            HStack(spacing: 2) {
                if storage.totalBytes == 0 {
                    Capsule().fill(Color.primary.opacity(0.08))
                } else {
                    if storage.imageCacheBytes > 0 {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.blue.opacity(0.75))
                            .frame(width: max(6, geo.size.width * imgRatio))
                    }
                    if storage.webAndChatCacheBytes > 0 {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.orange.opacity(0.78))
                            .frame(width: max(6, geo.size.width * chatRatio))
                    }
                    if storage.draftsBytes > 0 {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.purple.opacity(0.75))
                            .frame(width: max(6, geo.size.width * draftRatio))
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(height: 8)
        .clipShape(Capsule())
    }

    private func storageRow(
        color: Color,
        title: String,
        subtitle: String,
        bytes: Int64,
        actionTitle: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(color.opacity(0.8))
                .frame(width: 9, height: 9)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .appFont(.callout)
                Text(subtitle)
                    .appFont(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(StorageManager.formatBytes(bytes))
                .appFont(.callout).monospacedDigit()
                .foregroundStyle(.secondary)

            Button(actionTitle, action: action)
                .liquidGlassButton()
                .controlSize(.small)
                .disabled(disabled)
        }
    }

    // MARK: - 2. 隐私 (100% Real Server-Synced + Actively Enforced In-App Controls)

    private var privacyPane: some View {
        @Bindable var privacy = privacy

        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 10) {
                    Text("隐私")
                        .appFont(.title2)
                    Spacer()
                    if privacy.isSyncing {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Button {
                        Task { await privacy.syncFromServer(client: auth.client) }
                    } label: {
                        Label("同步云端状态", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .liquidGlassButton()
                    .controlSize(.small)
                    .disabled(!auth.isLoggedIn || privacy.isSyncing)
                }

                if let err = privacy.syncErrorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(err)
                            .appFont(.caption)
                            .foregroundStyle(.orange)
                        Spacer()
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.orange.opacity(0.1))
                    )
                } else if let status = privacy.syncStatusMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(status)
                            .appFont(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.green.opacity(0.08))
                    )
                }

                // Section 1: 个性化与追踪（云端同步）
                settingsCard(title: "个性化与追踪", icon: "sparkles") {
                    VStack(spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("个性化广告推荐")
                                        .appFont(.callout)
                                    syncBadge(cloud: true)
                                }
                                Text("同步小红书账号云端个性化广告开关，关闭后减少定向广告推荐")
                                    .appFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { privacy.adsPersonalization },
                                set: { newVal in
                                    Task {
                                        await privacy.updateAdsPersonalization(
                                            newVal,
                                            client: auth.client,
                                            isLoggedIn: auth.isLoggedIn
                                        )
                                    }
                                }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .disabled(privacy.isSyncing)
                        }

                        Divider().opacity(0.45)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("外语内容自动翻译")
                                        .appFont(.callout)
                                    syncBadge(cloud: true)
                                }
                                Text("同步小红书网页端自动翻译偏好设置")
                                    .appFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { privacy.webAutoTranslate },
                                set: { newVal in
                                    Task {
                                        await privacy.updateWebAutoTranslate(
                                            newVal,
                                            client: auth.client,
                                            isLoggedIn: auth.isLoggedIn
                                        )
                                    }
                                }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .disabled(privacy.isSyncing)
                        }

                        Divider().opacity(0.45)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("发送防追踪隐私信号（GPC / DNT）")
                                        .appFont(.callout)
                                    syncBadge(cloud: false)
                                }
                                Text("在所有接口请求中附带 Sec-GPC: 1 与 DNT: 1 请求头")
                                    .appFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: $privacy.sendGPC)
                                .labelsHidden()
                                .toggleStyle(.switch)
                        }
                    }
                }

                // Section 2: 浏览记录（云端）
                settingsCard(title: "云端浏览记录", icon: "clock.arrow.circlepath") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("小红书云端浏览记录")
                                    .appFont(.callout)
                                syncBadge(cloud: true)
                            }
                            Text(
                                privacy.browseHistoryCount.map { "当前云端记录约 \($0) 条，清空后将从账号历史中移除" }
                                    ?? "可一键清空小红书账号下的笔记与直播云端浏览记录"
                            )
                            .appFont(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("清空浏览记录", role: .destructive) {
                            confirmingClearHistory = true
                        }
                        .liquidGlassButton()
                        .controlSize(.small)
                        .disabled(!auth.isLoggedIn || privacy.isSyncing)
                    }
                }

                // Section 3: 黑名单与内容屏蔽（云端拉黑 + 应用内实时过滤）
                settingsCard(title: "黑名单与内容屏蔽", icon: "nosign") {
                    VStack(spacing: 12) {
                        privacyListRow(
                            title: "黑名单",
                            subtitle: "云端拉黑该用户，并在发现页、直播、评论与私信中全部隐藏",
                            cloud: true,
                            count: privacy.blocklist.count
                        ) {
                            editingListKind = .blocklist
                        }

                        Divider().opacity(0.45)

                        privacyListRow(
                            title: "私信免打扰名单",
                            subtitle: "同步小红书 IM 免打扰状态，并从私信列表隐藏该对话",
                            cloud: true,
                            count: privacy.mutedUsers.count
                        ) {
                            editingListKind = .mutedUsers
                        }

                        Divider().opacity(0.45)

                        privacyListRow(
                            title: "不看 TA",
                            subtitle: "屏蔽指定博主的笔记、直播与评论，仅在当前客户端生效",
                            cloud: false,
                            count: privacy.hiddenAuthors.count
                        ) {
                            editingListKind = .hiddenAuthors
                        }

                        Divider().opacity(0.45)

                        privacyListRow(
                            title: "屏蔽关键词",
                            subtitle: "自动过滤包含指定关键词的笔记、直播与评论",
                            cloud: false,
                            count: privacy.blockedKeywords.count,
                            unit: "个"
                        ) {
                            showingKeywordsSheet = true
                        }
                    }
                }

                // Section 4: 互动防打扰与主页防窥（应用内实时生效）
                settingsCard(title: "防打扰与主页防窥", icon: "eye.slash") {
                    VStack(spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("一键防护模式")
                                        .appFont(.callout)
                                    syncBadge(cloud: false)
                                }
                                Text("开启后在消息页隐藏非官方私信会话，避免陌生消息打扰")
                                    .appFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: $privacy.protectionMode)
                                .labelsHidden()
                                .toggleStyle(.switch)
                        }

                        Divider().opacity(0.45)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("隐藏「我的收藏」标签页")
                                    .appFont(.callout)
                                Text("在「我的主页」隐藏收藏列表入口，保护个人收藏隐私")
                                    .appFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: $privacy.hideSavedTab)
                                .labelsHidden()
                                .toggleStyle(.switch)
                        }

                        Divider().opacity(0.45)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("隐藏「我的赞过」标签页")
                                    .appFont(.callout)
                                Text("在「我的主页」隐藏赞过列表入口，保护点赞记录隐私")
                                    .appFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: $privacy.hideLikedTab)
                                .labelsHidden()
                                .toggleStyle(.switch)
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private func syncBadge(cloud: Bool) -> some View {
        Text(cloud ? "云端同步" : "本地生效")
            .appFont(.custom(size: 10, bold: true))
            .foregroundStyle(cloud ? Color.green : Color.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(
                Capsule()
                    .fill(cloud ? Color.green.opacity(0.14) : Color.primary.opacity(0.07))
            )
    }

    private func privacyListRow(
        title: String,
        subtitle: String,
        cloud: Bool,
        count: Int,
        unit: String = "人",
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title)
                            .appFont(.callout)
                            .foregroundStyle(.primary)
                        syncBadge(cloud: cloud)
                    }
                    Text(subtitle)
                        .appFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(count == 0 ? "空" : "\(count) \(unit)")
                    .appFont(.caption)
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. 账号管理 (Compact Avatar with top-right × remove badge + circular + sign-in button)

    private var accountsPane: some View {
        let accent = Color(nsColor: .controlAccentColor)

        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("账号管理")
                    .appFont(.title2)

                settingsCard(title: "已登录账号", icon: "person.crop.circle") {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(spacing: 20) {
                            if auth.isLoggedIn {
                                let user = auth.currentUser
                                ZStack(alignment: .topTrailing) {
                                    AvatarView(
                                        author: Author(
                                            id: user?.userId ?? "",
                                            nickname: user?.nickname ?? "已登录",
                                            avatarURL: URL(webImage: user?.avatarURL)
                                        ),
                                        size: 64
                                    )
                                    .overlay(
                                        Circle()
                                            .strokeBorder(accent.opacity(0.85), lineWidth: 2)
                                    )
                                    .shadow(color: .black.opacity(0.12), radius: 5, y: 2)

                                    Button {
                                        confirmingRemoveAccount = true
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(width: 20, height: 20)
                                            .background(Circle().fill(Color.black.opacity(0.75)))
                                            .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.2))
                                    }
                                    .buttonStyle(.plain)
                                    .offset(x: 4, y: -4)
                                    .help("移除账号并退出登录")
                                }
                                .help(user?.nickname ?? "已登录账号")
                            }

                            Button {
                                showingLoginSheet = true
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 24, weight: .light))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 64, height: 64)
                                    .contentShape(Circle())
                                    .liquidGlass(Circle(), interactive: true)
                            }
                            .buttonStyle(.plain)
                            .help("登录小红书账号")

                            Spacer()
                        }
                        .padding(.vertical, 6)

                        Text(
                            auth.isLoggedIn
                                ? "点击头像右上角 × 可移除当前账号并退出登录；点击右侧 + 可登录或切换账号。"
                                : "当前未登录账号，点击上方 + 登录小红书账号。"
                        )
                        .appFont(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    // MARK: - Card Container & Shortcut Row

    private func settingsCard<Content: View>(
        title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: icon)
                .appFont(.headline)

            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.035))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
        )
    }

    private func shortcutRow(for action: ShortcutAction) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(action.title)
                    .appFont(.callout)
                Text(action.detail)
                    .appFont(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()

            if let key = shortcuts.bindings[action] {
                Text(key.name)
                    .font(.system(.callout, design: .rounded).weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .liquidGlass(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Text("未设置")
                    .appFont(.callout)
                    .foregroundStyle(.tertiary)
            }

            Button("录制") {
                shortcuts.recording = action
            }
            .liquidGlassButton()
            .controlSize(.small)

            if shortcuts.bindings[action] != nil {
                Button("清除") {
                    shortcuts.clear(action)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Privacy User Search & Management Sheet (Real Xiaohongshu User Search + Cloud Block/Mute)

private enum PrivacyListKind: String, Identifiable {
    case blocklist = "黑名单"
    case mutedUsers = "私信免打扰名单"
    case hiddenAuthors = "不看 TA"

    var id: String { rawValue }

    var actionVerb: String {
        switch self {
        case .blocklist: "拉黑"
        case .mutedUsers: "免打扰"
        case .hiddenAuthors: "屏蔽"
        }
    }
}

private struct PrivacyUserManagerSheet: View {
    let kind: PrivacyListKind
    let privacy: PrivacySettings

    @Environment(AuthModel.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var searchResults: [UserSearchResult] = []
    @State private var isSearching = false

    private var entries: [PrivacyUserEntry] {
        switch kind {
        case .blocklist: privacy.blocklist
        case .mutedUsers: privacy.mutedUsers
        case .hiddenAuthors: privacy.hiddenAuthors
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(kind.rawValue)
                    .appFont(.headline)
                Spacer()
                Button("完成") { dismiss() }
                    .liquidGlassButton()
                    .controlSize(.small)
            }
            .padding(16)

            Divider()

            HStack(spacing: 8) {
                TextField("搜索小红书用户昵称或小红书号…", text: $query)
                    .textFieldStyle(.roundedBorder)
                if isSearching {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .padding(14)

            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                List {
                    if searchResults.isEmpty && !isSearching {
                        Text("未找到匹配的小红书用户")
                            .appFont(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(searchResults) { result in
                            let alreadyAdded = entries.contains { $0.id == result.author.id }
                            HStack(spacing: 10) {
                                AvatarView(author: result.author, size: 32)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(result.author.nickname)
                                        .appFont(.callout)
                                    if let redID = result.redID, !redID.isEmpty {
                                        Text("小红书号：\(redID)")
                                            .appFont(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Button(alreadyAdded ? "已添加" : kind.actionVerb) {
                                    let entry = PrivacyUserEntry(author: result.author)
                                    Task { await add(entry) }
                                }
                                .liquidGlassButton(prominent: !alreadyAdded)
                                .controlSize(.small)
                                .disabled(alreadyAdded || privacy.isSyncing)
                            }
                        }
                    }
                }
            } else if entries.isEmpty {
                ContentUnavailableView(
                    "暂无\(kind.rawValue)用户",
                    systemImage: "person.slash",
                    description: Text("在上方搜索真实小红书用户即可添加")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(entries) { entry in
                        HStack(spacing: 10) {
                            AvatarView(
                                author: Author(id: entry.id, nickname: entry.nickname, avatarURL: URL(webImage: entry.avatarURL)),
                                size: 30
                            )
                            Text(entry.nickname)
                                .appFont(.callout)
                            Spacer()
                            Button("移除") {
                                Task { await remove(entry) }
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.red)
                            .disabled(privacy.isSyncing)
                        }
                    }
                }
            }
        }
        .frame(width: 460, height: 420)
        .dismissSheetOnOutsideClick { dismiss() }
        .task(id: query) {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, auth.isLoggedIn else {
                searchResults = []
                isSearching = false
                return
            }
            isSearching = true
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            defer { isSearching = false }
            let searchID = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(21))
            if let page = try? await auth.client.searchUsers(keyword: trimmed, page: 1, searchID: searchID) {
                searchResults = page.items
            }
        }
    }

    private func add(_ entry: PrivacyUserEntry) async {
        switch kind {
        case .blocklist:
            await privacy.blockUser(entry, client: auth.client, isLoggedIn: auth.isLoggedIn)
        case .mutedUsers:
            await privacy.muteUser(entry, client: auth.client, isLoggedIn: auth.isLoggedIn)
        case .hiddenAuthors:
            privacy.addHiddenAuthor(entry)
        }
        query = ""
    }

    private func remove(_ entry: PrivacyUserEntry) async {
        switch kind {
        case .blocklist:
            await privacy.unblockUser(entry, client: auth.client, isLoggedIn: auth.isLoggedIn)
        case .mutedUsers:
            await privacy.unmuteUser(entry, client: auth.client, isLoggedIn: auth.isLoggedIn)
        case .hiddenAuthors:
            privacy.removeHiddenAuthor(entry)
        }
    }
}

// MARK: - Blocked Keywords Sheet

private struct BlockedKeywordsSheet: View {
    let privacy: PrivacySettings
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("屏蔽关键词")
                    .appFont(.headline)
                Spacer()
                Button("完成") { dismiss() }
                    .liquidGlassButton()
                    .controlSize(.small)
            }
            .padding(16)

            Divider()

            HStack(spacing: 8) {
                TextField("输入要过滤的关键词（如广告词、剧透词）", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addKeyword)
                Button("添加", action: addKeyword)
                    .liquidGlassButton(prominent: true)
                    .controlSize(.small)
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(14)

            if privacy.blockedKeywords.isEmpty {
                ContentUnavailableView("暂无屏蔽关键词", systemImage: "line.3.horizontal.decrease.circle")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(privacy.blockedKeywords, id: \.self) { keyword in
                        HStack {
                            Text(keyword)
                                .appFont(.callout)
                            Spacer()
                            Button("移除") {
                                privacy.removeBlockedKeyword(keyword)
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.red)
                        }
                    }
                }
            }
        }
        .frame(width: 420, height: 360)
        .dismissSheetOnOutsideClick { dismiss() }
    }

    private func addKeyword() {
        privacy.addBlockedKeyword(input)
        input = ""
    }
}

// MARK: - In-Settings Browser Login Sheet

private struct SettingsLoginSheet: View {
    @Environment(AuthModel.self) private var auth
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("登录小红书账号")
                    .appFont(.headline)
                Spacer()
                Button("关闭", action: onClose)
                    .liquidGlassButton()
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            LoginView()
        }
        .frame(width: 820, height: 600)
        .dismissSheetOnOutsideClick(onClose)
        .onChange(of: auth.isLoggedIn) { _, loggedIn in
            if loggedIn {
                onClose()
            }
        }
    }
}

/// Modal prompt waiting for the user to press a new macOS shortcut key.
struct KeyRecordingPrompt: View {
    let action: ShortcutAction
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "keyboard")
                .font(.system(size: 44))
                .foregroundStyle(Color.accentColor)

            Text("请按下新的快捷键")
                .appFont(.title2)

            Text("用于“\(action.title)”")
                .appFont(.body)
                .foregroundStyle(.secondary)

            Text("支持单键或组合键（⌘ / ⌥ / ⌃ / ⇧），按 Esc 取消")
                .appFont(.caption)
                .foregroundStyle(.tertiary)

            Button("取消", action: cancel)
                .liquidGlassButton()
                .padding(.top, 6)
        }
        .padding(32)
        .frame(width: 380)
        .dismissSheetOnOutsideClick(cancel)
    }
}
