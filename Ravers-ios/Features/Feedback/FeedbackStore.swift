//
//  FeedbackStore.swift
//  Send feedback and the super admins' inbox (Android features/feedback/FeedbackStore.kt), through the server's
//  feedback_* functions. The server decides who may read and change what.
//

import Supabase
import SwiftUI

enum FeedbackTopic: String, CaseIterable, Identifiable {
    case app, party, ticket, order, payment, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .app: "The app"
        case .party: "A party"
        case .ticket: "My pass"
        case .order: "Shop order"
        case .payment: "Payment"
        case .other: "Something else"
        }
    }
    static func label(_ raw: String) -> String { (FeedbackTopic(rawValue: raw) ?? .other).label }
}

enum FeedbackStatus: String, CaseIterable {
    case new, inProgress = "in_progress", resolved
    var label: String {
        switch self { case .new: "New"; case .inProgress: "In progress"; case .resolved: "Resolved" }
    }
}

struct FeedbackItem: Decodable, Identifiable, Equatable {
    struct Pass: Decodable, Equatable { let party: String?; let pass: String?; let quantity: Int? }
    struct Order: Decodable, Equatable { let total: Double?; let status: String? }
    let id: String
    let category: String
    let message: String
    let rating: Int?
    let status: String
    let reply: String?
    let createdAt: String?
    let appVersion: String?
    let device: String?
    let userName: String?
    let userEmail: String?
    let ticket: Pass?
    let order: Order?

    enum CodingKeys: String, CodingKey {
        case id, category, message, rating, status, reply, device, ticket, order
        case createdAt = "created_at", appVersion = "app_version", userName = "user_name", userEmail = "user_email"
    }

    var state: FeedbackStatus { FeedbackStatus(rawValue: status) ?? .new }
    var timeText: String? { PaymentAlert.format(createdAt, "d MMM, h:mm a") }
    /// "GA, Sunset Party" or "Shop order, ₹1,200": what the feedback is about, when it says so.
    var about: String? {
        if let ticket { return [ticket.pass, ticket.party.map(Fmt.titleCase)].compactMap { $0 }.joined(separator: ", ") }
        if let order { return ["Shop order", order.total.map { Fmt.rupees(Int($0)) }].compactMap { $0 }.joined(separator: ", ") }
        return nil
    }
}

struct FeedbackMine: Decodable { let ok: Bool; let code: String?; let items: [FeedbackItem]? }

struct FeedbackInbox: Decodable {
    let ok: Bool
    let code: String?
    let counts: [String: Int]?
    let items: [FeedbackItem]?
}

/// What goes to `feedback_submit`.
struct FeedbackDraft: Encodable, Equatable {
    let p_category: String
    let p_message: String
    let p_rating: Int?
    let p_app_version: String
    let p_device: String
}

enum FeedbackMessages {
    static let offline = "Couldn't send it. Check your connection and try again."
    static func forCode(_ code: String?, field: String? = nil) -> String {
        switch code {
        case "NOT_SIGNED_IN": "Sign in first, then send it again."
        case "RATE_LIMITED": "You've sent 10 messages today. Try again tomorrow."
        case "NOT_ADMIN": "Only super admins can use the feedback inbox."
        case "NOT_FOUND": "That message is gone. Refresh the list."
        case "BAD_REQUEST": field == "message" ? "Write between 5 and 2,000 characters." : "Check what you wrote and try again."
        default: "Something went wrong. Please try again."
        }
    }
}

// MARK: - Everyone

@MainActor @Observable
final class FeedbackStore {
    static let minimum = 5, maximum = 2000

    var topic: FeedbackTopic?
    var rating: Int?
    var message = ""
    private(set) var sending = false
    /// Why it was not sent.
    private(set) var problem: String?
    /// What this person sent before, newest first. Nil until loaded; kept through a failed refresh.
    private(set) var mine: [FeedbackItem]?
    private(set) var loadProblem: String?
    private let send: (FeedbackDraft) async throws -> RPCReply
    private let load: () async throws -> FeedbackMine

    init(send: @escaping (FeedbackDraft) async throws -> RPCReply, load: @escaping () async throws -> FeedbackMine) {
        self.send = send; self.load = load
    }

    convenience init() {
        self.init(
            send: { try await SupabaseManager.shared.makeClient().rpc("feedback_submit", params: $0).execute().value },
            load: { try await SupabaseManager.shared.makeClient().rpc("feedback_mine").execute().value })
    }

