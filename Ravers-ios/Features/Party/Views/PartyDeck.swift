//
//  PartyDeck.swift
//  Party tab pieces in direction 2b, one to one with Android (features/party/PartyDeck.kt,
//  PartyHeader.kt, PartyGrid.kt, Djs.kt): the opening deck of pass and feature cards, the date tabs,
//  the DJ rail and the shared formatting the cards use.
//

import SwiftUI
import UIKit

// MARK: - Shared helpers

/// GST added to party passes. The server works out the charge itself; every price a raver sees includes it.
enum PassGst {
    static let percent = 18
    static let note = "Includes \(percent)% GST"
    /// GST on `amount` to the nearest rupee, the same sum as the server: 899 gives 162.
    static func gst(_ amount: Int) -> Int { (max(amount, 0) * percent + 50) / 100 }
    /// What one pass priced at `price` costs, GST included: 899 gives 1061.
    static func withGst(_ price: Int) -> Int { price + gst(price) }
    /// Why a saved booking can't be paid: it costs something other than the `shown` total. Nil when they match.
    static func priceChange(_ booked: Ticket, shown: Int) -> String? {
        booked.payable == shown ? nil
            : "The price of this pass has changed. Go back and open the party again to see the new total."
    }
}

extension Fmt {
    /// "Sat 20 Dec · 10 PM" (minutes only when not on the hour).
    static func partyDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = .current
        f.dateFormat = Calendar.current.component(.minute, from: date) == 0 ? "EEE d MMM · h a" : "EEE d MMM · h:mm a"
        return f.string(from: date)
    }

    /// "Tonight" or "Tomorrow" when `date` falls on today or tomorrow, else nil.
    static func relativeDay(_ date: Date, now: Date = .now) -> String? {
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: now) { return "Tonight" }
        if let t = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(date, inSameDayAs: t) { return "Tomorrow" }
        return nil
    }

    /// Names saved in capitals shown in Title case ("WAREHOUSE NIGHT" -> "Warehouse Night"); short words,
    /// words with digits and names that already use lower case stay as they are.
    static func displayName(_ name: String) -> String {
        let letters = name.filter(\.isLetter)
        if letters.count < 4 || letters.contains(where: \.isLowercase) { return name }
        return name.split(separator: " ", omittingEmptySubsequences: false).map { w in
            let n = w.filter(\.isLetter).count
            if n <= 2 || w.contains(where: \.isNumber) { return String(w) }
            return w.lowercased().prefix(1).uppercased() + w.lowercased().dropFirst()
        }.joined(separator: " ")
    }
}

/// Initials avatar / DJ monogram: Surface 2 circle, 10% ring, narrow display initials in Muted.
struct RvMonogram: View {
    let initials: String
    var size: CGFloat = 60
    var body: some View {
        Text(String(initials.uppercased().prefix(2)))
            .font(RvFontFace.display(size >= 100 ? 34 : 18, weight: 800, width: 75))
            .foregroundStyle(Rv.textMuted)
            .frame(width: size, height: size)
            .background(Circle().fill(Rv.surface))
            .overlay(Circle().strokeBorder(Rv.hairline10, lineWidth: 1))
    }
}

/// The 6pt red live dot.
struct RvLiveDot: View {
    var body: some View { Circle().fill(Rv.red).frame(width: 6, height: 6) }
}

// MARK: - Deck

enum DeckFeature: String, CaseIterable {
    case groupPass, rides, partner

    var eyebrow: String { switch self { case .groupPass: "Group pass"; case .rides: "Carpools"; case .partner: "Partner" } }
    var headline: String {
        switch self {
        case .groupPass: "Book once. Walk in together."
        case .rides: "Share a ride"
        case .partner: "Meet people on your frequency"
        }
    }
    var line: String {
        switch self {
        case .groupPass: "One QR for your crew · 3D Venue · Community"
        case .rides: "Find or offer a seat"
        case .partner: "Opens with a pass or a Shop order"
        }
    }
    var photo: String { switch self { case .groupPass: "img_party_2"; case .rides: "img_night_coast"; case .partner: "img_night_rooftop" } }
    var action: String { switch self { case .groupPass: "See parties"; case .rides: "See rides"; case .partner: "Open Partner" } }
}

enum DeckCard: Identifiable {
    case pass(Event, admits: Int, isNext: Bool)
    case feature(DeckFeature, line: String)

    var id: String {
        switch self {
        case .pass(let e, _, _): "pass-\(e.id)"
        case .feature(let f, _): f.rawValue
        }
    }

