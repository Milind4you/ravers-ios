//
//  BunnyModel.swift
//  Rave Bunny's own voice: the file it needs and the code that runs it (Android BunnyModel.kt).
//

import BunnySpeech
import CryptoKit
import Foundation

/// The voice file: 92 MB, fetched once over Wi-Fi the first time someone talks to Rave Bunny.
@MainActor
enum BunnyVoiceFile {
    // A fixed version of the Kokoro voice model (Apache 2.0), checked against its fingerprint before use.
    nonisolated static let url = URL(string: "https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/1939ad2a8e416c0acfeecc08a694d14ef25f2231/onnx/model_quantized.onnx")!
    nonisolated static let sha256 = "fbae9257e1e05ffc727e951ef9b9c98418e6d79f1c9b6b13bd59f5c9028a1478"
    nonisolated static let bytes = 92_361_116

    private static var job: Task<Void, Never>?

    nonisolated private static let file = URL.applicationSupportDirectory.appending(path: "bunny/voice-1.onnx")

    /// The finished file, or nil while there is none.
    static var ready: URL? {
        let size = try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int
        return size == bytes ? file : nil
    }

    /// Does nothing when the file is here or on its way. Never uses mobile data. A failed try starts over next time.
    static func fetch() {
        guard job == nil, ready == nil else { return }
        job = Task {
            defer { job = nil }
            let config = URLSessionConfiguration.ephemeral
            config.allowsExpensiveNetworkAccess = false
            config.allowsConstrainedNetworkAccess = false
            let session = URLSession(configuration: config)
            defer { session.finishTasksAndInvalidate() }
            guard let (temp, response) = try? await session.download(from: url) else { return }
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            await Task.detached { if ok { try? keep(temp, as: file, sha256: sha256) } else { try? FileManager.default.removeItem(at: temp) } }.value
        }
    }

    nonisolated struct NotTheVoice: Error {}

    /// Moves `temp` to `target`, and throws it away unless it has the expected fingerprint.
    nonisolated static func keep(_ temp: URL, as target: URL, sha256: String) throws {
        let fm = FileManager.default
        defer { try? fm.removeItem(at: temp) }
        let digest = SHA256.hash(data: try Data(contentsOf: temp, options: .mappedIfSafe))
        guard digest.map({ String(format: "%02x", $0) }).joined() == sha256 else { throw NotTheVoice() }
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: target)
        try fm.moveItem(at: temp, to: target)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var kept = target
        try kept.setResourceValues(values)
    }
}

/// Makes the Sweet voice from the downloaded file. An actor, so the slow work stays off the main thread.
actor BunnyModel {
    nonisolated let words: BunnyWords
    private let style: [Float]
    private let speech: Handle

    /// Closes the voice when the last user lets go of it.
    private nonisolated final class Handle: @unchecked Sendable {
        let pointer: OpaquePointer
        init(_ pointer: OpaquePointer) { self.pointer = pointer }
        deinit { bunny_speech_close(pointer) }
    }

    nonisolated struct Unusable: Error {}

    /// Slow: takes a moment to read the file.
    init(file: URL) throws {
        func resource(_ name: String) throws -> Data {
            guard let url = Bundle.main.url(forResource: name, withExtension: "bin") else { throw Unusable() }
            return try Data(contentsOf: url)
        }
        guard let words = BunnyWords(packed: try resource("bunny_words")) else { throw Unusable() }
        self.words = words
        style = try resource("bunny_style").withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        guard style.count == 510 * 256,
              let pointer = bunny_speech_open(file.path, Int32(min(max(ProcessInfo.processInfo.activeProcessorCount, 1), 4))) else { throw Unusable() }
        speech = Handle(pointer)
    }

    /// One sentence of sound, to be played at `rate`.
    func make(_ sounds: String) throws -> [Float] {
        let ids = BunnyWords.ids(sounds)
        let row = min(max(ids.count - 2, 0), 509) * 256
        var out: UnsafeMutablePointer<Float>?
        let count = Array(style[row..<(row + 256)]).withUnsafeBufferPointer { bunny_speech_make(speech.pointer, ids, ids.count, $0.baseAddress!, Self.speed, &out) }
        guard let out, count > 0 else { throw Unusable() }
        defer { bunny_speech_free_samples(out) }
        return Self.tidy(Array(UnsafeBufferPointer(start: out, count: count)))
    }

    /// Sweet is made slowly and played fast: three semitones up, which makes the speaker sound small.
    nonisolated static let rate = 28_541
    nonisolated static let speed: Float = 0.918

    /// Drops the silence around a sentence, evens out how loud it is and leaves a short breath after it.
    nonisolated static func tidy(_ sound: [Float]) -> [Float] {
        guard let first = sound.firstIndex(where: { abs($0) > 0.01 }), let last = sound.lastIndex(where: { abs($0) > 0.01 }) else { return [] }
        let from = max(first - rate / 50, 0), to = min(last + rate / 20, sound.count - 1)
        let gain = 0.8 / sound.reduce(0) { max($0, abs($1)) }
        return sound[from...to].map { $0 * gain } + [Float](repeating: 0, count: rate / 6)
    }
}