    /// True once the server has it. The form keeps its words when it could not be sent.
    func submit() async -> Bool {
        guard !sending else { return false }
        let words = message.trimmingCharacters(in: .whitespacesAndNewlines)
        // The server counts characters the way Postgres does.
        let length = words.unicodeScalars.count
        guard let topic else { problem = "Pick a topic first."; return false }
        guard length >= Self.minimum else { problem = "Write at least 5 characters."; return false }
        guard length <= Self.maximum else { problem = "Keep it under 2,000 characters."; return false }
        sending = true
        problem = nil
        defer { sending = false }
        do {
            let r = try await send(.init(p_category: topic.rawValue, p_message: words, p_rating: rating,
                                         p_app_version: Self.appVersion, p_device: Self.device))
            guard r.ok else { problem = FeedbackMessages.forCode(r.code, field: r.field); return false }
            self.topic = nil; rating = nil; message = ""
            return true
        } catch {
            problem = FeedbackMessages.offline
            return false
        }
    }

    func loadMine() async {
        do {
            let r = try await load()
            if r.ok { mine = r.items ?? []; loadProblem = nil } else { loadProblem = FeedbackMessages.forCode(r.code) }
        } catch {
            guard !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
            loadProblem = "Couldn't load your past feedback."
        }
    }

    static var appVersion: String {
        String(("iOS " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")).prefix(40))
    }
    static var device: String { String("\(UIDevice.current.model), iOS \(UIDevice.current.systemVersion)".prefix(80)) }
}

// MARK: - Super admins

@MainActor @Observable
final class FeedbackInboxStore {
    /// The list on screen. Changing it clears the old one and drops an answer still on its way.
    var status: FeedbackStatus = .new { didSet { if status != oldValue { asked += 1; items = nil; error = nil } } }
    private(set) var items: [FeedbackItem]?
    private(set) var counts: [String: Int] = [:]
    private(set) var newCount: Int?
    private(set) var error: String?
    private var asked = 0
    private let load: (String) async throws -> FeedbackInbox
    private let save: (String, String, String?) async throws -> RPCReply

    init(load: @escaping (String) async throws -> FeedbackInbox, save: @escaping (String, String, String?) async throws -> RPCReply) {
        self.load = load; self.save = save
    }

    convenience init() {
        struct ListParams: Encodable { let p_status: String }
        struct UpdateParams: Encodable { let p_id: String; let p_status: String; let p_reply: String? }
        self.init(
            load: { try await SupabaseManager.shared.makeClient().rpc("feedback_admin_list", params: ListParams(p_status: $0)).execute().value },
            save: { try await SupabaseManager.shared.makeClient()
                .rpc("feedback_admin_update", params: UpdateParams(p_id: $0, p_status: $1, p_reply: $2)).execute().value })
    }

    func refresh() async {
        asked += 1
        let mine = asked
        do {
            let r = try await load(status.rawValue)
            guard mine == asked else { return }
            if r.ok {
                items = r.items ?? []; counts = r.counts ?? [:]; newCount = counts["new"] ?? 0; error = nil
            } else { items = nil; error = FeedbackMessages.forCode(r.code) }
        } catch {
            guard mine == asked, !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
            self.error = "Check your connection and try again."
        }
    }

    /// Nil when it worked, else why not. A new message counts as in progress once it has a reply.
    func reply(to item: FeedbackItem, _ text: String) async -> String? {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return "Write a reply first." }
        guard words.unicodeScalars.count <= FeedbackStore.maximum else { return "Keep it under 2,000 characters." }
        return await change(item, item.state == .new ? .inProgress : item.state, words)
    }

    func move(_ item: FeedbackItem, to status: FeedbackStatus) async -> String? { await change(item, status, nil) }

    private func change(_ item: FeedbackItem, _ status: FeedbackStatus, _ reply: String?) async -> String? {
        do {
            let r = try await save(item.id, status.rawValue, reply)
            guard r.ok else { return FeedbackMessages.forCode(r.code) }
        } catch { return "Couldn't save it. Check your connection and try again." }
        await refresh()
        return nil
    }

    static func rowLine(_ new: Int?) -> String {
        switch new {
        case nil: "What people told us"
        case 0?: "Nothing new"
        case 1?: "1 new message"
        case let n?: "\(n) new messages"
        }
    }
}
