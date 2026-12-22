//
//  PlannerStore.swift
//  The chat with the AI planner (Android PlannerStore.kt). One for the app, so the chat is still there
//  when the panel opens again.
//

import SwiftUI

let plannerMessageMax = 500

/// One line of the chat: mine when `reply` is nil.
struct PlannerLine: Identifiable, Hashable {
    let id: Int
    let text: String
    var reply: PlannerReply? = nil
}

/// The tabs that show the planner button at the top right.
enum PlannerTab: Hashable { case party, shop, vault }

@MainActor
@Observable
final class PlannerStore {
    static let shared = PlannerStore()

    var isOpen = false
    /// Tabs whose page is scrolled down, where the button has slid away.
    var buttonHidden: [PlannerTab: Bool] = [:]
    private(set) var lines: [PlannerLine] = []
    private(set) var sending = false
    private(set) var error: String?

    @ObservationIgnored private var nextID = 0
    @ObservationIgnored private var last: (() -> Void)?
    @ObservationIgnored private(set) var shop: [Product] = []
    @ObservationIgnored private lazy var brain = PlannerBrain(
        parties: { UpcomingParties.shared.events },
        shop: { [weak self] in self?.shop ?? [] },
        crews: { id in await PlannerStore.crews(for: id) },
        pause: .milliseconds(900)
    )

    /// Loads parties and the shop, and starts training the model, so the first answer is quick.
    func prepare() {
        brain.warmUp()
        Task { await UpcomingParties.shared.load() }
        let catalog = ProductCatalog.cached() ?? ProductCatalog.bundled
        var names = Set<String>()
        shop = ((catalog.hero.map { [$0] } ?? []) + catalog.drops + catalog.catalog).filter { names.insert($0.name).inserted }
        Task {
            guard let fresh = try? await ProductCatalog.fetch() else { return }
            var n = Set<String>()
            shop = ((fresh.hero.map { [$0] } ?? []) + fresh.drops + fresh.catalog).filter { n.insert($0.name).inserted }
        }
    }

    /// Sends `text`. False when it was not accepted (blank, too long or one is already on its way).
    @discardableResult
    func send(_ text: String, city: String, genres: [String], onReply: @escaping (String) -> Void = { _ in }) -> Bool {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sending, !message.isEmpty, message.count <= plannerMessageMax else { return false }
        // A message that failed and was not retried is replaced, so the chat never shows it unanswered.
        if error != nil, lines.last?.reply == nil, !lines.isEmpty { lines.removeLast() }
        lines.append(PlannerLine(id: nextID, text: message)); nextID += 1
        let request = PlannerRequest(message: message, city: city, genres: genres)
        last = { [weak self] in self?.run(request, onReply) }
        run(request, onReply)
        return true
    }

    func retry() { if !sending { last?() } }

    private func run(_ request: PlannerRequest, _ onReply: @escaping (String) -> Void) {
        sending = true
        error = nil
        Task {
            let reply = await brain.ask(request)
            lines.append(PlannerLine(id: nextID, text: reply.reply, reply: reply)); nextID += 1
            sending = false
            onReply(reply.reply)
        }
    }

    private static func crews(for party: String) async -> [PlannerCrew]? {
        await withTaskGroup(of: [PlannerCrew]?.self) { group in
            group.addTask {
                guard let list = try? await CommunityService.crews(party: party) else { return nil }
                return list.map { PlannerCrew(id: $0.id, name: $0.name, partyId: $0.partyId, members: $0.members, maxMembers: $0.maxMembers) }
            }
            group.addTask { try? await Task.sleep(for: .seconds(5)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// First things to tap, by where the planner was opened. `nextParty` is the party on their next pass.
    static func starters(_ tab: PlannerTab, city: String, nextParty: String?) -> [String] {
        switch tab {
        case .shop: return ["What do I wear to a techno night?", "An outfit under ₹5,000", "Something warm for an open air"]
        case .vault:
            if let nextParty { return ["What do I wear to \(nextParty)?", "Find me a crew for \(nextParty)", "What's on after that?"] }
            return ["Plan my next night out", "Find me a crew", "What's on this month?"]
        case .party:
            return [city.isEmpty ? "What's on near me?" : "What's on in \(city)?", "Plan my whole night", "Find me a crew"]
        }
    }
}

/// Slides the tab's planner button away while its list scrolls down, and back on the way up (Android ScrollHide).
private struct PlannerScrollHide: ViewModifier {
    let tab: PlannerTab
    @State private var last: CGFloat = 0
    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
            let store = PlannerStore.shared
            let hidden = store.buttonHidden[tab] == true
            if y <= 12 { if hidden { store.buttonHidden[tab] = false }; last = y; return }
            if y > last + 12 { if !hidden { store.buttonHidden[tab] = true }; last = y }
            else if y < last - 12 { if hidden { store.buttonHidden[tab] = false }; last = y }
            else if hidden ? y > last : y < last { last = y }
        }
    }
}

extension View {
    func plannerScrollHide(_ tab: PlannerTab) -> some View { modifier(PlannerScrollHide(tab: tab)) }
}