    /// Your passes for today or later, soonest first, then the app's features. Without a pass the group pass
    /// leads. Rides need a party to go to. (The planner card joins when the planner is ported.)
    static func deck(tickets: [Ticket], rideTo: Event?, now: Date = .now) -> [DeckCard] {
        let today = Calendar.current.startOfDay(for: now)
        let held = Dictionary(grouping: tickets.filter { $0.isActive && Calendar.current.startOfDay(for: $0.event.date) >= today },
                              by: { $0.event.id })
            .values
            .sorted { $0[0].event.date < $1[0].event.date }
        let passes: [DeckCard] = held.enumerated().map { i, list in
            .pass(list[0].event, admits: list.reduce(0) { $0 + $1.quantity }, isNext: i == 0)
        }
        var features: [DeckFeature] = []
        if passes.isEmpty { features.append(.groupPass) }
        if rideTo != nil { features.append(.rides) }
        features.append(.partner)
        if !passes.isEmpty { features.append(.groupPass) }
        return passes + features.map { f in
            .feature(f, line: f == .rides && rideTo != nil ? "Find or offer a seat to \(Fmt.displayName(rideTo!.name))" : f.line)
        }
    }
}

/// The cards side by side. Every 3.5 s the next one slides in, round and round; a swipe goes either way.
/// It waits while touched, and moves only by hand with VoiceOver on or Reduce Motion on.
struct PartyDeckView<Card: View>: View {
    let cards: [DeckCard]
    @ViewBuilder let card: (DeckCard) -> Card
    @State private var page: Int?
    @State private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private let laps = 200

    var body: some View {
        if !cards.isEmpty {
            VStack(spacing: RvSpace.m) {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) {
                        ForEach(0..<(cards.count * laps), id: \.self) { i in
                            card(cards[i % cards.count])
                                .frame(maxHeight: .infinity)
                                .padding(.horizontal, RvSpace.gutter)
                                .containerRelativeFrame(.horizontal)
                                .id(i)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $page)
                .fixedSize(horizontal: false, vertical: true)
                .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in touching = true }.onEnded { _ in touching = false })
                .onAppear { if page == nil { page = cards.count * laps / 2 } }
                .task(id: "\(page ?? 0)-\(touching)") {
                    guard cards.count > 1, !touching, !reduceMotion, !voiceOver else { return }
                    try? await Task.sleep(for: .milliseconds(3500))
                    guard !Task.isCancelled else { return }
                    withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.55)) { page = (page ?? 0) + 1 }
                }
                if cards.count > 1 {
                    let current = (page ?? 0) % cards.count
                    HStack(spacing: RvSpace.xs) {
                        ForEach(0..<cards.count, id: \.self) { i in
                            Capsule().fill(i == current ? Rv.bone : Rv.textDim)
                                .frame(width: i == current ? 16 : 6, height: 6)
                        }
                    }
                    .accessibilityHidden(true)
                    .animation(.easeOut(duration: 0.2), value: current)
                }
            }
            .id(cards.map(\.id))
        }
    }
}

