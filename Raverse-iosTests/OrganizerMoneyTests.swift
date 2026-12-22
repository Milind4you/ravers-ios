import Foundation
import Testing
@testable import Ravers_ios

/// Payment alerts and the sales page: the server's replies, the texts, the chart's days and the store.
/// The same cases as Android PaymentAlertsTest and SalesViewTest, so both apps say the same thing.
@MainActor
struct OrganizerMoneyTests {
    private func alert(_ kind: String, state: String = "needs_you", refund: String? = nil, retrying: Bool = false, bought: String = "order",
                       items: [PaymentAlert.Item]? = nil, party: String? = nil, amount: Int = 499, paid: Double? = nil,
                       currency: String? = nil, closedAt: String? = nil, id: Int = 1) -> PaymentAlert {
        PaymentAlert(id: id, kind: kind, state: state, refund: refund, retrying: retrying, bought: bought, items: items, party: party,
                     amount: amount, paidAmount: paid, currency: currency, gatewayOrderID: "3f2a91c4-1111-4222-8333-44445555b07e",
                     createdAt: "2026-12-20T09:12:00+00:00", closedAt: closedAt)
    }
    private var refused: PaymentAlert { alert("gateway_refund_failed", refund: "refused", retrying: true) }

    // MARK: Alerts

