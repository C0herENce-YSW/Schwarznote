//
//  SettingsView.swift
//  Schwarznote
//

import SwiftUI

/// Native macOS Settings page: note layout customization and keyboard shortcuts.
struct SettingsView: View {
    @Environment(ShortcutCenter.self) private var shortcuts
    @Environment(NoteLayoutSettings.self) private var layout
    @State private var showingNoteLayout = false

    var body: some View {
        SecondaryPageContainer(isShowingDetail: showingNoteLayout) {
            Form {
                Section("外观与排版") {
                    Button {
                        showingNoteLayout = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: layout.mode.systemImage)
                                .font(.title3)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 28)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("笔记页排版")
                                    .foregroundStyle(.primary)
                                Text(layout.summaryText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Section {
                    ForEach(ShortcutAction.allCases) { action in
                        shortcutRow(for: action)
                    }
                } header: {
                    HStack {
                        Text("快捷键")
                        Spacer()
                        Button("恢复默认") {
                            shortcuts.recording = nil
                            shortcuts.resetToDefaults()
                        }
                        .buttonStyle(.link)
                        .font(.callout)
                    }
                } footer: {
                    Text("在笔记详情、分享查看器或列表页生效；在输入框打字时不会触发单键快捷键。方向键、回车、Esc 和 Tab 需配合修饰键使用。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } detail: {
            NoteLayoutSettingsView {
                showingNoteLayout = false
            }
        }
        .sheet(item: Binding(get: { shortcuts.recording }, set: { shortcuts.recording = $0 })) { action in
            KeyRecordingPrompt(action: action) { shortcuts.recording = nil }
        }
    }

    private func shortcutRow(for action: ShortcutAction) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(action.title)
                Text(action.detail)
                    .font(.caption)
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
                    .font(.callout)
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
                .font(.title2.bold())

            Text("用于“\(action.title)”")
                .font(.body)
                .foregroundStyle(.secondary)

            Text("支持单键或组合键（⌘ / ⌥ / ⌃ / ⇧），按 Esc 取消")
                .font(.caption)
                .foregroundStyle(.tertiary)

            Button("取消", action: cancel)
                .liquidGlassButton()
                .padding(.top, 6)
        }
        .padding(32)
        .frame(width: 380)
    }
}
