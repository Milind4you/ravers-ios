//
//  BunnyVoiceTests.swift
//  Rave Bunny's own voice (Android BunnyVoiceTest.kt, with the same bunny_speech.tsv).
//

import Foundation
import Testing
@testable import Ravers_ios

@MainActor
struct BunnyVoiceTests {
    private final class Here {}

    private func words() throws -> BunnyWords {
        let url = try #require(Bundle.main.url(forResource: "bunny_words", withExtension: "bin"))
        return try #require(BunnyWords(packed: Data(contentsOf: url)))
    }

    @Test func readsRepliesTheSameWayOnBothPhones() throws {
        let words = try words()
        let url = try #require(Bundle(for: Here.self).url(forResource: "bunny_speech", withExtension: "tsv"))
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 12)
        for line in lines {
            let part = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            #expect(words.sounds(part[0]) == part[1])
        }
    }

    @Test func numbersAreSaidTheIndianWay() {
        #expect(BunnyWords.number(120_005) == "one lakh twenty thousand five")
        #expect(BunnyWords.number(20_000_000) == "two crore")
        #expect(BunnyWords.number(999) == "nine hundred ninety nine")
    }

    @Test func longRepliesAreSplitAndNothingIsLost() throws {
        let sounds = try words().sounds("Hi. " + String(repeating: "Basement is on in Pune on Wed, 23 Dec. ", count: 6) + String(repeating: "techno ", count: 120))
        let parts = BunnyWords.sentences(sounds)
        #expect(parts.count > 3)
        #expect(parts.allSatisfy { $0.count <= 300 && BunnyWords.ids($0).count <= 512 })
        #expect(parts.joined().replacingOccurrences(of: " ", with: "") == sounds.replacingOccurrences(of: " ", with: ""))
        #expect(BunnyWords.sentences("").isEmpty)
    }

    @Test func everySoundIsKnownToTheVoice() throws {
        let sounds = try words().sounds("Hi, I'm Rave Bunny. Which measure of joy, though?")
        #expect(BunnyWords.ids(sounds).count == sounds.count + 2)
    }

    @Test func onlyTheRealVoiceFileIsKept() throws {
        let sha = "e9c43c5dcf143fdc4173b5a9d62dfabcd704d436aad8b2034df993f44ee49e2b"
        let temp = URL.temporaryDirectory.appending(path: UUID().uuidString), target = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try Data("other".utf8).write(to: temp)
        #expect(throws: BunnyVoiceFile.NotTheVoice.self) { try BunnyVoiceFile.keep(temp, as: target, sha256: sha) }
        #expect(!FileManager.default.fileExists(atPath: temp.path) && !FileManager.default.fileExists(atPath: target.path))
        try Data("bunny".utf8).write(to: temp)
        try BunnyVoiceFile.keep(temp, as: target, sha256: sha)
        #expect(try Data(contentsOf: target) == Data("bunny".utf8))
        try FileManager.default.removeItem(at: target)
    }

    @Test func silenceIsTrimmedAndLoudnessEvened() {
        let quiet = [Float](repeating: 0, count: BunnyModel.rate)
        let out = BunnyModel.tidy(quiet + [0.2, -0.4] + quiet)
        #expect(out.count < BunnyModel.rate / 2)
        #expect(abs((out.min() ?? 0) + 0.8) < 0.001)
        #expect(BunnyModel.tidy(quiet).isEmpty)
    }
}
