import Supabase
import SwiftUI

// Sales, the twin of Android SalesView: one party's ticket sales for its organizers, from `party_sales(p_eid)`.
// Revenue up top, tickets by day, every pass against its capacity, and the latest orders (never named). Refreshes
// every 15 s while open.

/// `party_sales(p_eid)`. Amounts are whole rupees. Sold = paid and confirmed or used; `pendingTickets` are unpaid
/// holds under 30 minutes old.
struct PartySales: Decodable {
    /// One pass type. `capacity` and `price` are nil for a pass that was sold and later removed from the page.
    struct Tier: Decodable, Identifiable {
        let id: String
        let name: String
        var price: Int?
        var capacity: Int?
        var sold = 0
        var revenue = 0
        var held = 0

        init(id: String, name: String, price: Int?, capacity: Int?, sold: Int, revenue: Int = 0, held: Int = 0) {
            self.id = id; self.name = name; self.price = price; self.capacity = capacity; self.sold = sold; self.revenue = revenue; self.held = held
        }
        enum CodingKeys: String, CodingKey { case id, name, price, capacity, sold, revenue, held }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            name = try c.decode(String.self, forKey: .name)
            price = try c.decodeIfPresent(Int.self, forKey: .price)
            capacity = try c.decodeIfPresent(Int.self, forKey: .capacity)
            sold = try c.decodeIfPresent(Int.self, forKey: .sold) ?? 0
            revenue = try c.decodeIfPresent(Int.self, forKey: .revenue) ?? 0
            held = try c.decodeIfPresent(Int.self, forKey: .held) ?? 0
        }

        /// "12 left", "Sold out", or nil when the pass has no capacity on the page.
        var leftLabel: String? { capacity.map { $0 - sold <= 0 ? "Sold out" : "\($0 - sold) left" } }
    }

    /// Sales on one day, India time (`day` is `yyyy-MM-dd`).
    struct Day: Decodable { let day: String; let tickets: Int; let revenue: Int }

    /// A recent paid order. Buyers are never named.
    struct Order: Decodable {
        let tier: String?
        let quantity: Int
        let total: Int
        let at: String?
        let used: Bool
        enum CodingKeys: String, CodingKey { case tier, quantity, total, at, used }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            tier = try c.decodeIfPresent(String.self, forKey: .tier)
            quantity = try c.decodeIfPresent(Int.self, forKey: .quantity) ?? 0
            total = try c.decodeIfPresent(Int.self, forKey: .total) ?? 0
            at = try c.decodeIfPresent(String.self, forKey: .at)
            used = try c.decodeIfPresent(Bool.self, forKey: .used) ?? false
        }
    }

    let ok: Bool
    var code: String?
    var orders = 0, tickets = 0, revenue = 0, checkedIn = 0, pendingTickets = 0, refundedTickets = 0, refundedAmount = 0
    var tiers: [Tier] = []
    var days: [Day] = []
    var recent: [Order] = []

    init(ok: Bool, tiers: [Tier]) { self.ok = ok; self.tiers = tiers }
    enum CodingKeys: String, CodingKey {
        case ok, code, orders, tickets, revenue, tiers, days, recent
        case checkedIn = "checked_in", pendingTickets = "pending_tickets", refundedTickets = "refunded_tickets", refundedAmount = "refunded_amount"
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        func n(_ key: CodingKeys) throws -> Int { try c.decodeIfPresent(Int.self, forKey: key) ?? 0 }
        ok = try c.decode(Bool.self, forKey: .ok)
        code = try c.decodeIfPresent(String.self, forKey: .code)
        orders = try n(.orders); tickets = try n(.tickets); revenue = try n(.revenue); checkedIn = try n(.checkedIn)
        pendingTickets = try n(.pendingTickets); refundedTickets = try n(.refundedTickets); refundedAmount = try n(.refundedAmount)
        tiers = try c.decodeIfPresent([Tier].self, forKey: .tiers) ?? []
        days = try c.decodeIfPresent([Day].self, forKey: .days) ?? []
        recent = try c.decodeIfPresent([Order].self, forKey: .recent) ?? []
    }

    /// Seats of all pass types with a known capacity, and how many of those are sold.
    var capacity: (sold: Int, of: Int) {
        let capped = tiers.filter { $0.capacity != nil }
        return (capped.reduce(0) { $0 + $1.sold }, capped.reduce(0) { $0 + ($1.capacity ?? 0) })
    }

    static func load(eid: Int) async throws -> PartySales {
        struct Params: Encodable { let p_eid: Int }
        return try await SupabaseManager.shared.makeClient().rpc("party_sales", params: Params(p_eid: eid)).execute().value
    }
}

