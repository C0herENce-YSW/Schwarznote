//
//  EditProfileSheet.swift
//  Schwarznote
//
//  macOS Control Center Bento-style "编辑资料" editor modeled after the Xiaohongshu mobile client:
//  - Avatar & Background pickers
//  - Name, rednote ID, ID verification display, Bio
//  - Gender, Birthday, Region, Occupation, Education, Original certification
//  - Homepage component management (widgets) + live Preview mode
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Local Editable Profile Model

struct LocalProfileOverrides: Codable, Equatable, Sendable {
    enum Gender: String, CaseIterable, Codable, Identifiable, Sendable {
        case female = "女"
        case male = "男"
        case secret = "保密"

        var id: String { rawValue }
    }

    var nickname: String = ""
    var redID: String = ""
    var hideRealName: Bool = true
    var bio: String = ""
    var gender: Gender = .secret
    var birthdayEnabled: Bool = false
    var birthday: Date = Calendar.current.date(from: DateComponents(year: 2000, month: 1, day: 1)) ?? Date()
    var region: String = ""
    var occupation: String = ""
    var education: String = ""
    var originalCertified: Bool = false
    var avatarLocalPath: String?
    var backgroundLocalPath: String?
    var widgetShop: Bool = true
    var widgetGroupChat: Bool = true
    var widgetCollections: Bool = false

    var enabledWidgetCount: Int {
        [widgetShop, widgetGroupChat, widgetCollections].filter { $0 }.count
    }

    static func storageKey(for userID: String) -> String {
        "schwarznote.profileOverrides.v1.\(userID.isEmpty ? "default" : userID)"
    }

    static func load(for userID: String) -> LocalProfileOverrides? {
        guard let data = UserDefaults.standard.data(forKey: storageKey(for: userID)),
              let decoded = try? JSONDecoder().decode(LocalProfileOverrides.self, from: data)
        else { return nil }
        return decoded
    }

    func save(for userID: String) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey(for: userID))
    }
}

// MARK: - macOS Control Center Bento Edit Profile Sheet

struct EditProfileSheet: View {
    @Environment(AppearanceSettings.self) private var appearance
    @Environment(\.dismiss) private var dismiss

    let userID: String
    let remoteAvatarURL: URL?
    let remoteBackgroundURL: URL?
    let onSave: (LocalProfileOverrides) -> Void

    @State private var draft: LocalProfileOverrides
    @State private var showingPreview = false
    @State private var showingWidgetSheet = false

