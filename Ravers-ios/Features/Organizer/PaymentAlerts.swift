import Observation
import Supabase
import SwiftUI

// Payment alerts (super admins), the twin of Android PaymentAlertsView: payments something went wrong with
// (`payment_alerts`). What needs a person comes first; refunds the server sends by itself and payments somebody
// sorted sit below. Nothing here sends money. Marking a payment as sorted takes it off the first list, and for a
// refund that Cashfree refused it also stops the server from asking again, so a buyer who was paid back another way
// isn't paid twice. Undo has it ask again.

struct PaymentAlertList: Decodable {
    let ok: Bool
    var alerts: [PaymentAlert] = []
    var code: String? = nil

    init(ok: Bool, alerts: [PaymentAlert], code: String? = nil) { self.ok = ok; self.alerts = alerts; self.code = code }
    enum CodingKeys: String, CodingKey { case ok, alerts, code }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        ok = try c.decode(Bool.self, forKey: .ok)
        alerts = try c.decodeIfPresent([PaymentAlert].self, forKey: .alerts) ?? []
        code = try c.decodeIfPresent(String.self, forKey: .code)
    }
}

/// What an entry says: `title`, `what` happened and `todo`, the next step for the person reading it.
struct AlertCopy: Equatable { let title: String; let what: String; let todo: String }