/// The chart's days, in India time.
enum SalesDays {
    /// One bar: a day and what sold that day (zero on days with no sales).
    struct Bar: Equatable { let day: Date; let tickets: Int; let revenue: Int }
    static let chartDays = 14

    private static let india = TimeZone(identifier: "Asia/Kolkata")!
    private static let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = india; return c }()
    private static func formatter(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = india; f.dateFormat = pattern
        return f
    }
    private static let wire = formatter("yyyy-MM-dd"), long = formatter("EEE d MMM"), short = formatter("d MMM"), dated = formatter("EEE, d MMM")

    static func date(_ day: String) -> Date? { wire.date(from: day) }
    static func longLabel(_ d: Date) -> String { long.string(from: d) }
    static func shortLabel(_ d: Date) -> String { short.string(from: d) }

    /// `count` days ending on `end`, with days that sold nothing filled in as zero. Days outside are left out.
    static func bars(_ days: [PartySales.Day], end: Date, count: Int = chartDays) -> [Bar] {
        let byDay = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        return (0..<count).reversed().compactMap { back in
            guard let day = calendar.date(byAdding: .day, value: -back, to: end) else { return nil }
            let d = byDay[wire.string(from: day)]
            return Bar(day: day, tickets: d?.tickets ?? 0, revenue: d?.revenue ?? 0)
        }
    }

    /// The last day the chart shows: today while sales can still happen, else the last day anything sold (so a past
    /// party's chart ends where its sales ended).
    static func chartEnd(_ days: [PartySales.Day], now: Date, partyStart: Date?) -> Date {
        let today = calendar.startOfDay(for: now)
        guard let party = partyStart.map(calendar.startOfDay(for:)), party < today else { return today }
        return max(days.compactMap { date($0.day) }.max() ?? party, party)
    }

    /// "2 min ago", "3 h ago", "Yesterday", else the date.
    static func ago(_ at: Date, now: Date) -> String {
        let s = Int(now.timeIntervalSince(at))
        switch s {
        case ..<60: return "Just now"
        case ..<3600: return "\(s / 60) min ago"
        case ..<86_400: return "\(s / 3600) h ago"
        case ..<172_800: return "Yesterday"
        default: return dated.string(from: at)
        }
    }
}

private func count(_ n: Int, _ one: String) -> String { "\(n) \(n == 1 ? one : one + "s")" }