/// A feature card: a photo fading in from the right behind a red eyebrow, the headline, one line of detail
/// and a red ringed arrow.
struct FeatureCard: View {
    let feature: DeckFeature
    var line: String
    let onClick: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RvRadius.card, style: .continuous)
        Button(action: onClick) {
            VStack(alignment: .leading, spacing: RvSpace.s) {
                Text(feature.eyebrow.uppercased()).rvStyle(RvType.eyebrow).foregroundStyle(Rv.redText).lineLimit(1)
                Text(feature.headline).rvStyle(RvType.displayM).foregroundStyle(Rv.text).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Text(line).rvStyle(RvType.label).foregroundStyle(Rv.textMuted).lineLimit(2)
                        .padding(.trailing, RvSpace.m)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.right").font(.system(size: 18, weight: .semibold)).foregroundStyle(Rv.red)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Rv.background.opacity(0.5)))
                        .overlay(Circle().strokeBorder(Rv.red, lineWidth: 1.5))
                }
            }
            .padding(RvSpace.cardHero)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background {
                ZStack(alignment: .trailing) {
                    Rv.surface1
                    GeometryReader { g in
                        Image(feature.photo).resizable().scaledToFill()
                            .frame(width: g.size.width * 0.62, height: g.size.height).clipped()
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    LinearGradient(stops: [.init(color: Rv.surface1, location: 0), .init(color: Rv.surface1, location: 0.42),
                                           .init(color: Rv.surface1.opacity(0.55), location: 0.75),
                                           .init(color: Rv.surface1.opacity(0.15), location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Rv.hairline12, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(RvPressStyle(scale: 0.985))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(feature.eyebrow). \(feature.headline). \(line.replacingOccurrences(of: " · ", with: ", ")).")
        .accessibilityHint(feature.action)
        .accessibilityAddTraits(.isButton)
    }
}

/// Your next (or an upcoming) pass: eyebrow, title, Tonight/Tomorrow in lime, date, "Admits N",
/// then Show pass and (when there are tokens) Pay at the bar.
struct TonightCard: View {
    var eyebrow = "Your next pass"
    let event: Event
    let admits: Int
    var tokensLeft: Int? = nil
    let onOpen: () -> Void
    let onShowPass: () -> Void
    var onPay: (() -> Void)? = nil

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RvRadius.card, style: .continuous)
        let title = Fmt.displayName(event.name)
        let soon = Fmt.relativeDay(event.date)
        VStack(alignment: .leading, spacing: RvSpace.l) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: RvSpace.s) {
                    HStack {
                        Eyebrow(eyebrow)
                        Spacer(minLength: 0)
                        if let tokensLeft {
                            Text("\(Fmt.number(tokensLeft)) left").rvStyle(RvType.labelStrong).monospacedDigit().foregroundStyle(Rv.text)
                        }
                    }
                    Text(title).rvStyle(RvType.displayM).foregroundStyle(Rv.text).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: RvSpace.m) {
                        if let soon {
                            HStack(spacing: RvSpace.xs) {
                                if soon == "Tonight" { RvLiveDot() }
                                Text(soon).rvStyle(RvType.labelStrong).foregroundStyle(Rv.lime)
                            }
                        }
                        Text(Fmt.partyDate(event.date)).rvStyle(RvType.label).foregroundStyle(Rv.textMuted).lineLimit(1)
                        if admits > 0 {
                            HStack(spacing: RvSpace.xs) {
                                Image(systemName: "person.3").font(.system(size: 13))
                                Text("Admits \(admits)").rvStyle(RvType.labelStrong).lineLimit(1)
                            }
                            .foregroundStyle(Rv.text)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title), \(Fmt.partyDate(event.date))\(admits > 0 ? ", admits \(admits)" : "")")
            .accessibilityAddTraits([.isHeader, .isButton])

            HStack(spacing: RvSpace.s) {
                RvButton("Show pass", symbol: "qrcode", size: .small, action: onShowPass)
                if let onPay { RvButton("Pay at the bar", variant: .outline, size: .small, action: onPay) }
            }
        }
        .padding(RvSpace.cardHero)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(shape.fill(Rv.surface1))
        .overlay(shape.strokeBorder(Rv.hairline8, lineWidth: 1))
    }
}

// MARK: - Date tabs

/// Today / Tomorrow / This weekend as underline tabs; tapping the selected one again clears the filter.
struct WhenTabs: View {
    @Binding var selected: PartyWhen?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PartyWhen.allCases) { w in
                let on = selected == w
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: RvMotion.micro)) { selected = on ? nil : w }
                } label: {
                    VStack(spacing: 0) {
                        HStack(spacing: 6) {
                            Image(systemName: w == .today ? "calendar" : w == .tomorrow ? "clock" : "calendar.badge.clock")
                                .font(.system(size: 15))
                            Text(w.label).rvStyle(on ? RvType.labelStrong : RvType.label).lineLimit(1)
                        }
                        .foregroundStyle(on ? Rv.text : Rv.textMuted)
                        .frame(minHeight: 44)
                        .padding(.horizontal, RvSpace.xs)
                        Capsule().fill(on ? Rv.red : Rv.hairline12).frame(height: on ? 3 : 1)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RvPressStyle())
                .accessibilityLabel(w.label)
                .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
            }
        }
    }
}

// MARK: - DJ rail

/// 60pt monogram circles under the genre chips; tapping one opens the DJ.
struct DjRow: View {
    let djs: [Dj]
    let onOpen: (Dj) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: RvSpace.s) {
                ForEach(djs) { dj in
                    Button { onOpen(dj) } label: {
                        VStack(spacing: RvSpace.xs) {
                            RvMonogram(initials: dj.initials)
                            Text(dj.name).rvStyle(RvType.caption).foregroundStyle(Rv.textMuted).lineLimit(1)
                        }
                        .frame(width: 68)
                    }
                    .buttonStyle(RvPressStyle(scale: 0.94))
                    .accessibilityLabel(dj.name + (dj.headlines ? ", headliner" : ""))
                    .accessibilityHint("Opens \(dj.name)")
                }
            }
            .padding(.horizontal, RvSpace.gutter)
        }
    }
}

