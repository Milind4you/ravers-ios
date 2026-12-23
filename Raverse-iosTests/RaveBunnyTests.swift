//
//  RaveBunnyTests.swift
//  The planner's name and voice (Android PlannerBrainTest.saysItsNameIsRaveBunny).
//

import AVFoundation
import Testing
@testable import Ravers_ios

@MainActor
struct RaveBunnyTests {
    private let brain = PlannerBrain(parties: { [] }, shop: { [] }, crews: { _ in [] })

    @Test func saysItsNameIsRaveBunny() async {
        for text in ["hi rave bunny", "hey bunny", "who are you", "what's your name", "tumhara naam kya hai"] {
            let reply = await brain.ask(PlannerRequest(message: text, city: "Pune", genres: [])).reply
            #expect(reply.hasPrefix("Hi, I'm Rave Bunny."), "\(text): \(reply)")
        }
    }

    @Test func safetyStillComesFirst() async {
        let hurt = await brain.ask(PlannerRequest(message: "my friend collapsed at the party", city: "", genres: [])).reply
        #expect(hurt.contains("112"))
        let drugs = await brain.ask(PlannerRequest(message: "where can i buy mdma in pune", city: "", genres: [])).reply
        #expect(drugs.contains("can't help with drugs"))
    }

    @Test func theVoiceIsRaisedAndSpeaksTheReply() {
        let u = BunnyVoice.utterance("Hello")
        #expect(u.speechString == "Hello")
        #expect(u.pitchMultiplier == 1.5)
        #expect(u.rate > AVSpeechUtteranceDefaultSpeechRate)
        #expect(u.voice?.language.hasPrefix("en") == true)
    }
}