/// One payment. `kind` is what went wrong, `refund` what Cashfree said about sending it back (`refused` or
/// `cancelled`) and `retrying` whether the server will ask again. `amount` is in rupees; `paidAmount` is what came in
/// when that was something else, in `currency` (rupees when nil). `items` is nil once the pass or order is gone.
struct PaymentAlert: Decodable, Identifiable, Equatable {
    struct Item: Decodable, Equatable {
        let name: String?
        let size: String?
        let quantity: Int
        init(name: String?, size: String?, quantity: Int) { self.name = name; self.size = size; self.quantity = quantity }
        enum CodingKeys: String, CodingKey { case name, size, quantity }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            name = try c.decodeIfPresent(String.self, forKey: .name)
            size = try c.decodeIfPresent(String.self, forKey: .size)
            quantity = try c.decodeIfPresent(Int.self, forKey: .quantity) ?? 1
        }
    }

    let id: Int
    let kind: String
    /// `needs_you`, `on_its_way` (the server is sending it back), `returned` or `sorted` (a person did it).
    let state: String
    let refund: String?
    let retrying: Bool
    /// `ticket`, `order` or `topup`.
    let bought: String
    let items: [Item]?
    let party: String?
    let amount: Int
    let paidAmount: Double?
    let currency: String?
    /// The order number in the Cashfree dashboard.
    let gatewayOrderID: String?
    let createdAt: String
    /// When it was returned or sorted.
    let closedAt: String?

    init(id: Int, kind: String, state: String, refund: String?, retrying: Bool, bought: String, items: [Item]?, party: String?, amount: Int,
         paidAmount: Double?, currency: String?, gatewayOrderID: String?, createdAt: String, closedAt: String?) {
        self.id = id; self.kind = kind; self.state = state; self.refund = refund; self.retrying = retrying; self.bought = bought
        self.items = items; self.party = party; self.amount = amount; self.paidAmount = paidAmount; self.currency = currency
        self.gatewayOrderID = gatewayOrderID; self.createdAt = createdAt; self.closedAt = closedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, state, refund, retrying, bought, items, party, amount, currency
        case paidAmount = "paid_amount", gatewayOrderID = "gateway_order_id", createdAt = "created_at", closedAt = "closed_at"
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        kind = try c.decode(String.self, forKey: .kind)
        state = try c.decode(String.self, forKey: .state)
        refund = try c.decodeIfPresent(String.self, forKey: .refund)
        retrying = try c.decodeIfPresent(Bool.self, forKey: .retrying) ?? false
        bought = try c.decodeIfPresent(String.self, forKey: .bought) ?? ""
        items = try c.decodeIfPresent([Item].self, forKey: .items)
        party = try c.decodeIfPresent(String.self, forKey: .party)
        amount = try c.decodeIfPresent(Int.self, forKey: .amount) ?? 0
        paidAmount = try c.decodeIfPresent(Double.self, forKey: .paidAmount)
        currency = try c.decodeIfPresent(String.self, forKey: .currency)
        gatewayOrderID = try c.decodeIfPresent(String.self, forKey: .gatewayOrderID)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        closedAt = try c.decodeIfPresent(String.self, forKey: .closedAt)
    }

    // MARK: What it says

    /// A state this app doesn't know needs a person too, so nothing is overlooked.
    var needsYou: Bool { !["on_its_way", "returned", "sorted"].contains(state) }

    var copy: AlertCopy {
        let sendBack = "Send it back in the Cashfree dashboard."
        switch kind {
        case "gateway_refund_failed":
            if refund == "cancelled" {
                return AlertCopy(title: "Refund stopped", what: "This payment bought nothing. Cashfree began to send it back, then stopped.", todo: sendBack)
            }
            return AlertCopy(title: "Refund refused",
                             what: "This payment bought nothing. Cashfree refused to send it back, and \(retrying ? "the server keeps trying" : "the server has stopped trying").",
                             todo: sendBack)
        case "gateway_payment_unapplied":
            return AlertCopy(title: "Check this payment",
                             what: bought == "ticket" ? "It came in for a pass that was already marked as paid."
                                 : "It came in for an order that was already marked as paid or shipped.",
                             todo: "If it's an extra payment, send it back in the Cashfree dashboard.")
        case "gateway_amount_mismatch":
            return AlertCopy(title: "Wrong amount paid", what: "\(amountText) came in, but the price is \(Fmt.rupees(amount)). Nothing was confirmed.", todo: sendBack)
        case "gateway_duplicate_payment", "topup_duplicate_payment":
            let subject = switch bought { case "ticket": "This pass was"; case "topup": "These Rave Tokens were"; default: "This order was" }
            return AlertCopy(title: "Paid twice", what: "\(subject) already paid when a second payment came in.",
                             todo: "Send the extra payment back in the Cashfree dashboard.")
        case "gateway_payment_reused", "topup_payment_reused":
            return AlertCopy(title: "One payment, two orders",
                             what: "Cashfree reported the same payment for two orders. It only counted for the first one.",
                             todo: "Check this order in the Cashfree dashboard.")
        case "gateway_topup_refused":
            return AlertCopy(title: "Tokens not added", what: "The payment came in, but the Rave Tokens could not be added.",
                             todo: "If the buyer got no tokens for it, send it back in the Cashfree dashboard.")
        default:
            return AlertCopy(title: "Check this payment", what: "Something went wrong with it.", todo: "Look it up in the Cashfree dashboard.")
        }
    }

    /// The money that came in: "₹998", "₹400.50" or, in another currency, "12.50 USD".
    var amountText: String {
        guard let paidAmount else { return Fmt.rupees(amount) }
        let cents = Int((paidAmount * 100).rounded())
        let rest = String(format: "%02d", cents % 100)
        if currency == nil || currency == "INR" { return Fmt.rupees(cents / 100) + (rest == "00" ? "" : ".\(rest)") }
        return "\(cents / 100).\(rest) \(currency!)"
    }

    /// "GA ×2, Sunset Party", "Shop order: Tech Hoodie L, Cap" or "Rave Tokens". A deleted pass or order has no lines.
    var boughtText: String {
        let lines = (items ?? []).map { i in
            [Fmt.displayName(i.name ?? "Item"), i.size].compactMap { $0 }.joined(separator: " ") + (i.quantity > 1 ? " ×\(i.quantity)" : "")
        }.joined(separator: ", ")
        switch bought {
        case "ticket": return [lines.isEmpty ? "Party pass" : lines, party.map(Fmt.displayName)].compactMap { $0 }.joined(separator: ", ")
        case "order": return lines.isEmpty ? "Shop order" : "Shop order: \(lines)"
        case "topup": return "Rave Tokens"
        default: return lines.isEmpty ? "Payment" : lines
        }
    }

    private static func format(_ at: String?, _ pattern: String) -> String? {
        guard let at, let date = PartyRow.date(at) else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = pattern
        return f.string(from: date)
    }
    /// "20 Dec, 9:42 PM", or nil when the server's time can't be read.
    var timeText: String? { Self.format(createdAt, "d MMM, h:mm a") }

    /// "3f2a91c4…b07e": long order numbers show both ends; Copy gives the whole one.
    static func shortOrderNumber(_ id: String) -> String { id.count > 16 ? "\(id.prefix(8))…\(id.suffix(4))" : id }

    /// The title of an entry that needs nobody: what became of the money, or the problem somebody sorted.
    var closedTitle: String {
        switch state { case "on_its_way": "On its way back"; case "returned": "Sent back to the bank"; default: copy.title }
    }
    /// "Automatic, 19 Dec" or "Marked as sorted, 18 Dec".
    var closedLine: String {
        if state == "on_its_way" { return "Automatic, nothing to do" }
        return [state == "returned" ? "Automatic" : "Marked as sorted", Self.format(closedAt, "d MMM")].compactMap { $0 }.joined(separator: ", ")
    }

    /// Ask first: marking this one stops the server from sending the money back, and undoing that starts it again.
    var asksFirst: Bool { refund == "refused" }
    /// What that question says about the automatic refund.
    var askMessage: String {
        if !needsYou { return "Cashfree gets asked again within 5 minutes. If the buyer already has the money, they would be paid twice." }
        return retrying ? "Marking it as sorted stops the automatic refund, so the buyer isn't paid twice."
            : "The server has stopped trying to send it back."
    }

    /// The line on the Organizer card. The last list still counts when a refresh fails.
    static func cardLine(_ alerts: [PaymentAlert]?, error: String?) -> String {
        guard let alerts else { return error == nil ? "Checking payments" : "Couldn't load. Tap to try again." }
        switch alerts.filter(\.needsYou).count {
        case 0: return "Nothing needs you"
        case 1: return "1 payment needs you"
        case let n: return "\(n) payments need you"
        }
    }
}

