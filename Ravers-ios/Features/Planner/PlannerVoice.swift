//
//  PlannerVoice.swift
//  The phone's own speech recogniser and voice for the planner (Android PlannerVoice.kt).
//

import AVFoundation
import Speech
import SwiftUI

/// How Rave Bunny sounds until its own voice (`BunnyModel`) is on the phone: the phone's own English voice, raised and a little quick, so it is small and lively and
/// every word is still clear. The same idea as `BunnyVoice` on Android.
enum BunnyVoice {
    static let pitch: Float = 1.5
    static let rate: Float = AVSpeechUtteranceDefaultSpeechRate * 1.04

    /// A brighter voice carries the raised pitch best: Indian English first, then US English, best quality first.
    static let voice: AVSpeechSynthesisVoice? = {
        let all = AVSpeechSynthesisVoice.speechVoices().filter { $0.gender == .female && !$0.voiceTraits.contains(.isNoveltyVoice) }
        for language in ["en-IN", "en-US"] {
            if let best = all.filter({ $0.language == language }).max(by: { $0.quality.rawValue < $1.quality.rawValue }) { return best }
        }
        return AVSpeechSynthesisVoice(language: "en-IN") ?? AVSpeechSynthesisVoice(language: "en-US")
    }()

    static func utterance(_ text: String) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string: text)
        u.voice = voice
        u.pitchMultiplier = pitch
        u.rate = rate
        return u
    }
}

@MainActor
@Observable
final class PlannerVoice: NSObject {
    private(set) var listening = false
    /// How loud the voice is, 0..1.
    private(set) var level: Float = 0
    /// True while an answer is being read out loud.
    private(set) var speaking = false
    /// Words heard so far.
    private(set) var heard = ""
    private(set) var error: String?

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var silence: Task<Void, Never>?
    @ObservationIgnored private var onDone: ((String) -> Void)?
    @ObservationIgnored private lazy var synth: AVSpeechSynthesizer = {
        let s = AVSpeechSynthesizer(); s.delegate = self; return s
    }()

    @ObservationIgnored private var talk: Task<Void, Never>?
    @ObservationIgnored private var rest: Task<Void, Never>?
    @ObservationIgnored private var opening: Task<BunnyModel, Error>?
    @ObservationIgnored private var output: AVAudioEngine?
    @ObservationIgnored private var player: AVAudioPlayerNode?
    /// Set when the downloaded voice does not run on this phone, so it is not tried again.
    @ObservationIgnored private var broken = false

    func clearError() { error = nil }