    @Test func alertsDecode() throws {
        let list = try JSONDecoder().decode(PaymentAlertList.self, from: Data(#"""
        {"ok": true, "alerts": [
          {"id": 7, "kind": "gateway_refund_failed", "state": "needs_you", "refund": "refused", "retrying": true, "bought": "ticket",
           "items": [{"name": "GA", "quantity": 2}], "party": "T27", "amount": 998, "gateway_order_id": "o1", "payment_id": "p1",
           "created_at": "2026-12-20T03:31:12.81729+00:00"},
          {"id": 5, "kind": "gateway_amount_mismatch", "state": "sorted", "retrying": false, "bought": "order", "amount": 499,
           "items": [{"name": "TEE", "size": "L", "quantity": 1}, {"name": "CAP", "quantity": 3}],
           "paid_amount": 12.50, "currency": "USD", "gateway_order_id": "o2", "created_at": "2026-12-19T03:31:12+00:00",
           "closed_at": "2026-12-20T03:31:12.5+00:00", "something_new": {"a": 1}}]}
        """#.utf8))
        #expect(list.ok && list.alerts.count == 2)
        #expect(list.alerts[0].items == [.init(name: "GA", size: nil, quantity: 2)])
        #expect(list.alerts[0].retrying && list.alerts[0].amount == 998 && list.alerts[0].gatewayOrderID == "o1")
        #expect(list.alerts[1].paidAmount == 12.5 && list.alerts[1].currency == "USD")
        let no = try JSONDecoder().decode(PaymentAlertList.self, from: Data(#"{"ok": false, "code": "NOT_ADMIN"}"#.utf8))
        #expect(!no.ok && no.code == "NOT_ADMIN" && no.alerts.isEmpty)
    }

    @Test func onlyFinishedOrAutomaticPaymentsLeaveThePersonAlone() {
        let states = ["needs_you", "on_its_way", "returned", "sorted", "something_new"]
        #expect(states.map { alert("gateway_duplicate_payment", state: $0).needsYou } == [true, false, false, false, true])
    }

    @Test func everyProblemSaysWhatHappenedAndWhatToDo() {
        func check(_ a: PaymentAlert, _ title: String, _ what: String, _ todo: String) {
            #expect(a.copy == AlertCopy(title: title, what: what, todo: todo))
        }
        let sendBack = "Send it back in the Cashfree dashboard."
        check(refused, "Refund refused", "This payment bought nothing. Cashfree refused to send it back, and the server keeps trying.", sendBack)
        check(alert("gateway_refund_failed", refund: "refused"), "Refund refused",
              "This payment bought nothing. Cashfree refused to send it back, and the server has stopped trying.", sendBack)
        check(alert("gateway_refund_failed", refund: "cancelled"), "Refund stopped",
              "This payment bought nothing. Cashfree began to send it back, then stopped.", sendBack)
        check(alert("gateway_payment_unapplied"), "Check this payment", "It came in for an order that was already marked as paid or shipped.",
              "If it's an extra payment, send it back in the Cashfree dashboard.")
        check(alert("gateway_payment_unapplied", bought: "ticket"), "Check this payment", "It came in for a pass that was already marked as paid.",
              "If it's an extra payment, send it back in the Cashfree dashboard.")
        check(alert("gateway_amount_mismatch", paid: 400), "Wrong amount paid", "₹400 came in, but the price is ₹499. Nothing was confirmed.", sendBack)
        check(alert("gateway_amount_mismatch", paid: 12.5, currency: "USD"), "Wrong amount paid",
              "12.50 USD came in, but the price is ₹499. Nothing was confirmed.", sendBack)
        let extra = "Send the extra payment back in the Cashfree dashboard."
        check(alert("gateway_duplicate_payment"), "Paid twice", "This order was already paid when a second payment came in.", extra)
        check(alert("gateway_duplicate_payment", bought: "ticket"), "Paid twice", "This pass was already paid when a second payment came in.", extra)
        check(alert("topup_duplicate_payment", bought: "topup"), "Paid twice", "These Rave Tokens were already paid when a second payment came in.", extra)
        check(alert("gateway_topup_refused", bought: "topup"), "Tokens not added", "The payment came in, but the Rave Tokens could not be added.",
              "If the buyer got no tokens for it, send it back in the Cashfree dashboard.")
        for kind in ["gateway_payment_reused", "topup_payment_reused"] {
            check(alert(kind), "One payment, two orders", "Cashfree reported the same payment for two orders. It only counted for the first one.",
                  "Check this order in the Cashfree dashboard.")
        }
        check(alert("gateway_something_new"), "Check this payment", "Something went wrong with it.", "Look it up in the Cashfree dashboard.")
    }

    @Test func amountsAndPurchases() {
        #expect(alert("x", amount: 123_456).amountText == "₹1,23,456")
        #expect(alert("x", paid: 1400.5, currency: "INR").amountText == "₹1,400.50")
        #expect(alert("x", paid: 12.5, currency: "USD").amountText == "12.50 USD")
        #expect(alert("x", bought: "ticket", items: [.init(name: "GA", size: nil, quantity: 2)], party: "VOID FREQUENCY").boughtText == "GA ×2, Void Frequency")
        #expect(alert("x", bought: "ticket").boughtText == "Party pass")
        #expect(alert("x", items: [.init(name: "Bassline Tech Hoodie", size: "L", quantity: 2), .init(name: "SIN-1", size: nil, quantity: 1)]).boughtText
                == "Shop order: Bassline Tech Hoodie L ×2, SIN-1")
        #expect(alert("x").boughtText == "Shop order")
        #expect(alert("x", bought: "topup").boughtText == "Rave Tokens")
        #expect(alert("x", bought: "something_new").boughtText == "Payment")
        #expect(PaymentAlert.shortOrderNumber("3f2a91c4-1111-4222-8333-44445555b07e") == "3f2a91c4…b07e")
        #expect(PaymentAlert.shortOrderNumber("order_123") == "order_123")
    }

    @Test func theLowerSectionAndTheCard() {
        let back = alert("gateway_payment_unapplied", state: "returned", closedAt: "2026-12-19T09:00:00+00:00")
        #expect(back.closedTitle == "Sent back to the bank" && back.closedLine == "Automatic, 19 Dec")
        let way = alert("gateway_payment_unapplied", state: "on_its_way")
        #expect(way.closedTitle == "On its way back" && way.closedLine == "Automatic, nothing to do")
        let done = alert("gateway_amount_mismatch", state: "sorted", closedAt: "2026-12-18T09:00:00+00:00")
        #expect(done.closedTitle == "Wrong amount paid" && done.closedLine == "Marked as sorted, 18 Dec")
        #expect(alert("x", state: "sorted").closedLine == "Marked as sorted")

        #expect(PaymentAlert.cardLine(nil, error: nil) == "Checking payments")
        #expect(PaymentAlert.cardLine(nil, error: "No connection") == "Couldn't load. Tap to try again.")
        #expect(PaymentAlert.cardLine([back, way, done], error: nil) == "Nothing needs you")
        #expect(PaymentAlert.cardLine([back, refused], error: nil) == "1 payment needs you")
        #expect(PaymentAlert.cardLine([refused, refused], error: "No connection") == "2 payments need you")
    }

    @Test func onlyARefusedRefundAsksFirst() {
        let done = alert("gateway_refund_failed", state: "sorted", refund: "refused")
        #expect(refused.asksFirst && done.asksFirst)
        #expect(!alert("gateway_refund_failed", refund: "cancelled").asksFirst && !alert("gateway_duplicate_payment").asksFirst)
        #expect(refused.askMessage == "Marking it as sorted stops the automatic refund, so the buyer isn't paid twice.")
        #expect(alert("gateway_refund_failed", refund: "refused").askMessage == "The server has stopped trying to send it back.")
        #expect(done.askMessage == "Cashfree gets asked again within 5 minutes. If the buyer already has the money, they would be paid twice.")
    }

    // MARK: The alerts store

    @MainActor private final class Server {
        var list: Result<PaymentAlertList, Error> = .success(.init(ok: true, alerts: []))
        var set: Result<RPCReply, Error> = .success(RPCReply(ok: true, code: nil, field: nil, index: nil, id: nil, status: nil))
        var sets: [(Int, Bool)] = []
        func store() -> PaymentAlertsStore {
            PaymentAlertsStore(load: { try self.list.get() }, mark: { self.sets.append(($0, $1)); return try self.set.get() })
        }
    }
    private func refusal(_ code: String) -> RPCReply { RPCReply(ok: false, code: code, field: nil, index: nil, id: nil, status: nil) }

    @Test func theStoreKeepsTheLastListWhenARefreshFails() async {
        let server = Server(), store = server.store()
        server.list = .failure(URLError(.notConnectedToInternet))
        await store.refresh()
        #expect(store.alerts == nil && store.error != nil)
        server.list = .success(.init(ok: true, alerts: [refused]))
        await store.refresh()
        #expect(store.alerts == [refused] && store.error == nil)
        server.list = .failure(URLError(.timedOut))
        await store.refresh()
        #expect(store.alerts == [refused] && store.error != nil)
        server.list = .success(.init(ok: false, alerts: [], code: "NOT_ADMIN"))
        await store.refresh()
        #expect(store.alerts == nil && store.error == "Only RAVERS.IN super admins can see payment alerts.")
    }

    @Test func markingReloadsTheListAndTellsWhatWentWrong() async {
        let server = Server(), store = server.store()
        server.list = .success(.init(ok: true, alerts: [alert("x", state: "sorted")]))
        #expect(await store.setSorted(7, true) == nil)
        #expect(server.sets.count == 1 && server.sets[0] == (7, true))
        #expect(store.alerts?.first?.state == "sorted")

        server.set = .success(refusal("REFUND_ON_ITS_WAY"))
        server.list = .success(.init(ok: true, alerts: [alert("x", state: "on_its_way")]))
        #expect(await store.setSorted(7, true) == "This money is already going back to the buyer. Don't send it again.")
        #expect(store.alerts?.first?.state == "on_its_way")

        server.set = .failure(URLError(.notConnectedToInternet))
        server.list = .success(.init(ok: true, alerts: []))
        #expect(await store.setSorted(7, false) != nil)
        #expect(store.alerts?.count == 1, "a failed mark changes nothing")
    }

    /// A slow refresh that was asked for before a payment was marked must not put the old list back.
    @Test func anOlderAnswerDoesNotReplaceANewerOne() async {
        var calls = 0
        var release: CheckedContinuation<Void, Never>?
        let old = PaymentAlertList(ok: true, alerts: [refused]), new = PaymentAlertList(ok: true, alerts: [alert("x", state: "sorted")])
        let store = PaymentAlertsStore(load: {
            calls += 1
            guard calls == 1 else { return new }
            await withCheckedContinuation { release = $0 }
            return old
        }, mark: { _, _ in RPCReply(ok: true, code: nil, field: nil, index: nil, id: nil, status: nil) })
        let slow = Task { await store.refresh() }
        while release == nil { await Task.yield() }
        await store.refresh()
        release?.resume()
        await slow.value
        #expect(store.alerts?.first?.state == "sorted")
    }

    // MARK: Sales

    private func day(_ s: String) -> Date { SalesDays.date(s)! }

    @Test func salesDecode() throws {
        let s = try JSONDecoder().decode(PartySales.self, from: Data(#"""
        {"ok": true, "days": [{"day": "2026-11-27", "orders": 2, "revenue": 14994, "tickets": 6}], "party": "evt-void-frequency",
         "tiers": [{"id": "deck", "held": 0, "name": "VIP Deck", "sold": 6, "price": 2499, "revenue": 14994, "capacity": 12, "checked_in": 6}],
         "orders": 2, "recent": [{"at": "2026-11-27T10:47:40.351038+00:00", "tier": "VIP Deck", "used": true, "total": 12495, "quantity": 5}],
         "revenue": 14994, "tickets": 6, "checked_in": 6, "pending_tickets": 0, "refunded_amount": 0, "refunded_tickets": 0}
        """#.utf8))
        #expect(s.revenue == 14994 && s.checkedIn == 6 && s.tiers[0].capacity == 12)
        #expect(s.recent[0].quantity == 5 && s.recent[0].used)
        let no = try JSONDecoder().decode(PartySales.self, from: Data(#"{"ok":false,"code":"NOT_ADMIN"}"#.utf8))
        #expect(!no.ok && no.code == "NOT_ADMIN" && no.tiers.isEmpty)
    }

    @Test func barsFillEmptyDays() {
        let bars = SalesDays.bars([.init(day: "2026-12-14", tickets: 3, revenue: 3000), .init(day: "2026-11-01", tickets: 9, revenue: 9)],
                                  end: day("2026-12-15"), count: 3)
        #expect(bars.map(\.day) == [day("2026-12-13"), day("2026-12-14"), day("2026-12-15")])
        #expect(bars.map(\.tickets) == [0, 3, 0])
    }

    @Test func theChartEndsTodayUntilThePartyIsOver() {
        let days = [PartySales.Day(day: "2026-11-27", tickets: 6, revenue: 1)], now = PartyRow.date("2026-12-15T12:00:00Z")!
        #expect(SalesDays.chartEnd(days, now: now, partyStart: PartyRow.date("2026-12-25T12:30:00Z")) == day("2026-12-15"))
        #expect(SalesDays.chartEnd(days, now: now, partyStart: PartyRow.date("2026-11-28T15:30:00Z")) == day("2026-11-28"))
        #expect(SalesDays.chartEnd(days, now: now, partyStart: nil) == day("2026-12-15"))
        // 19:00 UTC is already the next day in India.
        #expect(SalesDays.chartEnd(days, now: PartyRow.date("2026-12-15T19:00:00Z")!, partyStart: nil) == day("2026-12-16"))
    }

    @Test func capacityLabelsAndTimes() {
        let tiers = [PartySales.Tier(id: "a", name: "A", price: 100, capacity: 10, sold: 10), .init(id: "b", name: "B", price: 50, capacity: 40, sold: 5),
                     .init(id: "old", name: "Old", price: nil, capacity: nil, sold: 2)]
        let s = PartySales(ok: true, tiers: tiers)
        #expect(s.capacity.sold == 15 && s.capacity.of == 50)
        #expect(tiers.map(\.leftLabel) == ["Sold out", "35 left", nil])
        let now = PartyRow.date("2026-12-15T12:00:00Z")!
        #expect(SalesDays.ago(now.addingTimeInterval(-20), now: now) == "Just now")
        #expect(SalesDays.ago(now.addingTimeInterval(-300), now: now) == "5 min ago")
        #expect(SalesDays.ago(now.addingTimeInterval(-3 * 3600), now: now) == "3 h ago")
        #expect(SalesDays.ago(now.addingTimeInterval(-30 * 3600), now: now) == "Yesterday")
    }
}