// MARK: - Store

@MainActor
@Observable
final class PaymentAlertsStore {
    /// Nil until loaded; kept through a failed refresh.
    private(set) var alerts: [PaymentAlert]?
    private(set) var error: String?
    private var asked = 0
    private let load: () async throws -> PaymentAlertList
    private let mark: (Int, Bool) async throws -> RPCReply

    init(load: @escaping () async throws -> PaymentAlertList, mark: @escaping (Int, Bool) async throws -> RPCReply) {
        self.load = load; self.mark = mark
    }

    convenience init() {
        struct Params: Encodable { let p_id: Int; let p_sorted: Bool }
        self.init(
            load: { try await SupabaseManager.shared.makeClient().rpc("payment_alerts").execute().value },
            mark: { id, sorted in
                try await SupabaseManager.shared.makeClient()
                    .rpc("payment_alert_set", params: Params(p_id: id, p_sorted: sorted)).execute().value
            })
    }

    func refresh() async {
        asked += 1
        let mine = asked
        do {
            let r = try await load()
            // Something newer was asked for in the meantime (after marking one): this answer is out of date.
            guard mine == asked else { return }
            alerts = r.ok ? r.alerts : nil
            error = r.ok ? nil : Self.message(r.code)
        } catch {
            guard mine == asked, !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
            self.error = "Check your connection and try again."
        }
    }

    /// Marks payment `id` as sorted, or undoes that. Nil when done, else the message to show. The list is loaded
    /// again after every answer from the server: a refusal means it changed.
    func setSorted(_ id: Int, _ sorted: Bool) async -> String? {
        do {
            let r = try await mark(id, sorted)
            await refresh()
            return r.ok ? nil : Self.message(r.code)
        } catch {
            return "Couldn't save. Check your connection and try again."
        }
    }

    private static func message(_ code: String?) -> String {
        switch code {
        case "NOT_ADMIN": "Only RAVERS.IN super admins can see payment alerts."
        case "NOT_FOUND": "That payment wasn't found."
        case "REFUND_ON_ITS_WAY": "This money is already going back to the buyer. Don't send it again."
        default: OrganizerMessages.forCode(code)
        }
    }
}

// MARK: - Screens

