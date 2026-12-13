//
//  PublishView.swift
//  Schwarznote
//
//  100% native Publish workspace driven by the sidebar's collapsible "发布" menu:
//  - 上传图文 (multi-photo composer with drag-and-drop & Finder picker)
//  - 上传视频 (video composer with native AVPlayer preview)
//  - 草稿箱 (local persistent drafts)
//  - 笔记管理 (user's posted notes via native API, opening in NoteDetailView secondary page)
//

import AppKit
import AVKit
import SwiftUI
import UniformTypeIdentifiers

struct PublishView: View {
    @Environment(AuthModel.self) private var auth
    @Environment(AppNavigation.self) private var navigation
    @State private var draftStore = DraftStore()

    var body: some View {
        VStack(spacing: 0) {
            publishTitleBar
            Divider()

            Group {
                switch navigation.publishSection {
                case .imageText:
                    NativeNoteComposer(kind: .imageText, draftStore: draftStore)
                        .id("composer-image")
                case .video:
                    NativeNoteComposer(kind: .video, draftStore: draftStore)
                        .id("composer-video")
                case .drafts:
                    DraftsListView(draftStore: draftStore)
                case .manage:
                    MyNotesManageView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var publishTitleBar: some View {
        let accent = Color(nsColor: .controlAccentColor)
        return HStack(spacing: 0) {
            Spacer(minLength: 0)

            GlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(PublishSection.allCases) { section in
                        let isSelected = navigation.publishSection == section
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                navigation.publishSection = section
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(section.rawValue)
                                    .appFont(.custom(size: 13, bold: isSelected))
                                if section == .drafts && !draftStore.drafts.isEmpty {
                                    Text("\(draftStore.drafts.count)")
                                        .appFont(.custom(size: 10.5, bold: true))
                                        .monospacedDigit()
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(
                                            Capsule().fill(isSelected ? Color.white.opacity(0.25) : Color.primary.opacity(0.1))
                                        )
                                }
                            }
                            .foregroundStyle(isSelected ? .white : .primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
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

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 70)
        .padding(.bottom, 10)
    }
}

// MARK: - Native Composer (上传图文 / 上传视频)

private struct NativeNoteComposer: View {
    let kind: PublishDraft.Kind
    let draftStore: DraftStore

    @Environment(AuthModel.self) private var auth
    @Environment(AppNavigation.self) private var navigation
    @State private var editingDraftID: UUID?
    @State private var selectedURLs: [URL] = []
    @State private var title = ""
    @State private var bodyText = ""
    @State private var topicInput = ""
    @State private var topics: [String] = []
    @State private var visibility = PublishVisibility.publicAll
    @State private var isDropTargeted = false
    @State private var isPublishing = false
    @State private var progressMessage: String?
    @State private var statusBanner: (text: String, isError: Bool)?
    @State private var videoPlayer: AVPlayer?

    private var canPublish: Bool {
        !selectedURLs.isEmpty && !isPublishing
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                mediaSection
                contentSection
                optionsAndSubmitBar
            }
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
            .padding(24)
        }
        .onAppear { applyPendingDraftIfNeeded() }
        .onChange(of: navigation.pendingDraftToEdit?.id) { _, _ in
            applyPendingDraftIfNeeded()
        }
        .onChange(of: selectedURLs) { _, urls in
            guard kind == .video else { return }
            videoPlayer?.pause()
            if let url = urls.first {
                videoPlayer = AVPlayer(url: url)
            } else {
                videoPlayer = nil
            }
        }
        .onDisappear {
            videoPlayer?.pause()
        }
    }

    // MARK: - Media Picker & Preview

    @ViewBuilder
    private var mediaSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(kind == .imageText ? "图片素材" : "视频素材")
                    .appFont(.headline)
                if kind == .imageText && !selectedURLs.isEmpty {
                    Text("\(selectedURLs.count) / 18")
                        .appFont(.caption).monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !selectedURLs.isEmpty {
                    Button(kind == .imageText ? "添加图片" : "更换视频") {
                        openFilePicker()
                    }
                    .liquidGlassButton()
                    .controlSize(.small)
                }
            }

            if selectedURLs.isEmpty {
                dropZone
            } else if kind == .imageText {
                imageStrip
            } else if let videoURL = selectedURLs.first {
                videoPreview(for: videoURL)
            }
        }
    }

    private var dropZone: some View {
        Button(action: openFilePicker) {
            VStack(spacing: 12) {
                Image(systemName: kind == .imageText ? "photo.badge.plus" : "film.stack")
                    .font(.system(size: 38))
                    .foregroundStyle(isDropTargeted ? Color.accentColor : .secondary)

                Text(kind == .imageText ? "点击选择图片，或将本地图片拖拽到这里" : "点击选择视频，或将本地视频拖拽到这里")
                    .appFont(.calloutMedium)
                    .foregroundStyle(.primary)

                Text(kind == .imageText ? "支持 JPG / PNG / HEIC / WebP，最多 18 张" : "支持 MP4 / MOV / M4V 格式视频文件")
                    .appFont(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 200)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .liquidGlass(
                RoundedRectangle(cornerRadius: 18, style: .continuous),
                tint: isDropTargeted ? Color.accentColor.opacity(0.22) : nil,
                interactive: true
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        isDropTargeted ? Color.accentColor : Color.primary.opacity(0.12),
                        style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])
                    )
            )
        }
        .buttonStyle(.plain)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
    }

    private var imageStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(Array(selectedURLs.enumerated()), id: \.element) { idx, url in
                    ZStack(alignment: .topTrailing) {
                        LocalImageThumbnail(url: url)
                            .frame(width: 124, height: 160)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(alignment: .topLeading) {
                                if idx == 0 {
                                    Text("封面")
                                        .appFont(.custom(size: 10.5, bold: true))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .liquidGlass(Capsule(), tint: Color.accentColor)
                                        .padding(8)
                                }
                            }
                            .overlay(alignment: .bottom) {
                                if selectedURLs.count > 1 {
                                    HStack(spacing: 6) {
                                        if idx > 0 {
                                            Button {
                                                withAnimation { selectedURLs.swapAt(idx, idx - 1) }
                                            } label: {
                                                Image(systemName: "chevron.left")
                                                    .font(.caption2.bold())
                                                    .foregroundStyle(.white)
                                                    .frame(width: 22, height: 22)
                                                    .liquidGlass(Circle(), interactive: true, clear: true)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        Spacer(minLength: 0)
                                        if idx < selectedURLs.count - 1 {
                                            Button {
                                                withAnimation { selectedURLs.swapAt(idx, idx + 1) }
                                            } label: {
                                                Image(systemName: "chevron.right")
                                                    .font(.caption2.bold())
                                                    .foregroundStyle(.white)
                                                    .frame(width: 22, height: 22)
                                                    .liquidGlass(Circle(), interactive: true, clear: true)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(6)
                                }
                            }

                        Button {
                            withAnimation { selectedURLs.remove(at: idx) }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .liquidGlass(Circle(), interactive: true, clear: true)
                        }
                        .buttonStyle(.plain)
                        .padding(6)
                    }
                }

                if selectedURLs.count < 18 {
                    Button(action: openFilePicker) {
                        VStack(spacing: 6) {
                            Image(systemName: "plus")
                                .font(.title2)
                            Text("添加")
                                .appFont(.caption)
                        }
                        .foregroundStyle(.secondary)
                        .frame(width: 100, height: 160)
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .liquidGlass(RoundedRectangle(cornerRadius: 14, style: .continuous), interactive: true)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
    }

    private func videoPreview(for url: URL) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                VideoPlayer(player: videoPlayer)
                    .frame(height: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                Button {
                    selectedURLs.removeAll()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .liquidGlass(Circle(), interactive: true, clear: true)
                }
                .buttonStyle(.plain)
                .padding(12)
            }

            HStack(spacing: 10) {
                Image(systemName: "film")
                    .foregroundStyle(.secondary)
                Text(url.lastPathComponent)
                    .appFont(.captionBold)
                    .lineLimit(1)
                if let size = fileSizeString(for: url) {
                    Text(size)
                        .appFont(.caption2).monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .liquidGlass(Capsule())
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
    }

    // MARK: - Title, Body, Topics

    private var contentSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("填写标题会有更多赞哦…", text: $title)
                .textFieldStyle(.plain)
                .appFont(.title3Bold)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .liquidGlass(RoundedRectangle(cornerRadius: 12, style: .continuous), interactive: true)

            ZStack(alignment: .topLeading) {
                if bodyText.isEmpty {
                    Text("填写正文内容，记录此刻的想法…")
                        .appFont(.body)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $bodyText)
                    .appFont(.body)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(minHeight: 150)
            }
            .liquidGlass(RoundedRectangle(cornerRadius: 14, style: .continuous), interactive: true)

            // Topics bar
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Text("#")
                            .appFont(.calloutMedium)
                            .foregroundStyle(Color.accentColor)
                        TextField("添加话题，回车确认", text: $topicInput)
                            .textFieldStyle(.plain)
                            .onSubmit(addTopic)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .liquidGlass(Capsule(), interactive: true)

                    Button("添加话题", action: addTopic)
                        .liquidGlassButton()
                        .controlSize(.small)
                        .disabled(topicInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if !topics.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        GlassContainer(spacing: 8) {
                            HStack(spacing: 8) {
                                ForEach(topics, id: \.self) { tag in
                                    HStack(spacing: 5) {
                                        Text("#\(tag)")
                                            .appFont(.captionBold)
                                            .foregroundStyle(Color.accentColor)
                                        Button {
                                            withAnimation { topics.removeAll { $0 == tag } }
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .liquidGlass(Capsule(), tint: Color.accentColor.opacity(0.14), interactive: true)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
    }

    // MARK: - Visibility & Submit Bar

    private var optionsAndSubmitBar: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text("可见范围")
                    .appFont(.callout)
                    .foregroundStyle(.secondary)

                GlassContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(PublishVisibility.allCases) { option in
                            let selected = visibility == option
                            Button {
                                visibility = option
                            } label: {
                                Text(option.rawValue)
                                    .font(.caption.weight(selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? .white : .primary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .contentShape(Capsule())
                                    .liquidGlass(
                                        Capsule(),
                                        tint: selected ? Color.accentColor : nil,
                                        interactive: true
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Spacer()
            }

            if let progressMessage {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(progressMessage)
                        .appFont(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .liquidGlass(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if let statusBanner {
                HStack(spacing: 8) {
                    Image(systemName: statusBanner.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(statusBanner.isError ? .orange : .green)
                    Text(statusBanner.text)
                        .appFont(.callout)
                        .foregroundStyle(statusBanner.isError ? .orange : .primary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .liquidGlass(
                    RoundedRectangle(cornerRadius: 12, style: .continuous),
                    tint: (statusBanner.isError ? Color.orange : Color.green).opacity(0.16)
                )
            }

            GlassContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button("保存草稿") {
                        saveDraft()
                    }
                    .liquidGlassButton()
                    .disabled(selectedURLs.isEmpty && title.isEmpty && bodyText.isEmpty)

                    Button("清空") {
                        clearForm()
                    }
                    .liquidGlassButton()
                    .disabled(selectedURLs.isEmpty && title.isEmpty && bodyText.isEmpty && topics.isEmpty)

                    Spacer()

                    Button {
                        Task { await publishNow() }
                    } label: {
                        HStack(spacing: 6) {
                            if isPublishing {
                                ProgressView().controlSize(.small)
                                Text("发布中…")
                            } else {
                                Image(systemName: "paperplane.fill")
                                Text("立即发布")
                            }
                        }
                        .padding(.horizontal, 10)
                    }
                    .liquidGlassButton(prominent: true)
                    .disabled(!canPublish)
                }
            }
        }
    }

    // MARK: - Actions

    private func openFilePicker() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = (kind == .imageText)
        panel.allowedContentTypes = kind == .imageText
            ? [.jpeg, .png, .heic, .webP, .gif]
            : [.mpeg4Movie, .quickTimeMovie, .movie]
        panel.begin { response in
            guard response == .OK else { return }
            MainActor.assumeIsolated {
                appendURLs(panel.urls)
            }
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            accepted = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data,
                      let url = URL(dataRepresentation: data, relativeTo: nil)
                else { return }
                Task { @MainActor in
                    appendURLs([url])
                }
            }
        }
        return accepted
    }

    private func appendURLs(_ urls: [URL]) {
        let valid = urls.filter { url in
            guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
            return kind == .imageText ? type.conforms(to: .image) : type.conforms(to: .movie)
        }
        guard !valid.isEmpty else { return }
        if kind == .imageText {
            for url in valid where !selectedURLs.contains(url) && selectedURLs.count < 18 {
                selectedURLs.append(url)
            }
        } else {
            selectedURLs = [valid[0]]
        }
        statusBanner = nil
    }

    private func addTopic() {
        let cleaned = topicInput
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard !cleaned.isEmpty else { return }
        if !topics.contains(cleaned) {
            withAnimation { topics.append(cleaned) }
        }
        topicInput = ""
    }

    private func saveDraft() {
        let draft = PublishDraft(
            id: editingDraftID ?? UUID(),
            kind: kind,
            title: title,
            body: bodyText,
            topics: topics,
            filePaths: selectedURLs.map(\.path),
            coverPath: selectedURLs.first?.path,
            visibility: visibility
        )
        editingDraftID = draft.id
        draftStore.save(draft)
        withAnimation {
            statusBanner = ("已保存到草稿箱", false)
        }
    }

    private func clearForm() {
        editingDraftID = nil
        selectedURLs.removeAll()
        title = ""
        bodyText = ""
        topicInput = ""
        topics.removeAll()
        visibility = .publicAll
        statusBanner = nil
    }

    private func applyPendingDraftIfNeeded() {
        guard let draft = navigation.pendingDraftToEdit, draft.kind == kind else { return }
        navigation.pendingDraftToEdit = nil
        editingDraftID = draft.id
        title = draft.title
        bodyText = draft.body
        topics = draft.topics
        visibility = draft.visibility
        selectedURLs = draft.filePaths
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        statusBanner = nil
    }

    private func publishNow() async {
        guard auth.isLoggedIn else {
            statusBanner = ("请先在“我”页面登录小红书账号后再发布", true)
            return
        }
        isPublishing = true
        statusBanner = nil
        progressMessage = "准备发布…"
        defer {
            isPublishing = false
            progressMessage = nil
        }

        let payload = PublishPayload(
            kind: kind,
            title: title,
            body: bodyText,
            topics: topics,
            fileURLs: selectedURLs,
            visibility: visibility
        )

        do {
            try await WebNotePublisher.shared.publish(payload, region: auth.region) { status in
                progressMessage = status
            }
            if let editingDraftID, let draft = draftStore.drafts.first(where: { $0.id == editingDraftID }) {
                draftStore.delete(draft)
            }
            clearForm()
            statusBanner = ("笔记发布成功！可在“笔记管理”中查看", false)
        } catch {
            statusBanner = (error.localizedDescription, true)
        }
    }

    private func fileSizeString(for url: URL) -> String? {
        guard let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

private struct LocalImageThumbnail: View {
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.secondary.opacity(0.15)
                    .overlay { ProgressView().controlSize(.small) }
            }
        }
        .task(id: url) {
            image = NSImage(contentsOf: url)
        }
    }
}

// MARK: - Drafts List (草稿箱)

private struct DraftsListView: View {
    let draftStore: DraftStore
    @Environment(AppNavigation.self) private var navigation

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if draftStore.drafts.isEmpty {
                    ContentUnavailableView(
                        "草稿箱为空",
                        systemImage: "doc.text",
                        description: Text("在“上传图文”或“上传视频”中点击保存草稿，即可在这里继续编辑")
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 80)
                } else {
                    ForEach(draftStore.drafts) { draft in
                        HStack(spacing: 14) {
                            if let path = draft.coverPath,
                               draft.kind == .imageText,
                               FileManager.default.fileExists(atPath: path) {
                                LocalImageThumbnail(url: URL(fileURLWithPath: path))
                                    .frame(width: 64, height: 64)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            } else {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.accentColor.opacity(0.15))
                                    .frame(width: 64, height: 64)
                                    .overlay {
                                        Image(systemName: draft.kind == .video ? "film" : "photo")
                                            .font(.title3)
                                            .foregroundStyle(Color.accentColor)
                                    }
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    Text(draft.kind.title)
                                        .appFont(.custom(size: 10.5, bold: true))
                                        .foregroundStyle(Color.accentColor)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .liquidGlass(Capsule(), tint: Color.accentColor.opacity(0.16))

                                    Text(draft.title.isEmpty ? "未命名草稿" : draft.title)
                                        .appFont(.calloutMedium)
                                        .lineLimit(1)
                                }

                                if !draft.body.isEmpty {
                                    Text(draft.body)
                                        .appFont(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                Text("更新于 \(draft.updatedAt.formatted(.relative(presentation: .named))) · \(draft.filePaths.count) 个素材")
                                    .appFont(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            GlassContainer(spacing: 8) {
                                HStack(spacing: 8) {
                                    Button("继续编辑") {
                                        navigation.pendingDraftToEdit = draft
                                        navigation.publishSection = draft.kind == .video ? .video : .imageText
                                    }
                                    .liquidGlassButton(prominent: true)
                                    .controlSize(.small)

                                    Button {
                                        withAnimation { draftStore.delete(draft) }
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .liquidGlassButton()
                                    .controlSize(.small)
                                    .help("删除草稿")
                                }
                            }
                        }
                        .padding(14)
                        .liquidGlass(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
            .padding(24)
        }
    }
}

// MARK: - Native Posted Notes Manager (笔记管理)

private struct MyNotesManageView: View {
    @Environment(AuthModel.self) private var auth
    @State private var notes = Pager<Note>()
    @State private var selectedNote: Note?
    @State private var actionError: String?
    @State private var refreshNonce = 0

    private let columns = [GridItem(.adaptive(minimum: 195, maximum: 260), spacing: 18)]

    var body: some View {
        if !auth.isLoggedIn {
            LoginRequiredView(feature: "笔记管理")
        } else {
            SecondaryPageContainer(item: selectedNote) {
                ScrollViewReader { scroll in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            Color.clear
                                .frame(height: 0)
                                .id(ScrollTop.id)

                            if notes.items.isEmpty, let error = notes.error {
                                ErrorView(message: error) { await reloadNotes() }
                            } else if notes.items.isEmpty, !notes.isLoading {
                                ContentUnavailableView(
                                    "还没有发布笔记",
                                    systemImage: "square.and.pencil",
                                    description: Text("在左侧“发布”中选择上传图文或上传视频开始创作")
                                )
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 64)
                            }

                            LazyVGrid(columns: columns, spacing: 20) {
                                ForEach(notes.items) { note in
                                    NoteCard(
                                        note: note,
                                        onOpen: { selectedNote = note },
                                        onToggleLike: { like(note) }
                                    )
                                    .task { await notes.loadMoreIfNeeded(current: note) }
                                }
                            }

                            if notes.isLoading {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 16)
                            }
                        }
                        .padding(20)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        GlassContainer(spacing: 10) {
                            VStack(spacing: 10) {
                                Button {
                                    withAnimation(.snappy(duration: 0.28)) {
                                        scroll.scrollTo(ScrollTop.id, anchor: .top)
                                    }
                                } label: {
                                    Image(systemName: "arrow.up.to.line")
                                        .font(.system(size: 15, weight: .semibold))
                                        .frame(width: 38, height: 38)
                                        .contentShape(Circle())
                                        .liquidGlass(Circle(), interactive: true)
                                }
                                .buttonStyle(.plain)
                                .help("返回顶部")

                                Button {
                                    refreshNonce += 1
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 15, weight: .semibold))
                                        .frame(width: 38, height: 38)
                                        .contentShape(Circle())
                                        .liquidGlass(Circle(), interactive: true)
                                }
                                .buttonStyle(.plain)
                                .help("刷新已发布笔记")
                            }
                        }
                        .padding(22)
                    }
                }
            } detail: { note in
                NoteDetailView(
                    note: note,
                    xsecSource: "pc_user",
                    onBack: { selectedNote = nil },
                    onLikeChange: { liked, likes in
                        notes.update(note.id) {
                            $0.liked = liked
                            $0.likes = likes
                        }
                    }
                )
            }
            .task(id: "\(auth.currentUser?.userId ?? "")-\(refreshNonce)") {
                await reloadNotes()
            }
            .alert("操作失败", isPresented: Binding(
                get: { actionError != nil },
                set: { if !$0 { actionError = nil } }
            )) {
                Button("好") {}
            } message: {
                Text(actionError ?? "")
            }
        }
    }

    private func reloadNotes() async {
        guard let userID = auth.currentUser?.userId, !userID.isEmpty else { return }
        let client = auth.client
        await notes.reset { cursor, _ in
            try await client.userNotes(id: userID, xsecToken: "", xsecSource: "pc_user", cursor: cursor)
        }
    }

    private func like(_ note: Note) {
        let client = auth.client
        Task {
            if let error = await notes.toggleLike(of: note, client: client) {
                actionError = error
            }
        }
    }
}