    /// Asks for the microphone and speech once, then listens. `onDone` gets the words when the speaker stops.
    func listen(onDone: @escaping (String) -> Void) {
        hush()
        error = nil
        heard = ""
        BunnyVoiceFile.fetch()
        // Opening the voice takes a moment, so it starts while the person is still talking.
        if !broken, BunnyVoiceFile.ready != nil { Task { _ = try? await open() } }
        Task {
            let speechOK = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
                SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
            }
            let micOK = await AVAudioApplication.requestRecordPermission()
            guard speechOK, micOK else { error = "The microphone is off for RAVERS. You can still type."; return }
            start(onDone)
        }
    }

    private func start(_ onDone: @escaping (String) -> Void) {
        guard let recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-IN")),
              recognizer.isAvailable else {
            error = "This phone has no speech input. You can still type."
            return
        }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            self.error = "Didn't catch that. Try again."
            return
        }
        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { error = "This phone has no speech input. You can still type."; return }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            request.append(buffer)
            let rms = Self.rms(buffer)
            Task { @MainActor in self?.level = (self?.level ?? 0) * 0.6 + min(max(rms * 12, 0), 1) * 0.4 }
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            self.error = "Didn't catch that. Try again."
            return
        }
        self.engine = engine
        self.request = request
        self.onDone = onDone
        listening = true
        armSilence(seconds: 6)
        task = recognizer.recognitionTask(with: request) { [weak self] result, err in
            let text = result?.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
            let final = result?.isFinal ?? false
            Task { @MainActor in
                guard let self, self.listening else { return }
                if let text, !text.isEmpty {
                    self.heard = text
                    // The speaker has stopped once nothing new arrives for a moment.
                    self.armSilence(seconds: 1.4)
                }
                if final { self.finishListening(send: true) }
                else if err != nil { self.finishListening(send: !self.heard.isEmpty) }
            }
        }
    }

    private func armSilence(seconds: Double) {
        silence?.cancel()
        silence = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.finishListening(send: true)
        }
    }

    nonisolated private static func rms(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let ch = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += ch[i] * ch[i] }
        return sqrt(sum / Float(buffer.frameLength))
    }

    private func stopAudio() {
        silence?.cancel(); silence = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        request?.endAudio()
        task?.cancel()
        engine = nil; request = nil; task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        listening = false
        level = 0
    }

    private func finishListening(send: Bool) {
        guard listening else { return }
        let text = heard
        let done = onDone
        onDone = nil
        stopAudio()
        guard send else { return }
        if text.isEmpty { error = "Didn't catch that. Try again." } else { done?(String(text.prefix(plannerMessageMax))) }
    }

    /// Stops without sending anything.
    func cancel() {
        onDone = nil
        stopAudio()
        heard = ""
    }

    /// Reads `text` out loud, in Rave Bunny's own voice once it is on the phone.
    func speak(_ text: String) {
        hush()
        guard !broken, BunnyVoiceFile.ready != nil else { return speakWithPhone(text) }
        talk = Task {
            do {
                if try await !speakWithOwnVoice(text) { speakWithPhone(text) }
            } catch {
                guard !Task.isCancelled else { return }
                broken = true
                stopOwnVoice()
                speakWithPhone(text)
            }
        }
    }

    private func open() async throws -> BunnyModel {
        guard let file = BunnyVoiceFile.ready else { throw BunnyModel.Unusable() }
        let task = opening ?? Task.detached(priority: .userInitiated) { try BunnyModel(file: file) }
        opening = task
        closeWhenIdle()
        return try await task.value
    }

    /// The open voice holds a lot of memory, so it goes away a minute after it was last used.
    private func closeWhenIdle() {
        rest?.cancel()
        rest = Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled, let self else { return }
            if player == nil { opening = nil } else { closeWhenIdle() }
        }
    }

    /// False when `text` has nothing this voice can read.
    private func speakWithOwnVoice(_ text: String) async throws -> Bool {
        let voice = try await open()
        let sentences = await Task.detached { BunnyWords.sentences(voice.words.sounds(text)) }.value
        try Task.checkCancellation()
        guard !sentences.isEmpty else { return false }
        let first = try await voice.make(sentences[0])
        try Task.checkCancellation()

        activateForSpeech()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(BunnyModel.rate), channels: 1) else { throw BunnyModel.Unusable() }
        let engine = AVAudioEngine(), node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try engine.start()
        output = engine
        player = node
        node.play()
        speaking = true
        // Each sentence is queued while the one before it is playing.
        var playing = queue(first, on: node, format)
        for s in sentences.dropFirst() {
            let sound = try await voice.make(s)
            try Task.checkCancellation()
            playing = queue(sound, on: node, format) ?? playing
        }
        if let playing { for await _ in playing {} }
        try Task.checkCancellation()
        stopOwnVoice()
        closeWhenIdle()
        return true
    }

    /// Plays `sound` after what is already queued. The stream ends once it has been heard, or was stopped.
    private func queue(_ sound: [Float], on node: AVAudioPlayerNode, _ format: AVAudioFormat) -> AsyncStream<Void>? {
        guard !sound.isEmpty, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sound.count)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(sound.count)
        sound.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: sound.count) }
        let (done, end) = AsyncStream<Void>.makeStream()
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { @Sendable _ in end.finish() }
        return done
    }

    private func stopOwnVoice() {
        player?.stop()
        output?.stop()
        player = nil
        output = nil
        speaking = false
    }

    private func activateForSpeech() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func speakWithPhone(_ text: String) {
        activateForSpeech()
        synth.stopSpeaking(at: .immediate)
        synth.speak(BunnyVoice.utterance(text))
    }

    func hush() {
        talk?.cancel()
        talk = nil
        if player != nil { stopOwnVoice() }
        if speaking || synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        speaking = false
    }
}

extension PlannerVoice: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speaking = true }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speaking = false }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speaking = false }
    }
}
