//
//  PlannerVoice.swift
//  The phone's own speech recogniser and voice for the planner (Android PlannerVoice.kt).
//

import AVFoundation
import Speech
import SwiftUI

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

    func clearError() { error = nil }

    /// Asks for the microphone and speech once, then listens. `onDone` gets the words when the speaker stops.
    func listen(onDone: @escaping (String) -> Void) {
        hush()
        error = nil
        heard = ""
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

    /// Reads `text` out loud.
    func speak(_ text: String) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "en-IN") ?? AVSpeechSynthesisVoice(language: "en-US")
        synth.stopSpeaking(at: .immediate)
        synth.speak(u)
    }

    func hush() {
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
