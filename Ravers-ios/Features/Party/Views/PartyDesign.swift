import SwiftUI
import UIKit

// The Party screen's pieces, matching the Android redesign (hero, genre chips, date tiles, row cards,
// DJ circles and profile) with iOS Liquid Glass surfaces.

// MARK: - Poster image

/// A party poster: a remote URL (uploaded poster), a bundled asset name, or a red fallback.
struct PartyPoster: View {
    let imageName: String

    var body: some View {
        if imageName.hasPrefix("http"), let url = URL(string: imageName) {
            AsyncImage(url: url) { phase in
                if let image = phase.image { image.resizable().scaledToFill() } else { fallback }
            }
        } else if !imageName.isEmpty, UIImage(named: imageName) != nil {
            Image(imageName).resizable().scaledToFill()
        } else {
            fallback
        }
    }

    private var fallback: some View {
        LinearGradient(colors: [Color.rvRedDeep, .black], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(Image(systemName: "waveform").font(.brand(.largeTitle)).foregroundStyle(.white.opacity(0.4)))
    }
}

// MARK: - Hero

/// Logo, a trailing control (city picker), and the big "PARTIES / FIND · BOOK · RAVE" title over a
/// dimmed crowd photo.
struct PartyHero<Trailing: View>: View {
    @ViewBuilder var trailing: Trailing

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image("party-2").resizable().scaledToFill()
                .frame(height: 220).frame(maxWidth: .infinity).clipped()
                .accessibilityHidden(true)
            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.85), location: 0.38),
                                   .init(color: .black.opacity(0.15), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
            LinearGradient(stops: [.init(color: .clear, location: 0.55), .init(color: .rvBackground, location: 1)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Image("subscription-logo").resizable().scaledToFill()
                        .frame(width: 132, height: 36).clipped()
                        .accessibilityLabel("RAVERS.IN")
                    Spacer()
                    trailing
                }
                Spacer()
                Text("Parties")
                    .font(.brand(size: 40, weight: .black))
                    .foregroundStyle(LinearGradient(colors: [.white, Color(red: 0.79, green: 0.78, blue: 0.75)],
                                                    startPoint: .top, endPoint: .bottom))
                    .accessibilityAddTraits(.isHeader)
                Text("Find  •  book  •  rave")
                    .font(.brand(size: 13, weight: .semibold)).tracking(4)
                    .foregroundStyle(Color.rvTextMuted)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 4)
        }
        .frame(height: 220)
    }
}

// MARK: - Genre chips

private func genreSymbol(_ genre: String) -> String {
    switch genre {
    case "All": "waveform"
    case "Techno": "headphones"
    case "Melodic Techno": "square.stack.3d.up"
    case "House": "house"
    case "Drum & Bass": "square.grid.2x2"
    case "Minimal": "square"
    default: "infinity"
    }
}

/// Genre filter chip (2b): dark pill with a 14% ring; selected, a deep red fill with a red ring. 36 tall, 48 touch.
struct GenreChip: View {
    let genre: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            Text(genre).rvStyle(selected ? RvType.labelStrong : RvType.label).foregroundStyle(Rv.text).lineLimit(1)
                .padding(.horizontal, 16).frame(height: 36)
                .background(Capsule().fill(selected ? Rv.red.opacity(0.22) : Rv.surface1))
                .overlay(Capsule().strokeBorder(selected ? Rv.red.opacity(0.85) : Rv.hairline14, lineWidth: 1))
                .frame(minHeight: RvSpace.touch)
                .contentShape(Rectangle())
        }
        .buttonStyle(RvPressStyle(scale: 0.96))
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

// MARK: - When filter

enum PartyWhen: String, CaseIterable, Identifiable {
    case today, tomorrow, weekend
    var id: String { rawValue }
    var label: String { switch self { case .today: "Today"; case .tomorrow: "Tomorrow"; case .weekend: "This weekend" } }
    var lines: String { switch self { case .today: "Today"; case .tomorrow: "Tomorrow"; case .weekend: "This\nweekend" } }
    var symbol: String { switch self { case .today: "calendar.badge.clock"; case .tomorrow: "calendar"; case .weekend: "bolt" } }