struct PartySalesView: View {
    let eid: Int
    let partyName: String?
    let startsAt: Date?
    @Environment(\.dismiss) private var dismiss
    @State private var sales: PartySales?
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            RvTopBar("Sales", onBack: { dismiss() })
            ScrollView {
                LazyVStack(alignment: .leading, spacing: RvSpace.l) {
                    if let sales {
                        if let error { RvBanner(message: "Couldn't refresh. Showing the last numbers. \(error)", actionTitle: "Retry") { Task { await load() } } }
                        PartySalesContent(sales: sales, partyName: partyName, startsAt: startsAt, now: .now)
                    } else if let error {
                        RvErrorState(message: error, title: "Couldn't load sales") { Task { await load() } }
                    } else {
                        RvLoader(barWidth: 4, height: 28).frame(maxWidth: .infinity).padding(.top, RvSpace.xxxl)
                    }
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.s).padding(.bottom, RvSpace.xxxl)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .refreshable { await load() }
        }
        .orgScreen()
        .task {
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    private func load() async {
        do {
            let r = try await PartySales.load(eid: eid)
            if r.ok { sales = r; error = nil } else { error = OrganizerMessages.forCode(r.code) }
        } catch {
            if Task.isCancelled || error is CancellationError { return }
            self.error = "Check your connection and try again."
        }
    }
}

struct PartySalesContent: View {
    let sales: PartySales
    let partyName: String?
    let startsAt: Date?
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: RvSpace.xs) {
            Text(partyName ?? "Party").rvStyle(RvType.displayM).foregroundStyle(Rv.text).accessibilityAddTraits(.isHeader)
            if let startsAt { Eyebrow(Fmt.dateBadge(startsAt)) }
        }
        hero
        SalesChart(bars: SalesDays.bars(sales.days, end: SalesDays.chartEnd(sales.days, now: now, partyStart: startsAt)))
        SectionHeader("By pass").padding(.top, RvSpace.l)
        tiers
        SectionHeader("Latest orders").padding(.top, RvSpace.l)
        recent
    }

    /// Revenue, then tickets, orders, how full the party is, and anything held or refunded.
    private var hero: some View {
        let cap = sales.capacity
        let extras = [
            sales.pendingTickets > 0 ? "\(count(sales.pendingTickets, "ticket")) waiting for payment" : nil,
            sales.refundedTickets > 0 ? "\(count(sales.refundedTickets, "ticket")) refunded (\(Fmt.rupees(sales.refundedAmount)))" : nil,
        ].compactMap { $0 }
        return RvCard {
            Text("Ticket sales").rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
            Text(Fmt.rupees(sales.revenue)).rvStyle(RvType.displayM).monospacedDigit().foregroundStyle(Rv.text).padding(.top, RvSpace.xxs)
            Text("\(count(sales.tickets, "ticket")) · \(count(sales.orders, "order")) · \(sales.checkedIn) checked in")
                .rvStyle(RvType.mono).foregroundStyle(Rv.textMuted).padding(.top, RvSpace.xs)
            if cap.of > 0 {
                Text("\(cap.sold) of \(cap.of) sold · \(cap.sold * 100 / cap.of)% full")
                    .rvStyle(RvType.mono).foregroundStyle(Rv.text).padding(.top, RvSpace.m)
                Meter(fraction: Double(cap.sold) / Double(cap.of)).padding(.top, RvSpace.s)
            }
            if !extras.isEmpty {
                Text(extras.joined(separator: " · ")).rvStyle(RvType.caption).foregroundStyle(Rv.textDim).padding(.top, RvSpace.s)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Every pass type: sold of capacity on a thin bar, revenue, and what's left.
    @ViewBuilder private var tiers: some View {
        if sales.tiers.isEmpty {
            Text("This party has no passes yet.").rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
        } else {
            RvCard(padding: 0) {
                ForEach(Array(sales.tiers.enumerated()), id: \.element.id) { i, t in
                    if i > 0 { RvDivider() }
                    VStack(alignment: .leading, spacing: RvSpace.s) {
                        HStack(spacing: RvSpace.m) {
                            VStack(alignment: .leading, spacing: RvSpace.xxs) {
                                Text(t.name).rvStyle(RvType.body).foregroundStyle(Rv.text).lineLimit(1)
                                let line = [t.price.map(Fmt.rupees), t.capacity == nil ? "Removed from the page" : nil].compactMap { $0 }
                                Text(line.joined(separator: " · ")).rvStyle(RvType.caption).foregroundStyle(Rv.textDim)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text(Fmt.rupees(t.revenue)).rvStyle(RvType.price).foregroundStyle(Rv.text)
                        }
                        if let cap = t.capacity, cap > 0 { Meter(fraction: Double(t.sold) / Double(cap)) }
                        HStack {
                            Text(t.capacity.map { "\(t.sold) of \($0) sold" } ?? "\(t.sold) sold").rvStyle(RvType.monoS).foregroundStyle(Rv.textMuted)
                            Spacer(minLength: RvSpace.s)
                            Text([t.held > 0 ? "\(t.held) on hold" : nil, t.leftLabel].compactMap { $0 }.joined(separator: " · "))
                                .rvStyle(RvType.monoS).foregroundStyle(t.leftLabel == "Sold out" ? Rv.text : Rv.textMuted)
                        }
                    }
                    .padding(.vertical, RvSpace.m)
                    .accessibilityElement(children: .combine)
                }
                .padding(.horizontal, RvSpace.l)
            }
        }
    }

    @ViewBuilder private var recent: some View {
        if sales.recent.isEmpty {
            Text("No orders yet. They show here as people buy.").rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
        } else {
            RvCard(padding: 0) {
                ForEach(Array(sales.recent.enumerated()), id: \.offset) { i, o in
                    if i > 0 { RvDivider() }
                    HStack(spacing: RvSpace.m) {
                        VStack(alignment: .leading, spacing: RvSpace.xxs) {
                            Text("\(o.quantity) × \(o.tier ?? "Pass")").rvStyle(RvType.body).foregroundStyle(Rv.text).lineLimit(1)
                            if let at = o.at.flatMap(PartyRow.date) {
                                Text(SalesDays.ago(at, now: now)).rvStyle(RvType.caption).foregroundStyle(Rv.textDim)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if o.used { RvTag("Checked in") }
                        Text(Fmt.rupees(o.total)).rvStyle(RvType.price).foregroundStyle(Rv.text)
                    }
                    .padding(.vertical, RvSpace.m)
                    .accessibilityElement(children: .combine)
                }
                .padding(.horizontal, RvSpace.l)
            }
        }
    }
}

/// A thin bar: bone for the sold share over a faint track (red is kept for actions and live marks).
private struct Meter: View {
    let fraction: Double
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Rv.text.opacity(0.14))
            Capsule().fill(Rv.text).frame(width: g.size.width * min(1, max(0, fraction)))
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

/// Tickets sold per day: one bone series, rounded at the top and square on the baseline. Tap a bar to read its day.
/// VoiceOver gets every day as text.
struct SalesChart: View {
    let bars: [SalesDays.Bar]
    @State private var picked: Int?

    private var shown: Int? { picked ?? bars.lastIndex { $0.tickets > 0 } }

    var body: some View {
        let most = max(1, bars.map(\.tickets).max() ?? 0)
        RvCard {
            HStack(alignment: .firstTextBaseline) {
                Text("Tickets by day").rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                Spacer()
                Text("Last \(SalesDays.chartDays) days").rvStyle(RvType.caption).foregroundStyle(Rv.textDim)
            }
            Text(shown.flatMap { bars.indices.contains($0) ? bars[$0] : nil }
                .map { "\(SalesDays.longLabel($0.day)) · \(count($0.tickets, "ticket")) · \(Fmt.rupees($0.revenue))" } ?? "No sales in these days")
                .rvStyle(RvType.price).foregroundStyle(Rv.text).padding(.top, RvSpace.xs)
            GeometryReader { g in
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(bars.indices, id: \.self) { i in
                        let b = bars[i]
                        UnevenRoundedRectangle(topLeadingRadius: b.tickets > 0 ? 4 : 0, topTrailingRadius: b.tickets > 0 ? 4 : 0)
                            .fill(Rv.text.opacity(b.tickets == 0 ? 0.10 : (shown == i ? 1 : 0.45)))
                            .frame(height: b.tickets == 0 ? 2 : max(8, g.size.height * CGFloat(b.tickets) / CGFloat(most)))
                    }
                }
                .frame(width: g.size.width, height: g.size.height, alignment: .bottom)
                .contentShape(Rectangle())
                .onTapGesture { p in
                    guard !bars.isEmpty else { return }
                    picked = min(bars.count - 1, max(0, Int(p.x / (g.size.width / CGFloat(bars.count)))))
                }
            }
            .frame(height: 108)
            .overlay(alignment: .bottom) { Rectangle().fill(Rv.text.opacity(0.22)).frame(height: 1) }
            .padding(.top, RvSpace.m)
            HStack {
                Text(bars.first.map { SalesDays.shortLabel($0.day) } ?? "")
                Spacer()
                Text(bars.last.map { SalesDays.shortLabel($0.day) } ?? "")
            }
            .rvStyle(RvType.caption).foregroundStyle(Rv.textDim).padding(.top, RvSpace.xs)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tickets sold by day. " + bars.map { "\(SalesDays.longLabel($0.day)): \(count($0.tickets, "ticket"))" }.joined(separator: "; "))
    }
}