    init(
        userID: String,
        initial: LocalProfileOverrides,
        remoteAvatarURL: URL?,
        remoteBackgroundURL: URL? = nil,
        onSave: @escaping (LocalProfileOverrides) -> Void
    ) {
        self.userID = userID
        self.remoteAvatarURL = remoteAvatarURL
        self.remoteBackgroundURL = remoteBackgroundURL
        self.onSave = onSave
        _draft = State(initialValue: initial)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            ScrollView {
                if showingPreview {
                    previewCard
                        .padding(20)
                } else {
                    bentoGrid
                        .padding(18)
                }
            }
        }
        .frame(width: 680, height: 610)
        .background(appearance.backgroundColor)
        .dismissSheetOnOutsideClick { dismiss() }
    }

    // MARK: - Top Bar

    private var headerBar: some View {
        let accent = Color(nsColor: .controlAccentColor)
        return HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
                    .liquidGlass(Circle(), interactive: true)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)

            Text("编辑资料")
                .appFont(.headline)

            Spacer()

            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    showingPreview.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: showingPreview ? "slider.horizontal.3" : "eye")
                        .font(.system(size: 12))
                    Text(showingPreview ? "返回编辑" : "预览")
                        .appFont(.custom(size: 12.5, bold: false))
                }
                .padding(.horizontal, 12)
                .frame(height: 28)
                .contentShape(Capsule())
                .liquidGlass(Capsule(), interactive: true)
            }
            .buttonStyle(.plain)

            Button {
                draft.save(for: userID)
                onSave(draft)
                dismiss()
            } label: {
                Text("保存")
                    .appFont(.custom(size: 12.5, bold: true))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15)
                    .frame(height: 28)
                    .contentShape(Capsule())
                    .liquidGlass(Capsule(), tint: accent, interactive: true)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    // MARK: - Control Center Bento Grid

    private var bentoGrid: some View {
        VStack(spacing: 12) {
            // Row 1: Hero Avatar + Name / Red ID / Verification  |  Background Tile
            HStack(spacing: 12) {
                identityTile
                    .frame(maxWidth: .infinity)
                backgroundTile
                    .frame(width: 210)
            }

            // Row 2: Full-width Bio Tile
            bioTile

            // Row 3: 2-Column Bento Tiles (Basic Info | Identity & School)
            HStack(alignment: .top, spacing: 12) {
                basicInfoTile
                    .frame(maxWidth: .infinity)
                careerAndEducationTile
                    .frame(maxWidth: .infinity)
            }

            // Row 4: Homepage Widget Management Tile
            widgetManagementTile
        }
    }

    // MARK: - Bento Tiles

    private var identityTile: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Button {
                    pickLocalImage { draft.avatarLocalPath = $0 }
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        avatarPreview(size: 62)
                        Image(systemName: "camera.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Color.black.opacity(0.72)))
                            .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1))
                    }
                }
                .buttonStyle(.plain)
                .help("更换头像")

                VStack(alignment: .leading, spacing: 6) {
                    controlRow(label: "名字") {
                        TextField("输入昵称", text: $draft.nickname)
                            .textFieldStyle(.plain)
                            .appFont(.custom(size: 14, bold: true))
                    }

                    Divider().opacity(0.5)

                    controlRow(label: "小红书号") {
                        TextField("小红书号", text: $draft.redID)
                            .textFieldStyle(.plain)
                            .appFont(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Divider().opacity(0.5)

            HStack {
                Label("实名信息", systemImage: "checkmark.shield")
                    .appFont(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $draft.hideRealName) {
                    Text("隐藏实名").tag(true)
                    Text("显示实名").tag(false)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 156)
                .controlSize(.small)
            }
        }
        .padding(14)
        .bentoTile()
    }

    private var backgroundTile: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("背景图", systemImage: "photo.fill")
                    .appFont(.custom(size: 12.5, bold: true))
                    .foregroundStyle(.secondary)
                Spacer()
                if draft.backgroundLocalPath != nil {
                    Button("清除") {
                        draft.backgroundLocalPath = nil
                    }
                    .buttonStyle(.plain)
                    .appFont(.caption2)
                    .foregroundStyle(.secondary)
                }
            }

            Button {
                pickLocalImage { draft.backgroundLocalPath = $0 }
            } label: {
                ZStack {
                    if let path = draft.backgroundLocalPath, let nsImage = NSImage(contentsOfFile: path) {
                        Image(nsImage: nsImage)
                            .resizable()
                            .scaledToFill()
                    } else if let remoteBackgroundURL {
                        CachedAsyncImage(url: remoteBackgroundURL, maxPixelSize: 480, contentMode: .fill) {
                            Color.primary.opacity(0.06)
                        }
                    } else {
                        LinearGradient(
                            colors: [
                                Color(nsColor: .controlAccentColor).opacity(0.24),
                                Color.orange.opacity(0.16),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        VStack(spacing: 4) {
                            Image(systemName: "photo.badge.plus")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                            Text("点击选择背景")
                                .appFont(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.75)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .bentoTile()
    }

    private var bioTile: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("简介", systemImage: "text.quote")
                    .appFont(.custom(size: 12.5, bold: true))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(draft.bio.count) / 100")
                    .appFont(.caption2)
                    .foregroundStyle(.tertiary)
            }

            TextEditor(text: Binding(
                get: { draft.bio },
                set: { draft.bio = String($0.prefix(100)) }
            ))
            .scrollContentBackground(.hidden)
            .appFont(.callout)
            .frame(height: 54)
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
        }
        .padding(14)
        .bentoTile()
    }

    private var basicInfoTile: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label("基础信息", systemImage: "person.text.rectangle")
                .appFont(.custom(size: 12.5, bold: true))
                .foregroundStyle(.secondary)

            HStack {
                Text("性别")
                    .appFont(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $draft.gender) {
                    ForEach(LocalProfileOverrides.Gender.allCases) { g in
                        Text(g.rawValue).tag(g)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 150)
                .controlSize(.small)
            }

            Divider().opacity(0.45)

            HStack {
                Toggle(isOn: $draft.birthdayEnabled) {
                    Text("生日")
                        .appFont(.callout)
                        .foregroundStyle(.secondary)
                }
                .toggleStyle(.switch)
                .controlSize(.mini)

                Spacer()

                if draft.birthdayEnabled {
                    DatePicker("", selection: $draft.birthday, displayedComponents: .date)
                        .labelsHidden()
                        .datePickerStyle(.compact)
                        .controlSize(.small)
                } else {
                    Text("未设置")
                        .appFont(.caption)
                        .foregroundStyle(.tertiary)
                }
            }

            Divider().opacity(0.45)

            controlRow(label: "地区") {
                TextField("填写所在地区", text: $draft.region)
                    .textFieldStyle(.plain)
                    .appFont(.callout)
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(14)
        .bentoTile()
    }

    private var careerAndEducationTile: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label("背景与认证", systemImage: "graduationcap")
                .appFont(.custom(size: 12.5, bold: true))
                .foregroundStyle(.secondary)

            controlRow(label: "职业") {
                TextField("填写职业", text: $draft.occupation)
                    .textFieldStyle(.plain)
                    .appFont(.callout)
                    .multilineTextAlignment(.trailing)
            }

            Divider().opacity(0.45)

            controlRow(label: "学校") {
                TextField("填写学校或学历", text: $draft.education)
                    .textFieldStyle(.plain)
                    .appFont(.callout)
                    .multilineTextAlignment(.trailing)
            }

            Divider().opacity(0.45)

            HStack {
                Text("原创认证")
                    .appFont(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(draft.originalCertified ? "已完成原创认证" : "未完成原创认证")
                    .appFont(.caption)
                    .foregroundStyle(draft.originalCertified ? Color.accentColor : Color.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
            }
        }
        .padding(14)
        .bentoTile()
    }

    private var widgetManagementTile: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("主页组件管理", systemImage: "square.grid.2x2")
                    .appFont(.custom(size: 12.5, bold: true))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("主页展示 \(draft.enabledWidgetCount) 个组件")
                    .appFont(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                widgetTogglePill(title: "个人商品", icon: "bag", isOn: $draft.widgetShop)
                widgetTogglePill(title: "群聊入口", icon: "bubble.left.and.bubble.right", isOn: $draft.widgetGroupChat)
                widgetTogglePill(title: "公开收藏夹", icon: "star", isOn: $draft.widgetCollections)
            }
        }
        .padding(14)
        .bentoTile()
    }

    private func widgetTogglePill(title: String, icon: String, isOn: Binding<Bool>) -> some View {
        let accent = Color(nsColor: .controlAccentColor)
        return Button {
            withAnimation(.snappy(duration: 0.18)) {
                isOn.wrappedValue.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .appFont(.custom(size: 12.5, bold: isOn.wrappedValue))
                Spacer(minLength: 0)
                Image(systemName: isOn.wrappedValue ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
            }
            .foregroundStyle(isOn.wrappedValue ? .white : .primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .liquidGlass(
                RoundedRectangle(cornerRadius: 12, style: .continuous),
                tint: isOn.wrappedValue ? accent : nil,
                interactive: true
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Live Preview Mode

    private var previewCard: some View {
        let hasBgImage = (draft.backgroundLocalPath.flatMap { NSImage(contentsOfFile: $0) } != nil) || (remoteBackgroundURL != nil)
        return VStack(alignment: .leading, spacing: 16) {
            Text("个人主页资料预览")
                .appFont(.caption)
                .foregroundStyle(.secondary)

            ZStack(alignment: .bottomLeading) {
                if let path = draft.backgroundLocalPath, let nsImage = NSImage(contentsOfFile: path) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 180)
                        .clipped()
                        .overlay(
                            LinearGradient(
                                colors: [.clear, .black.opacity(0.65)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                } else if let remoteBackgroundURL {
                    CachedAsyncImage(url: remoteBackgroundURL, maxPixelSize: 960, contentMode: .fill) {
                        Color.primary.opacity(0.08)
                    }
                    .frame(height: 180)
                    .clipped()
                    .overlay(
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.65)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                } else {
                    LinearGradient(
                        colors: [
                            Color(nsColor: .controlAccentColor).opacity(0.28),
                            Color.primary.opacity(0.08),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(height: 180)
                }

                HStack(alignment: .bottom, spacing: 16) {
                    avatarPreview(size: 74)
                        .overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 2))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(draft.nickname.isEmpty ? "未设置昵称" : draft.nickname)
                            .appFont(.custom(size: 18, bold: true))
                            .foregroundStyle(hasBgImage ? .white : .primary)

                        let sub = [
                            draft.redID.isEmpty ? nil : "小红书号：\(draft.redID)",
                            draft.region.isEmpty ? nil : draft.region,
                            draft.gender == .secret ? nil : draft.gender.rawValue,
                            draft.education.isEmpty ? nil : draft.education,
                        ].compactMap { $0 }
                        if !sub.isEmpty {
                            Text(sub.joined(separator: " · "))
                                .appFont(.caption)
                                .foregroundStyle(hasBgImage ? .white.opacity(0.85) : .secondary)
                        }
                    }
                }
                .padding(18)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            if !draft.bio.isEmpty {
                Text(draft.bio)
                    .appFont(.callout)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .bentoTile()
            }

            HStack(spacing: 8) {
                if !draft.occupation.isEmpty {
                    tagChip(icon: "briefcase", text: draft.occupation)
                }
                if !draft.education.isEmpty {
                    tagChip(icon: "graduationcap", text: draft.education)
                }
                if draft.enabledWidgetCount > 0 {
                    tagChip(icon: "square.grid.2x2", text: "已展示 \(draft.enabledWidgetCount) 个主页组件")
                }
            }
        }
    }

    private func tagChip(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption2)
            Text(text)
                .appFont(.caption)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .liquidGlass(Capsule())
    }

    // MARK: - Helpers

    private func controlRow<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .appFont(.callout)
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .leading)
            content()
        }
    }

    @ViewBuilder
    private func avatarPreview(size: CGFloat) -> some View {
        if let path = draft.avatarLocalPath, let nsImage = NSImage(contentsOfFile: path) {
            Image(nsImage: nsImage)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
        } else {
            AvatarView(
                author: Author(id: userID, nickname: draft.nickname, avatarURL: remoteAvatarURL),
                size: size
            )
        }
    }

    private func pickLocalImage(onSelect: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            onSelect(url.path)
        }
    }
}

private extension View {
    func bentoTile() -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.primary.opacity(0.035))
            )
            .liquidGlass(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
