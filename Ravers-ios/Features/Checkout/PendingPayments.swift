import Foundation
import Observation

/// Gateway orders opened on this phone whose result isn't known yet (Android PendingPayments.kt). Each id is
/// saved before the payment screen opens, checked with the server at launch, on resume and when Vault or the
/// load screen opens, and dropped once the server says paid or failed. Only ids are stored, per account.
/// Token loads are also listed separately, so a second load is refused while one is unsettled.
@MainActor
@Observable
final class PendingPayments {
    static let shared = PendingPayments()

    /// What the server said about one gateway order.
    enum Answer: Equatable {
        case status(String, code: String?)
        /// The server turned the request down with this code.
        case declined(String?)
        /// No answer: offline, timeout, server error.
        case unreachable
    }

    private(set) var ids: [String] = []
    private(set) var topups: [String] = []
    /// True while a token load opened here is still unsettled.
    var hasPendingTopup: Bool { !topups.isEmpty }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var userID = ""
    @ObservationIgnored private var running = false

    private static let paymentFailed = "Payment didn't go through. Nothing was taken."
    /// The server will never know this order for this account.
    private static let finalDeclines: Set<String> = ["NOT_FOUND", "BAD_REQUEST"]
    /// A bound, so a server that never settles can't grow this forever.
    private static let maxIDs = 20
    private static let legacyPrefix = "raverse.gateway."

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private var idsKey: String { "raverse.pending-payments.v1.\(userID)" }
    private var topupsKey: String { "raverse.pending-topups.v1.\(userID)" }

    /// Switches to the signed-in account's list. Ids saved by older builds are moved over once.
    func use(userID: UUID) {
        let new = userID.uuidString.lowercased()
        guard new != self.userID else { return }
        self.userID = new
        ids = defaults.stringArray(forKey: idsKey) ?? []
        topups = defaults.stringArray(forKey: topupsKey) ?? []
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix(Self.legacyPrefix) {
            // The gateway mode is cached under the same prefix, so only move real order ids.
            guard let id = value as? String, UUID(uuidString: id) != nil else { continue }
            remember(id, topup: key.hasPrefix(Self.legacyPrefix + "topup-"))
            defaults.removeObject(forKey: key)
        }
    }

    func remember(_ id: String, topup: Bool = false) {
        if !ids.contains(id) { ids = Array((ids + [id]).suffix(Self.maxIDs)) }
        if topup && !topups.contains(id) { topups.append(id) }
        topups.removeAll { !ids.contains($0) }
        save()
    }

    func forget(_ id: String) {
        ids.removeAll { $0 == id }
        topups.removeAll { $0 == id }
        save()
    }

    /// Keeps `id` for recovery but stops it blocking a new token load.
    func unblock(_ id: String) {
        topups.removeAll { $0 == id }
        save()
    }

    /// Turns one answer into an outcome. Only paid, failed or a final decline drops the id; anything else
    /// keeps it and reads as still processing.
    func settle(_ id: String, _ answer: Answer) -> GatewayCheckout.Outcome {
        switch answer {
        case .status("paid", _):
            forget(id)
            return .paid
        case .status("failed", let code):
            forget(id)
            return .failed(code.map { WalletMessages.forCode($0, nil) } ?? Self.paymentFailed)
        case .declined(let code?) where Self.finalDeclines.contains(code):
            forget(id)
            return .failed(Self.paymentFailed)
        default:
            return .pending
        }
    }

    /// Checks every remembered order. True when at least one was settled, so the screens should reload.
    /// A call while another is running does nothing.
    func confirmAll(_ confirm: (String) async -> Answer) async -> Bool {
        guard !running else { return false }
        running = true
        defer { running = false }
        let account = userID
        var settled = false
        for id in ids {
            let answer = await confirm(id)
            // Signed out or switched account while waiting: leave the other account's list alone.
            guard account == userID, !Task.isCancelled else { return settled }
            if settle(id, answer) != .pending { settled = true }
        }
        return settled
    }

    private func save() {
        defaults.set(ids, forKey: idsKey)
        defaults.set(topups, forKey: topupsKey)
    }
}
