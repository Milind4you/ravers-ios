import Foundation
import Testing
@testable import Ravers_ios

@MainActor
struct PaymentTests {
    private func store() -> PendingPayments {
        let p = PendingPayments(defaults: UserDefaults(suiteName: "payments-\(UUID())")!)
        p.use(userID: UUID())
        return p
    }
    private func checkout(status: String? = nil) throws -> GatewayCheckout.PayResponse {
        let state = status.map { #""status":"\#($0)","# } ?? ""
        return try JSONDecoder().decode(GatewayCheckout.PayResponse.self,
            from: Data("{\(state)\"gateway_order_id\":\"g1\",\"checkout\":{\"type\":\"cashfree\"}}".utf8))
    }
    private func run(_ pending: PendingPayments, phoneSent: Bool = false, topup: Bool = true,
                     start: (() async throws -> GatewayCheckout.PayResponse)? = nil,
                     open: (GatewayCheckout.Checkout) async throws -> Void = { _ in },
                     confirm: (String) async -> PendingPayments.Answer) async throws -> GatewayCheckout.Outcome {
        try await GatewayCheckout.run(phoneSent: phoneSent, topup: topup, pending: pending, pollEvery: .zero,
                                      start: start ?? { try checkout() }, openCheckout: open, confirm: confirm)
    }

    @Test func passTotalsIncludeGstOnTheWholeBooking() {
        #expect(PassGst.gst(899) == 162)
        #expect(PassGst.withGst(899) == 1061)
        #expect(PassGst.gst(0) == 0)
        // GST is worked out on price x quantity, as the server does: 899 x 3 = 2697.
        #expect(PassGst.withGst(899 * 3) == 3182)
    }

    @Test func tokensMustCoverTheGstToo() {
        #expect(!CheckoutTokenOption(balance: 899, total: PassGst.withGst(899)).enabled)
        #expect(CheckoutTokenOption(balance: 1061, total: PassGst.withGst(899)).enabled)
    }

    @Test func aChangedPriceIsRefused() {
        let event = Event(id: "e", name: "E", venue: "V", city: "C", date: .now, genres: [], fromPrice: 899,
                          imageName: "party-1", passes: [])
        var ticket = Ticket(id: "t", event: event, tier: Pass(id: "p", name: "GA", price: 899), quantity: 1, total: 899,
                            paymentStatus: "pending", status: "Pending", bookedAt: .now, gst: 162)
        #expect(ticket.payable == 1061)
        #expect(PassGst.priceChange(ticket, shown: 1061) == nil)
        ticket.total = 999
        #expect(PassGst.priceChange(ticket, shown: 1061) != nil)
    }

    @Test func phoneNumbersFollowTheServersRule() {
        #expect(normalizePhone("98765 43210") == "9876543210")
        #expect(normalizePhone("+91 98765-43210") == "9876543210")
        #expect(normalizePhone("09876543210") == "9876543210")
        #expect(normalizePhone("98765") == nil)
        #expect(normalizePhone("98765432101") == nil)
        #expect(normalizePhone("98765abcde") == nil)
    }

    @Test func phoneIsAskedForOnlyWhenNoneWasSent() async throws {
        let p = store()
        let refuse: () async throws -> GatewayCheckout.PayResponse = {
            throw GatewayCheckout.PaymentError.declined(code: "PHONE_REQUIRED", message: "x")
        }
        #expect(try await run(p, start: refuse, confirm: { _ in .unreachable }) == .phoneRequired)
        await #expect(throws: GatewayCheckout.PaymentError.self) {
            _ = try await run(p, phoneSent: true, start: refuse, confirm: { _ in .unreachable })
        }
        #expect(p.ids.isEmpty)
    }

    @Test func theOrderIsSavedBeforeThePaymentScreenOpensAndDroppedWhenPaid() async throws {
        let p = store()
        let result = try await run(p, open: { _ in #expect(p.ids == ["g1"]); #expect(p.hasPendingTopup) },
                                   confirm: { _ in .status("paid", code: nil) })
        #expect(result == .paid)
        #expect(p.ids.isEmpty)
        #expect(!p.hasPendingTopup)
    }

    @Test func anUnsettledLoadBlocksTheNextOne() async throws {
        let p = store()
        #expect(try await run(p, confirm: { _ in .status("pending", code: nil) }) == .pending)
        #expect(p.hasPendingTopup)
        #expect(await p.confirmAll { _ in .unreachable } == false)
        #expect(p.hasPendingTopup)
        #expect(await p.confirmAll { _ in .status("paid", code: nil) })
        #expect(!p.hasPendingTopup)
    }

    @Test func cancellingUnblocksButKeepsTheOrderForRecovery() async throws {
        let p = store()
        let result = try await run(p, open: { _ in throw CashfreeCheckout.CheckoutError.cancelled },
                                   confirm: { _ in .status("pending", code: nil) })
        #expect(result == .pending)
        #expect(!p.hasPendingTopup)
        #expect(p.ids == ["g1"])
    }

    @Test func aFailedScreenStillCountsAPaymentTheServerSaw() async throws {
        let p = store()
        let result = try await run(p, open: { _ in throw CashfreeCheckout.CheckoutError.presenterUnavailable },
                                   confirm: { _ in .status("paid", code: nil) })
        #expect(result == .paid)
    }

    @Test func onlyAFinalAnswerDropsAnOrder() {
        let p = store()
        for answer in [PendingPayments.Answer.unreachable, .declined("RATE_LIMITED"), .declined(nil), .status("pending", code: nil)] {
            p.remember("a")
            #expect(p.settle("a", answer) == .pending)
            #expect(p.ids == ["a"])
        }
        for code in ["NOT_FOUND", "BAD_REQUEST"] {
            p.remember("a")
            _ = p.settle("a", .declined(code))
            #expect(p.ids.isEmpty)
        }
    }

    @Test func pendingOrdersAreKeptPerAccountAndOldOnesMoveOver() {
        let defaults = UserDefaults(suiteName: "payments-\(UUID())")!
        let old = UUID().uuidString
        defaults.set(old, forKey: "raverse.gateway.topup-500")
        defaults.set("cashfree", forKey: "raverse.gateway.mode.v1")
        let (a, b) = (UUID(), UUID())
        let p = PendingPayments(defaults: defaults)
        p.use(userID: a)
        #expect(p.ids == [old])
        #expect(p.hasPendingTopup)
        #expect(defaults.string(forKey: "raverse.gateway.mode.v1") == "cashfree")
        p.use(userID: b)
        #expect(p.ids.isEmpty)
        let reopened = PendingPayments(defaults: defaults)
        reopened.use(userID: a)
        #expect(reopened.ids == [old])
    }
}