    /// Days covered, in the phone's calendar. The weekend is Fri–Sun; from Friday on it starts today.
    func contains(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> Bool {
        let today = calendar.startOfDay(for: now)
        let day = calendar.startOfDay(for: date)
        switch self {
        case .today: return day == today
        case .tomorrow: return day == calendar.date(byAdding: .day, value: 1, to: today)
        case .weekend:
            // weekday: Sun = 1 … Sat = 7. Map to Mon = 1 … Sun = 7.
            let w = calendar.component(.weekday, from: today)
            let dow = w == 1 ? 7 : w - 1
            let friday = dow >= 5 ? today : calendar.date(byAdding: .day, value: 5 - dow, to: today)!
            let sunday = calendar.date(byAdding: .day, value: 7 - dow, to: today)!
            return day >= friday && day <= sunday
        }
    }
}

/// Three glass tiles. Tapping one filters the list; tapping it again clears it.
struct WhenTiles: View {
    @Binding var selected: PartyWhen?

    var body: some View {
        GlassEffectContainer {
            HStack(spacing: 10) {
                ForEach(PartyWhen.allCases) { w in
                    let on = selected == w
                    Button {
                        withAnimation(.snappy) { selected = on ? nil : w }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: w.symbol).font(.brand(size: 20, weight: .semibold))
                                .foregroundStyle(on ? Color.rvRed : Color.rvText)
                            Text(w.lines)
                                .font(.brand(size: w == .weekend ? 14 : 16, weight: .heavy).width(.condensed))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(on ? Color.rvRed : Color.rvText)
                        }
                        .frame(maxWidth: .infinity, minHeight: 76)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 18)
                                    .fill(RadialGradient(colors: [.rvRed.opacity(0.35), .clear], center: .center, startRadius: 0, endRadius: 70))
                                RoundedRectangle(cornerRadius: 18).stroke(Color.rvRed.opacity(0.8))
                            }
                        }
                        .rvFlatGlass(.regular.interactive(), in: RoundedRectangle(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Show parties \(w.label.lowercased())")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
    }
}

// MARK: - Party card

/// Full-bleed poster card (Android RvPartyCard, 2b): the photo fills the card, a dark fade at the bottom
/// carries the Display M title, the venue and "genre · DJs"; date pill top left, save top right, and the
/// price (GST included) as a red "₹1,061 →" pill bottom right.
struct PartyRowCard: View {
    let event: Event
    let isSaved: Bool
    var social: PartyCardSocial? = nil
    var showCity = true
    let onSave: () -> Void

    private var title: String { Fmt.displayName(event.name) }
    private var details: String? {
        let artists = event.lineup.map { $0.artist.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.uniqued()
        let parts = [event.genres.first { !$0.isEmpty } ?? "", artists.prefix(2).joined(separator: " · ")].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    /// "Venue · City", without repeating a city the venue already names.
    private var venueLine: String {
        let city = event.city.trimmingCharacters(in: .whitespaces)
        guard showCity, !city.isEmpty, !event.venue.localizedCaseInsensitiveContains(city) else { return event.venue }
        return event.venue.isEmpty ? city : "\(event.venue) · \(city)"
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RvRadius.card, style: .continuous)
        ZStack(alignment: .bottomLeading) {
            Color.clear.overlay { PartyPoster(imageName: event.imageName) }.clipped()
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: 0.45),
                                   .init(color: .black.opacity(0.72), location: 0.78), .init(color: .black.opacity(0.92), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            HStack(alignment: .bottom, spacing: RvSpace.m) {
                VStack(alignment: .leading, spacing: RvSpace.xs) {
                    Text(title).rvStyle(RvType.displayM).foregroundStyle(Rv.text).lineLimit(2)
                        .accessibilityAddTraits(.isHeader)
                    meta("mappin.and.ellipse", venueLine)
                    if let details { meta("music.note", details) }
                }
                Spacer(minLength: 0)
                if event.fromPrice > 0 {
                    HStack(spacing: RvSpace.s) {
                        Text(Fmt.rupees(PassGst.withGst(event.fromPrice))).rvStyle(RvType.price)
                        Image(systemName: "arrow.right").font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, RvSpace.l).frame(minHeight: 44)
                    .background(Capsule().fill(Rv.red))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("From \(Fmt.rupees(PassGst.withGst(event.fromPrice)))")
                }
            }
            .padding(RvSpace.l)
        }
        .frame(maxWidth: .infinity, minHeight: 196 + 124)
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                Image(systemName: "calendar").font(.system(size: 13))
                Text(Fmt.partyDate(event.date)).rvStyle(RvType.labelStrong).lineLimit(1)
            }
            .foregroundStyle(Rv.text)
            .padding(.horizontal, RvSpace.m).frame(minHeight: 32)
            .background(Capsule().fill(.black.opacity(0.6)))
            .overlay(Capsule().strokeBorder(Rv.hairline14, lineWidth: 1))
            .padding(RvSpace.m)
        }
        .overlay(alignment: .topTrailing) {
            Button(action: onSave) {
                Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 17, weight: .medium)).foregroundStyle(Rv.text)
                    .frame(width: 40, height: 40).background(Circle().fill(.black.opacity(0.45)))
                    .frame(width: 48, height: 48).contentShape(Rectangle())
            }
            .buttonStyle(RvPressStyle(scale: 0.94))
            .padding(RvSpace.xs)
            .accessibilityLabel(isSaved ? "Remove \(title) from saved" : "Save \(title)")
        }
        .background(Rv.surface)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Rv.hairline12, lineWidth: 1))
        .contentShape(shape)
    }

    private func meta(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 13))
            Text(text).rvStyle(RvType.label).lineLimit(1)
        }
        .foregroundStyle(Rv.textMuted)
    }
}

