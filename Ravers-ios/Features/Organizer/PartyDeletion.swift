import Foundation
import Observation

/// What the server said to a delete.
enum PartyDeleteResult: Equatable {
    case done
    /// People hold paid passes: the party has to be cancelled (which refunds them) first.
    case hasSales
    case failed(String)
}

/// The question asked before a party is deleted from the Organizer list.
struct PartyDeletePrompt: Equatable {
    let id: String
    let name: String
    /// People hold paid passes: the party is cancelled first, which refunds them.
    var refund: Bool
    /// Why the last try failed.
    var problem: String? = nil

    var title: String { refund ? "Refund everyone and delete \(name)?" : "Delete \(name)?" }
    var confirmTitle: String { refund ? "Refund and delete" : "Delete party" }
    var message: String { [problem, refund ? Self.refundFirst : Self.plain].compactMap { $0 }.joined(separator: "\n\n") }

    static let plain = "Removes the party page from the app for everyone. Takings stay in the records. This can't be undone."
    static let refundFirst = "This party has paid passes. Deleting it cancels the party and refunds every pass as Rave Tokens, "
        + "used passes too. The party page is then removed for everyone. Takings stay in the records. This can't be undone."
}

/// Deleting a party from the Organizer list (super admins), as Android PartyDeletion.kt. The server refuses while a
/// party has paid passes, so those are cancelled first, and only after a question that says so.
@MainActor
@Observable
final class PartyDeletion {
    private(set) var prompt: PartyDeletePrompt?
    private(set) var busy = false

    static let refunded = "The party is cancelled and everyone was refunded, but its page is still there."

    func ask(id: String, name: String, hasPaidPasses: Bool) {
        if !busy { prompt = PartyDeletePrompt(id: id, name: name, refund: hasPaidPasses) }
    }

    func dismiss() { if !busy { prompt = nil } }

    /// Deletes the party asked about. True when it is gone; else the question stays, saying what went wrong.
    /// `cancel` returns nil when done, else the message.
    func confirm(cancel: (String) async -> String?, delete: (String) async -> PartyDeleteResult) async -> Bool {
        guard var asked = prompt, !busy else { return false }
        busy = true
        defer { busy = false }
        if asked.refund, let problem = await cancel(asked.id) {
            asked.problem = problem
            prompt = asked
            return false
        }
        switch await delete(asked.id) {
        case .done:
            prompt = nil
            return true
        case .hasSales:
            // Somebody bought a pass since the list loaded: ask again, now about the refunds.
            asked.problem = nil
            asked.refund = true
        case .failed(let problem):
            asked.problem = asked.refund ? "\(Self.refunded) \(problem)" : problem
            asked.refund = false
        }
        prompt = asked
        return false
    }
}

/// What lets someone run parties: the teams they are on and an unused party pass, each with the account's email.
/// The emails are the account's own, never the contact email typed in a Host a Party request: that can be a
/// different one, and the server looks people up by account.
struct OrganizerAccess: Equatable {
    struct Team: Equatable { let eid: Int; let email: String; let party: String }
    let teams: [Team]
    let passEmail: String?
    var isEmpty: Bool { teams.isEmpty && passEmail == nil }

    init(parties: [PartyTotals], passes: [PartyPassRow], userID: String) {
        let id = userID.lowercased()
        teams = parties.compactMap { party in
            guard let email = party.admins.first(where: { $0.isPartyAdmin && $0.userId.lowercased() == id })?.email, !email.isEmpty else { return nil }
            return Team(eid: party.eid, email: email, party: party.name)
        }
        let pass = passes.first { $0.userId.lowercased() == id && $0.state == .unused }?.email
        passEmail = pass?.isEmpty == false ? pass : nil
    }

    /// What removing them does, for the question before it.
    func removeMessage(name: String) -> String {
        var lines: [String] = []
        if !teams.isEmpty {
            lines.append("\(name) can no longer edit, check in guests or take payments at \(teams.map(\.party).joined(separator: ", ")).")
        }
        if passEmail != nil { lines.append("Their unused party pass is taken back.") }
        lines.append("Their parties and past takings stay.")
        // The server adds a host back to the team whenever their party is published.
        if !teams.isEmpty { lines.append("If you unpublish a party they asked to host and publish it again, they are added back.") }
        return lines.joined(separator: " ")
    }

    /// Takes them off every team, then takes the pass back. Stops at the first problem and returns its message.
    @MainActor
    func remove(leave: (Team) async -> String?, takeBackPass: (String) async -> String?) async -> String? {
        for team in teams { if let problem = await leave(team) { return problem } }
        if let passEmail { return await takeBackPass(passEmail) }
        return nil
    }
}
