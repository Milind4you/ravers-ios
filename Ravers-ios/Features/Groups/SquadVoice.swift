//
//  SquadVoice.swift
//  Recording and playing voice notes in group chats. Same settings as Android VoiceRecorder (GroupMedia.kt):
//  AAC, one channel, 16 kHz, small enough for Bluetooth.
//

import AVFoundation
import Observation

@MainActor
@Observable
final class SquadRecorder {
    static let maxMs = 60_000
    private static let minMs = 500
    nonisolated static let settings: [String: any Sendable] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 16_000,
    ]

    private(set) var isOpen = false
    private(set) var ms = 0
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var recorded: (data: Data, ms: Int)?
    @ObservationIgnored private var clock: Task<Void, Never>?
    private let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice_note.m4a")

    /// Nil when recording started, otherwise what to tell the user.
    func start() async -> String? {
        guard await AVAudioApplication.requestRecordPermission() else { return SquadCopy.mic }
        cancel()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try AVAudioSession.sharedInstance().setActive(true)
            let r = try AVAudioRecorder(url: url, settings: Self.settings)
            guard r.record() else { throw CocoaError(.fileWriteUnknown) }
            recorder = r
        } catch {
            close()
            return SquadCopy.micBusy
        }
        isOpen = true
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, let r = self.recorder else { return }
                // A phone call or another app stopped it.
                if !r.isRecording { return self.hold() }
                self.ms = min(Int(r.currentTime * 1000), Self.maxMs)
                if self.ms >= Self.maxMs { return self.hold() }
            }
        }
        return nil
    }

    /// The minute is up, or the app left the screen: what was said is kept until Send or Cancel.
    func hold() {
        guard let r = recorder else { return }
        if r.isRecording { ms = min(Int(r.currentTime * 1000), Self.maxMs) }
        r.stop()
        if ms >= Self.minMs, let data = try? Data(contentsOf: url), !data.isEmpty { recorded = (data, ms) }
        close()
    }

    /// What was recorded, or nil when it was too short.
    func finish() -> (data: Data, ms: Int)? {
        hold()
        defer { cancel() }
        return recorded
    }

    func cancel() {
        recorder?.stop()
        close()
        recorded = nil
        ms = 0
        isOpen = false
    }

    private func close() {
        clock?.cancel()
        if recorder != nil { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        recorder = nil
        try? FileManager.default.removeItem(at: url)
    }

    /// "0:07"
    nonisolated static func text(_ ms: Int) -> String { String(format: "%d:%02d", ms / 60_000, ms / 1000 % 60) }
}

/// Plays one voice note at a time for a chat.
@MainActor
@Observable
final class SquadPlayer: NSObject, AVAudioPlayerDelegate {
    /// The message playing now.
    private(set) var playing: String?
    @ObservationIgnored private var player: AVAudioPlayer?

    var progress: Double { player.map { $0.currentTime / max(0.1, $0.duration) } ?? 0 }

    /// False when the sound can't be played.
    func play(_ id: String, _ data: Data) -> Bool {
        stop()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
            let p = try AVAudioPlayer(data: data, fileTypeHint: AVFileType.m4a.rawValue)
            p.delegate = self
            guard p.play() else { return false }
            player = p
            playing = id
            return true
        } catch { return false }
    }

    func stop() {
        guard player != nil else { return }
        player?.stop()
        player = nil
        playing = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { Task { @MainActor in self.stop() } }
}