// MARK: - DJs

/// One set on one night.
struct DjSet: Hashable {
    let event: Event
    let time: String
    let isHeadline: Bool
    let b2bWith: String?
}

/// An artist on the parties' lineups, with the nights they play (soonest first).
struct Dj: Identifiable, Hashable {
    let name: String
    let bio: String?
    let sets: [DjSet]
    var id: String { name.lowercased() }
    var genres: [String] { sets.flatMap(\.event.genres).uniqued() }
    var cities: [String] { sets.map(\.event.city).uniqued() }
    var headlines: Bool { sets.contains { $0.isHeadline } }
    /// One entry per party, in date order.
    var parties: [[DjSet]] {
        var order: [String] = []
        var groups: [String: [DjSet]] = [:]
        for s in sets {
            if groups[s.event.id] == nil { order.append(s.event.id) }
            groups[s.event.id, default: []].append(s)
        }
        return order.compactMap { groups[$0] }
    }
    var initials: String {
        let words = name.split(separator: " ")
        if words.count >= 2 { return "\(words[0].prefix(1))\(words[1].prefix(1))".uppercased() }
        return String(name.prefix(2)).uppercased()
    }

    private static let bios: [String: String] = [
        "nullpoint": "Bengaluru warehouse resident. Hypnotic, stripped-back techno that builds for hours.",
        "tremor kaur": "Peak-time techno with industrial edges. Known for long, relentless sets.",
        "arka": "Driving, percussive techno. Closes the night, usually back to back.",
        "kaali hertz": "Rolling drum & bass from Mumbai's basement scene.",
        "subtxt": "Heavy, minimal bass pressure. Headlines Bassment nights.",
        "mira sol": "Warm, deep house warm-ups that set the room's pace.",
        "deep kavya": "Late-night house and garage selector from Delhi.",
    ]

    /// Every artist on the events' lineups ("ARKA b2b NULLPOINT" counts for both). Headliners first,
    /// then by their next set.
    static func from(_ events: [Event]) -> [Dj] {
        var order: [String] = []
        var names: [String: String] = [:]
        var sets: [String: [DjSet]] = [:]
        for event in events.sorted(by: { $0.date < $1.date }) {
            for slot in event.lineup {
                let artists = slot.artist.components(separatedBy: " b2b ")
                    .flatMap { $0.components(separatedBy: " B2B ") }
                    .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                for artist in artists {
                    let key = artist.lowercased()
                    if names[key] == nil { names[key] = artist; order.append(key) }
                    let partner = artists.filter { $0 != artist }.joined(separator: " & ")
                    sets[key, default: []].append(DjSet(event: event, time: slot.time, isHeadline: slot.isHeadline,
                                                        b2bWith: partner.isEmpty ? nil : partner))
                }
            }
        }
        return order.map { Dj(name: names[$0]!, bio: bios[$0], sets: sets[$0] ?? []) }
            .sorted { a, b in
                if a.headlines != b.headlines { return a.headlines }
                return (a.sets.first?.event.date ?? .distantFuture) < (b.sets.first?.event.date ?? .distantFuture)
            }
    }
}

private extension Array where Element: Hashable {
    func uniqued() -> [Element] { var seen = Set<Element>(); return filter { seen.insert($0).inserted } }
}