/// The super admin's card on the Organizer screen: how many payments need a person.
struct PaymentAlertsCard: View {
    let store: PaymentAlertsStore
    var body: some View {
        NavigationLink { PaymentAlertsView(store: store) } label: {
            RvFeatureRow(symbol: store.alerts?.contains(where: \.needsYou) == true ? "exclamationmark.triangle" : "creditcard",
                         title: "Payment alerts", body: PaymentAlert.cardLine(store.alerts, error: store.error), opens: true)
        }
        .buttonStyle(RvPressStyle(scale: 0.98))
    }
}

struct PaymentAlertsView: View {
    let store: PaymentAlertsStore
    @Environment(\.dismiss) private var dismiss
    @State private var busyID: Int?
    @State private var asking: PaymentAlert?
    @State private var note: (text: String, isError: Bool)?
    @State private var noteTick = 0

    var body: some View {
        VStack(spacing: 0) {
            RvTopBar("Payment alerts", onBack: { dismiss() })
            ScrollView {
                LazyVStack(alignment: .leading, spacing: RvSpace.l) { list }
                    .frame(maxWidth: 560)
                    .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.s).padding(.bottom, RvSpace.xxxl)
                    .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .refreshable { await store.refresh() }
        }
        .orgScreen()
        .overlay(alignment: .bottom) { noteBar }
        .animation(.easeOut(duration: 0.2), value: note?.text)
        .task {
            while !Task.isCancelled {
                await store.refresh()
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .task(id: noteTick) {
            guard noteTick > 0 else { return }
            try? await Task.sleep(for: .seconds(note?.isError == true ? 6 : 3))
            if !Task.isCancelled { note = nil }
        }
        .orgConfirmDialog(asking != nil,
                          title: asking?.needsYou == false ? "Try the refund again?" : "Does the buyer have the money?",
                          message: asking?.askMessage,
                          confirmTitle: asking?.needsYou == false ? "Try again" : "Yes, it's sorted",
                          dismissTitle: asking?.needsYou == false ? "Cancel" : "Not yet",
                          destructive: false,
                          onConfirm: { if let a = asking { asking = nil; set(a, sorted: a.needsYou) } },
                          onDismiss: { asking = nil })
    }

    @ViewBuilder private var list: some View {
        if let alerts = store.alerts {
            let open = alerts.filter(\.needsYou), closed = alerts.filter { !$0.needsYou }
            if let error = store.error {
                RvBanner(message: "Couldn't refresh. Showing the last list. \(error)", actionTitle: "Retry") { Task { await store.refresh() } }
            }
            if open.isEmpty {
                RvEmptyState(symbol: "checkmark", title: "Nothing needs you", message: "If a payment goes wrong, it shows up here with what to do.")
            } else {
                SectionHeader("Needs you")
                ForEach(open) { openCard($0) }
            }
            if !closed.isEmpty {
                SectionHeader("Sorted").padding(.top, RvSpace.l)
                RvCard(padding: 0) {
                    ForEach(Array(closed.enumerated()), id: \.element.id) { i, a in
                        if i > 0 { RvDivider() }
                        closedRow(a)
                    }
                    .padding(.horizontal, RvSpace.l).padding(.vertical, RvSpace.xs)
                }
            }
        } else if let error = store.error {
            RvErrorState(message: error, title: "Couldn't load the payment alerts") { Task { await store.refresh() } }
        } else {
            RvLoader(barWidth: 4, height: 28).frame(maxWidth: .infinity).padding(.top, RvSpace.xxxl)
        }
    }

    /// A payment that needs a person: what happened, what to do, the order number and "Mark as sorted".
    private func openCard(_ a: PaymentAlert) -> some View {
        RvCard {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: RvSpace.m) {
                    Text(a.copy.title).rvStyle(RvType.title).foregroundStyle(Rv.text).frame(maxWidth: .infinity, alignment: .leading)
                    Text(a.amountText).rvStyle(RvType.price).foregroundStyle(Rv.text)
                }
                Text([a.boughtText, a.timeText].compactMap { $0 }.joined(separator: " · "))
                    .rvStyle(RvType.label).foregroundStyle(Rv.textMuted).padding(.top, RvSpace.xs)
                Text(a.copy.what).rvStyle(RvType.labelRegular).foregroundStyle(Rv.text).padding(.top, RvSpace.m)
                Text(a.copy.todo).rvStyle(RvType.labelStrong).foregroundStyle(Rv.text).padding(.top, RvSpace.xs)
            }
            .accessibilityElement(children: .combine)
            orderNumber(a).padding(.top, RvSpace.xs)
            RvButton("Mark as sorted", variant: .outline, loading: busyID == a.id, size: .small) {
                if a.asksFirst { asking = a } else { set(a, sorted: true) }
            }
            .fixedSize()
            .accessibilityLabel("Mark as sorted: \(a.copy.title), \(a.amountText)")
            .padding(.top, RvSpace.xs)
        }
    }

