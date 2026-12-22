import Foundation
import Testing
@testable import Ravers_ios

/// A pass shows its party as it is now, not the copy saved on the day it was booked.
@MainActor
struct PassPartyTests {
    private let booked = Date(timeIntervalSince1970: 1_795_966_200)  // 29 Nov 2026, 9 PM IST

    private func feed(_ status: String, id: String = "bassment") throws -> PartyRepository.Feed {
        try PartyRepository.decode(Data("""
        [{"id":"\(id)","name":"BASSMENT 004","venue":"New Bunker","city":"Mumbai","starts_at":"2027-01-23T15:30:00+00:00",
          "ends_at":"2027-01-23T22:30:00+00:00","status":"\(status)"}]
        """.utf8), remaining: [:])
    }

    private func store(_ parties: LiveParties) -> VaultStore {
        let cache = Cache()
        let id = UUID()
        let event = Event(id: "bassment", name: "BASSMENT 004", venue: "The Bunker", city: "Mumbai", date: booked,
                          genres: [], fromPrice: 899, imageName: "", passes: [])
        let ticket = Ticket(id: "t", event: event, tier: Pass(id: "p1", name: "Phase 1", price: 899), quantity: 1, total: 899,
                            paymentStatus: "paid", status: "Confirmed", bookedAt: booked, code: "CODE")
        cache.history = PurchaseHistory(userID: id, orders: [], tickets: [ticket])
        return VaultStore(userID: id, cache: cache, parties: parties)
    }

    @Test func aMovedPartyShowsItsNewDateAndVenue() throws {
        let parties = LiveParties()
        let vault = store(parties)
        #expect(vault.tickets.first?.event.date == booked)
        parties.feed = try feed("published")
        let pass = try #require(vault.ticket(for: "bassment"))
        #expect(pass.event.date == PartyRow.date("2027-01-23T15:30:00+00:00"))
        #expect(pass.event.venue == "New Bunker")
        #expect(pass.isActive && pass.code == "CODE")
        #expect(parties.chip(for: "bassment") == nil)
    }

    @Test func aCancelledPartySaysSoAndLeavesTheFeed() throws {
        let parties = LiveParties(feed: try feed("cancelled"))
        #expect(parties.feed?.events.isEmpty == true)
        #expect(parties.chip(for: "bassment") == "Cancelled")
        #expect(parties.isCancelled("bassment"))
        #expect(store(parties).tickets.first?.event.venue == "New Bunker")
    }

    @Test func aPartyThatIsNotListedKeepsTheSavedCopy() throws {
        let parties = LiveParties(feed: try feed("published", id: "other"))
        #expect(store(parties).tickets.first?.event.date == booked)
        #expect(parties.chip(for: "bassment") == "No longer listed")
        #expect(LiveParties().chip(for: "bassment") == nil)
    }

    private final class Cache: PurchaseHistoryCaching {
        var history: PurchaseHistory?
        func load(for userID: UUID) throws -> PurchaseHistory? { history }
        func save(_ history: PurchaseHistory) throws { self.history = history }
    }
}
