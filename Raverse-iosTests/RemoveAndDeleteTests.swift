import Foundation
import Testing
@testable import Ravers_ios

/// The super admin's Delete on a party page and Remove organizer. The same cases as Android RemoveAndDeleteTest.
@MainActor
struct RemoveAndDeleteTests {
    private final class Server {
        var calls: [String] = []
        var cancelProblem: String?
        var deletes: [PartyDeleteResult] = []
        func cancel(_ id: String) async -> String? { calls.append("cancelled \(id)"); return cancelProblem }
        func delete(_ id: String) async -> PartyDeleteResult { calls.append("delete \(id)"); return deletes.isEmpty ? .done : deletes.removeFirst() }
    }
    private func confirm(_ d: PartyDeletion, _ s: Server) async -> Bool { await d.confirm(cancel: s.cancel, delete: s.delete) }

    @Test func aPartyWithNoPaidPassesIsJustDeleted() async {
        let d = PartyDeletion(), s = Server()
        #expect(await confirm(d, s) == false)
        d.ask(id: "part", name: "Part", hasPaidPasses: false)
        #expect(d.prompt?.confirmTitle == "Delete party" && s.calls.isEmpty)
        #expect(await confirm(d, s))
        #expect(s.calls == ["delete part"] && d.prompt == nil)
    }

    @Test func paidPassesAreRefundedFirstAndTheQuestionSaysSo() async {
        let d = PartyDeletion(), s = Server()
        d.ask(id: "void", name: "Void", hasPaidPasses: true)
        #expect(d.prompt?.confirmTitle == "Refund and delete")
        #expect(d.prompt?.message.contains("refunds every pass") == true)
        #expect(await confirm(d, s))
        #expect(s.calls == ["cancelled void", "delete void"])
    }

    @Test func aPassSoldInTheMeantimeAsksAgainBeforeRefunding() async {
        let d = PartyDeletion(), s = Server()
        s.deletes = [.hasSales]
        d.ask(id: "part", name: "Part", hasPaidPasses: false)
        #expect(await confirm(d, s) == false)
        #expect(s.calls == ["delete part"])
        #expect(d.prompt == PartyDeletePrompt(id: "part", name: "Part", refund: true))
        #expect(await confirm(d, s))
        #expect(s.calls == ["delete part", "cancelled part", "delete part"])
    }

    @Test func aFailedRefundNeverDeletes() async {
        let d = PartyDeletion(), s = Server()
        s.cancelProblem = "No connection."
        d.ask(id: "void", name: "Void", hasPaidPasses: true)
        #expect(await confirm(d, s) == false)
        #expect(s.calls == ["cancelled void"])
        #expect(d.prompt?.problem == "No connection." && d.prompt?.refund == true && !d.busy)
    }

    @Test func aRefundedPartyThatIsStillThereSaysSo() async {
        let d = PartyDeletion(), s = Server()
        s.deletes = [.failed("No connection.")]
        d.ask(id: "void", name: "Void", hasPaidPasses: true)
        #expect(await confirm(d, s) == false)
        #expect(d.prompt?.message.hasPrefix(PartyDeletion.refunded) == true && d.prompt?.refund == false)
        #expect(await confirm(d, s))
        #expect(s.calls == ["cancelled void", "delete void", "delete void"])
    }

    // MARK: Organizers

    private func parties() throws -> [PartyTotals] {
        try JSONDecoder().decode([PartyTotals].self, from: Data(#"""
        [{"eid":1,"event_ref":"a","name":"Alpha","status":"open","admins":[{"user_id":"U1","email":"one@x.y","is_party_admin":true},{"user_id":"u2","email":"two@x.y","is_party_admin":true}]},
         {"eid":2,"event_ref":"b","name":"Beta","status":"open","admins":[{"user_id":"u1","email":"one@x.y","is_party_admin":false}]},
         {"eid":3,"event_ref":"c","name":"Gamma","status":"open","admins":[{"user_id":"u1","email":"one@x.y","is_party_admin":true}]}]
        """#.utf8))
    }
    private func pass(used: Bool) throws -> PartyPassRow {
        try JSONDecoder().decode(PartyPassRow.self, from: Data(#"{"id":"p","user_id":"u1","email":"one@x.y","used_at":\#(used ? "\"2026-12-01\"" : "null")}"#.utf8))
    }

    @Test func accessIsTheCurrentTeamsAndAnUnusedPass() throws {
        let a = OrganizerAccess(parties: try parties(), passes: [try pass(used: false)], userID: "u1")
        #expect(a.teams.map(\.eid) == [1, 3] && a.teams.allSatisfy { $0.email == "one@x.y" } && a.passEmail == "one@x.y")
        #expect(OrganizerAccess(parties: try parties(), passes: [try pass(used: true)], userID: "u1").passEmail == nil)
        #expect(OrganizerAccess(parties: try parties(), passes: [], userID: "u9").isEmpty)
        let text = a.removeMessage(name: "Asha")
        #expect(text.contains("Alpha, Gamma") && text.contains("pass is taken back") && text.contains("past takings stay"))
    }

    @Test func removingLeavesEveryTeamThenThePassAndStopsAtAProblem() async throws {
        let a = OrganizerAccess(parties: try parties(), passes: [try pass(used: false)], userID: "u1")
        var calls: [String] = []
        #expect(await a.remove(leave: { calls.append("\($0.eid)"); return nil }, takeBackPass: { calls.append($0); return nil }) == nil)
        #expect(calls == ["1", "3", "one@x.y"])
        calls = []
        #expect(await a.remove(leave: { calls.append("\($0.eid)"); return "No." }, takeBackPass: { calls.append($0); return nil }) == "No.")
        #expect(calls == ["1"])
    }
}