    /// A payment that needs nobody: on its way back, returned, or sorted by somebody (with Undo).
    private func closedRow(_ a: PaymentAlert) -> some View {
        let onItsWay = a.state == "on_its_way"
        return HStack(alignment: .top, spacing: RvSpace.m) {
            Image(systemName: onItsWay ? "clock" : "checkmark").font(.system(size: 16, weight: .semibold))
                .foregroundStyle(onItsWay ? Rv.textMuted : Rv.success).frame(width: 20, height: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: RvSpace.xxs) {
                    HStack(alignment: .firstTextBaseline, spacing: RvSpace.m) {
                        Text(a.closedTitle).rvStyle(RvType.body).foregroundStyle(Rv.text).frame(maxWidth: .infinity, alignment: .leading)
                        Text(a.amountText).rvStyle(RvType.price).foregroundStyle(Rv.text)
                    }
                    Text(a.closedLine).rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                    Text(a.boughtText).rvStyle(RvType.caption).foregroundStyle(Rv.textDim)
                }
                .accessibilityElement(children: .combine)
                ViewThatFits(in: .horizontal) {
                    HStack { orderNumber(a); Spacer(minLength: RvSpace.s); undo(a) }
                    VStack(alignment: .leading, spacing: 0) { orderNumber(a); undo(a) }
                }
            }
        }
        .padding(.top, RvSpace.m)
    }

    @ViewBuilder private func undo(_ a: PaymentAlert) -> some View {
        if a.state == "sorted" {
            TextAction("Undo", enabled: busyID != a.id) { if a.asksFirst { asking = a } else { set(a, sorted: false) } }
                .accessibilityLabel("Undo: \(a.closedTitle), \(a.amountText)")
        }
    }

    /// "Order 3f2a91c4…b07e" with Copy, to find the payment in the Cashfree dashboard.
    @ViewBuilder private func orderNumber(_ a: PaymentAlert) -> some View {
        if let number = a.gatewayOrderID {
            HStack(spacing: RvSpace.s) {
                Text("Order \(PaymentAlert.shortOrderNumber(number))").rvStyle(RvType.codeS).foregroundStyle(Rv.textMuted)
                TextAction("Copy") { UIPasteboard.general.string = number; say("Order number copied.") }
                    .accessibilityLabel("Copy the order number")
            }
        }
    }

    @ViewBuilder private var noteBar: some View {
        if let note {
            Text(note.text).rvStyle(RvType.label).foregroundStyle(note.isError ? Rv.redText : Rv.text)
                .padding(.horizontal, RvSpace.l).padding(.vertical, RvSpace.m)
                .background(RoundedRectangle(cornerRadius: RvRadius.control).fill(Rv.surface2))
                .overlay(RoundedRectangle(cornerRadius: RvRadius.control).strokeBorder(Rv.hairline12, lineWidth: 1))
                .padding(.horizontal, RvSpace.gutter).padding(.bottom, RvSpace.l)
                .transition(.opacity)
        }
    }

    private func say(_ text: String, isError: Bool = false) {
        note = (text, isError)
        noteTick += 1
        AccessibilityNotification.Announcement(text).post()
    }

    private func set(_ a: PaymentAlert, sorted: Bool) {
        guard busyID == nil else { return }
        busyID = a.id
        // Not tied to the screen: leaving it doesn't cut off a payment that is being marked.
        Task {
            let problem = await store.setSorted(a.id, sorted)
            busyID = nil
            say(problem ?? (sorted ? "Marked as sorted." : "Back on the list."), isError: problem != nil)
        }
    }
}
