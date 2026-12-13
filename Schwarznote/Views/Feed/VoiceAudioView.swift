//
//  VoiceAudioView.swift
//  Schwarznote
//
//  Native AVPlayer-backed voice playback for Xiaohongshu voice comments (`audio_info`),
//  voice notes, and private message voice bubbles (`contentType == 9 / 27`).
//  Displays official server-provided `asr_text` directly without local ASR.
//

import AVFoundation
import Observation
import SwiftUI

// MARK: - Single-Active Voice Audio Player

@MainActor
@Observable
final class VoiceAudioPlayer {
    static let shared = VoiceAudioPlayer()

    private(set) var playingID: String?
    private(set) var errorID: String?
    private(set) var errorMessage: String?

    private var player: AVPlayer?
    private var endObserver: NSObjectProtocol?
    private var failObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?

    private init() {}

    func isPlaying(_ id: String) -> Bool {
        playingID == id
    }

    func toggle(id: String, url: URL) {
        if playingID == id {
            stop()
            return
        }
        play(id: id, url: url)
    }

    func play(id: String, url: URL) {
        stop()
        errorID = nil
        errorMessage = nil

        let headers: [String: String] = [
            "Referer": "https://www.xiaohongshu.com/",
            "User-Agent": WebPage.userAgent,
        ]
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.automaticallyWaitsToMinimizeStalling = true

        player = newPlayer
        playingID = id

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.playingID == id else { return }
                self.stop()
            }
        }

        failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.playingID == id else { return }
                self.stop()
                self.errorID = id
                self.errorMessage = "语音播放失败"
            }
        }

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            guard observedItem.status == .failed else { return }
            let message = observedItem.error?.localizedDescription ?? "语音加载失败"
            Task { @MainActor [weak self] in
                guard let self, self.playingID == id else { return }
                self.stop()
                self.errorID = id
                self.errorMessage = message
            }
        }

        newPlayer.play()
    }

    func stop() {
        player?.pause()
        player = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let failObserver {
            NotificationCenter.default.removeObserver(failObserver)
            self.failObserver = nil
        }
        statusObservation?.invalidate()
        statusObservation = nil
        playingID = nil
    }
}

// MARK: - Formatting Helpers (matches Xiaohongshu Web AudioBubble / MsgBubbleVoice)

enum VoiceDurationFormatter {
    static func label(durationMs: Int) -> String {
        guard durationMs > 0 else { return "1\"" }
        let sec = max(1, Int(ceil(Double(durationMs) / 1000.0)))
        if sec <= 60 {
            return "\(sec)\""
        }
        let minutes = sec / 60
        let remainder = sec % 60
        if sec >= 300 || remainder == 0 {
            return "\(minutes)'"
        }
        return "\(minutes)'\(remainder)\""
    }

    static func bubbleWidth(durationMs: Int) -> CGFloat {
        guard durationMs > 3000 else { return 84 }
        if durationMs <= 10_000 {
            return CGFloat(84 + ((durationMs - 3000) / 1000) * 8)
        } else if durationMs <= 60_000 {
            return CGFloat(140 + ((durationMs - 10_000) / 1000))
        } else if durationMs <= 90_000 {
            return 192
        } else if durationMs <= 120_000 {
            return 202
        }
        return 224
    }
}

// MARK: - Comment & Note Voice Audio View (with Official Server `asr_text`)

struct CommentAudioView: View {
    let id: String
    let audio: CommentAudioInfo

    @State private var player = VoiceAudioPlayer.shared
    @State private var isExpanded = false

    private var isPlaying: Bool { player.isPlaying(id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let url = audio.url {
                Button {
                    player.toggle(id: id, url: url)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isPlaying ? "waveform" : "speaker.wave.2.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isPlaying ? Color.accentColor : Color.primary)
                            .symbolEffect(.variableColor.iterative, isActive: isPlaying)
                            .frame(width: 18)

                        Text(VoiceDurationFormatter.label(durationMs: audio.durationMs))
                            .appFont(.captionBold)
                            .foregroundStyle(isPlaying ? Color.accentColor : Color.primary)
                            .monospacedDigit()

                        Spacer(minLength: 0)

                        if isPlaying {
                            Image(systemName: "stop.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.accentColor.opacity(0.85))
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(width: VoiceDurationFormatter.bubbleWidth(durationMs: audio.durationMs), height: 34)
                    .contentShape(Capsule())
                    .liquidGlass(
                        Capsule(),
                        tint: isPlaying ? Color.accentColor.opacity(0.18) : nil,
                        interactive: true
                    )
                }
                .buttonStyle(.plain)
                .help(isPlaying ? "停止播放" : "播放语音")
            }

            if player.errorID == id, let err = player.errorMessage {
                Text(err)
                    .appFont(.caption2)
                    .foregroundStyle(.orange)
            }

            if let asrText = audio.asrText, !asrText.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(asrText)
                        .appFont(.callout)
                        .foregroundStyle(.primary.opacity(0.92))
                        .lineLimit(isExpanded ? nil : 5)
                        .textSelection(.enabled)

                    HStack(spacing: 8) {
                        if let tag = audio.tagText, !tag.isEmpty {
                            Text(tag)
                                .appFont(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("语音转文字")
                                .appFont(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        if asrText.count > 95 {
                            Button(isExpanded ? "收起" : "展开") {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    isExpanded.toggle()
                                }
                            }
                            .buttonStyle(.plain)
                            .appFont(.caption2)
                            .foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
            } else if let tag = audio.tagText, !tag.isEmpty {
                Text(tag)
                    .appFont(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Private Message Voice Bubble View

struct ChatVoiceBubbleView: View {
    let id: String
    let url: URL?
    let durationMs: Int
    let asrText: String?
    let isMine: Bool

    @State private var player = VoiceAudioPlayer.shared

    private var isPlaying: Bool { player.isPlaying(id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if isMine {
                    Spacer(minLength: 0)
                    Text(VoiceDurationFormatter.label(durationMs: durationMs))
                        .appFont(.calloutMedium)
                        .monospacedDigit()
                    Image(systemName: isPlaying ? "waveform" : "speaker.wave.2.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .symbolEffect(.variableColor.iterative, isActive: isPlaying)
                        .frame(width: 18)
                } else {
                    Image(systemName: isPlaying ? "waveform" : "speaker.wave.2.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .symbolEffect(.variableColor.iterative, isActive: isPlaying)
                        .frame(width: 18)
                    Text(VoiceDurationFormatter.label(durationMs: durationMs))
                        .appFont(.calloutMedium)
                        .monospacedDigit()
                    Spacer(minLength: 0)
                }
            }
            .frame(width: VoiceDurationFormatter.bubbleWidth(durationMs: durationMs))

            if player.errorID == id, let err = player.errorMessage {
                Text(err)
                    .appFont(.caption2)
                    .opacity(0.8)
            }

            if let asrText, !asrText.isEmpty {
                Divider()
                    .opacity(isMine ? 0.3 : 0.5)
                Text(asrText)
                    .appFont(.callout)
                    .multilineTextAlignment(.leading)
                    .textSelection(.enabled)
            }
        }
    }
}
