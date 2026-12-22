import Foundation
import Observation

/// Links that open the app: `raverse://group/<code>` invites and `raverse://payment-return`. An invite waits
/// here until someone is signed in, then the join screen opens.
@MainActor
@Observable
final class DeepLinks {
    static let shared = DeepLinks()

    struct Invite: Identifiable, Equatable {
        let code: String
        var id: String { code }
    }

    var invite: Invite?

    struct OfflineGroup: Identifiable, Equatable { let id: String }
    /// A tapped "new offline message" notification.
    var offlineGroup: OfflineGroup?
    /// Goes up by one each time a payment page sends the user back.
    private(set) var paymentReturns = 0

    func open(_ url: URL) {
        if let code = GroupInvite.code(fromLink: url.absoluteString) {
            invite = Invite(code: code)
        } else if url.scheme?.lowercased() == "raverse", url.host()?.lowercased() == "payment-return" {
            paymentReturns += 1
        }
    }
}

/// Group invite codes: 6 characters, 0-9 and A-F (Android CommunityLogic.kt).
nonisolated enum GroupInvite {
    static func parse(_ raw: String) -> String? {
        let tail = raw.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "/", omittingEmptySubsequences: false).last ?? ""
        let code = tail.filter { !$0.isWhitespace }.uppercased()
        return code.count == 6 && code.allSatisfy { "0123456789ABCDEF".contains($0) } ? code : nil
    }

    /// The code inside a `raverse://group/<code>` link, or nil for any other link.
    static func code(fromLink link: String) -> String? {
        link.lowercased().hasPrefix("raverse://group/") ? parse(link) : nil
    }
}
