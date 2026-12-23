//
//  PlannerBrain.swift
//  The AI party planner, running entirely in the app (Android PlannerBrain.kt). IntentModel reads what the
//  message wants, PlannerSlots picks out the city, music, dates and budget, and this ranks the real parties,
//  shop items and crews and writes the answer. It remembers the last answer, so "something cheaper" and
//  "what about Pune" work. It only ever names things from the lists it is given.
//

import Foundation

struct PlannerRequest { let message: String; let city: String; let genres: [String] }

/// An open crew the planner suggested.
struct PlannerCrew: Hashable { let id: String; let name: String; let partyId: String; var members = 0; var maxMembers = 12 }

struct PlannerReply: Hashable {
    let reply: String
    var partyIds: [String] = []
    var productIds: [String] = []
    var crews: [PlannerCrew] = []
    var suggestions: [String] = []
}

@MainActor
final class PlannerBrain {
    private let parties: () -> [Event]
    private let shop: () -> [Product]
    /// Open crews for a party, or nil when they could not be loaded.
    private let crews: (String) async -> [PlannerCrew]?
    private let now: () -> Date
    /// The shortest time an answer takes, so the thinking motion can be seen.
    private let pause: Duration

    private var modelTask: Task<IntentModel, Never>?

    private struct Memory {
        let intent: PlannerIntent
        let slots: PlannerSlotValues
        var parties: [Event] = []
        var products: [Product] = []
        var seen: Set<String> = []
    }
    private var memory: Memory?

    init(parties: @escaping () -> [Event], shop: @escaping () -> [Product],
         crews: @escaping (String) async -> [PlannerCrew]?, now: @escaping () -> Date = { .now }, pause: Duration = .zero) {
        self.parties = parties; self.shop = shop; self.crews = crews; self.now = now; self.pause = pause
    }

    /// Trains the model off the main thread, once.
    private func model() async -> IntentModel {
        if let modelTask { return await modelTask.value }
        let t = Task.detached(priority: .userInitiated) { IntentModel() }
        modelTask = t
        return await t.value
    }

    /// Starts training early so the first answer is quick.
    func warmUp() { Task { _ = await model() } }

    func ask(_ r: PlannerRequest) async -> PlannerReply {
        let clock = ContinuousClock()
        let start = clock.now
        let reply = await answer(r)
        let left = pause - (clock.now - start)
        if left > .zero { try? await Task.sleep(for: left) }
        return reply
    }

    // MARK: Helpers

    private static let badge: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "EEE, d MMM"; return f
    }()
    private static let clockF: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "h:mm a"; return f
    }()
    private func dateBadge(_ d: Date) -> String { Self.badge.string(from: d) }
    private func time(_ d: Date) -> String { Self.clockF.string(from: d) }
    private func rupees(_ n: Int) -> String { Fmt.rupees(n) }
    private func city(_ c: String) -> String { CityCatalog.canonical(c) }
    private func same(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }

    /// The lowest price someone pays to get in, GST included, as the party page shows it.
    private func entry(_ e: Event) -> Int { PassGst.withGst(e.fromPrice) }
    private func day(_ e: Event) -> Date { PlannerSlots.cal.startOfDay(for: e.date) }

    private static let asks: Set<PlannerIntent> = [.find, .outfit, .crew, .night, .details]
    private static let first = ["What's on near me?", "Plan my whole night", "What do I wear?"]
    private static let urgent = [" collapsed ", " fainted ", " unconscious ", " not breathing ", " cant breathe ", " overdose ", " overdosed ", " ambulance ", " spiked ", " behosh ", " suicide ", " kill myself ", " hurt myself "]
    private static let drugs = ["mdma", "ecstasy", "molly", "lsd", "cocaine", "ketamine", "ganja", "charas", "weed", "drugs", "meth", "mephedrone"]

    // MARK: Answer

    private func answer(_ r: PlannerRequest) async -> PlannerReply {
        let model = await model()
        let t = now()
        let today = PlannerSlots.cal.startOfDay(for: t)
        let live = parties().filter { $0.date.addingTimeInterval(8 * 3600) > t }.sorted { $0.date < $1.date }
        let said = PlannerSlots.read(r.message, parties: live, today: today)
        let (guess, sure) = model.read(r.message)
        // Nothing recognisable, or a drugs guess without a drug in it, is not a reading.
        let read: PlannerIntent = (!model.knows(r.message) || guess == .drugs && sure <= 0.9) ? .other : guess
        let last = memory
        let w = plannerWords(r.message)
        let text = " \(w.joined(separator: " ")) "

        // Someone in trouble comes before anything the model thinks.
        if read == .unwell && sure > 0.55 || Self.urgent.contains(where: { text.contains($0) }) {
            return PlannerReply(reply: "If someone is hurt, unwell or unsafe, call 112 now. At a party, tell the nearest security or staff member and stay with them.")
        }
        if read == .drugs && sure > 0.9 || Self.drugs.contains(where: { text.contains(" \($0) ") }) {
            return PlannerReply(reply: "I can't help with drugs. I can find you a party, an outfit or people to go with.", suggestions: Self.first)
        }

        let short = w.count <= 6
        let lead = text.range(of: "^ (and|what about|how about|aur|or) ", options: .regularExpression) != nil
        let followUp = last != nil && short && (said.cheaper || said.another || lead)
        let facts = said.city != nil || !said.genres.isEmpty || said.days != nil
        let intent: PlannerIntent = {
            if !said.kinds.isEmpty && read != .night { return .outfit }
            // Just a city, a genre or a date: "pune", "techno tomorrow".
            if last == nil && facts && w.count <= 2 { return .find }
            if followUp && (sure < 0.75 || !Self.asks.contains(read)) { return last!.intent }
            if [.other, .help, .thanks].contains(read) && facts && sure < 0.8 { return last?.intent ?? .find }
            if sure >= 0.34 { return read }
            if facts || said.party != nil { return .find }
            if said.budget != nil || said.warm { return .outfit }
            return .other
        }()
        // What was said earlier still counts until something new replaces it.
        var slots = said
        if let last, followUp || ([.outfit, .crew, .details].contains(intent) && !last.parties.isEmpty) {
            slots.city = said.city ?? last.slots.city
            slots.genres = !said.genres.isEmpty ? said.genres : ((said.city != nil && followUp) ? [] : last.slots.genres)
            slots.days = said.days ?? last.slots.days
            slots.budget = said.budget ?? ((followUp && intent == last.intent) ? last.slots.budget : nil)
            slots.kinds = !said.kinds.isEmpty ? said.kinds : (followUp ? last.slots.kinds : [])
        }

        switch intent {
        case .find: return find(live, slots, r, followUp ? last : nil)
        case .outfit: return outfit(live, slots, said, r, today, last, followUp)
        case .crew: return await crew(live, slots, said, r, last)
        case .night: return await night(live, slots, said, r, today, followUp ? last : nil)
        case .details: return details(live, slots, said, r, text, last)
        case .thanks: return PlannerReply(reply: "Have a good one. I'm here if you want to plan another night.")
        case .help: return PlannerReply(reply: "Hi, I'm Rave Bunny. Tell me your city, your music or a date and I'll find a party, something to wear and people to go with.", suggestions: Self.first)
        default: return PlannerReply(reply: "I only plan parties. Ask me what's on, what to wear or who to go with.", suggestions: Self.first)
        }
    }

    // MARK: Parties

    private struct Pick { let parties: [Event]; let line: String }

    /// Picks up to `max` parties and says honestly what had to give when nothing matched everything.
    private func pick(_ live: [Event], _ s: PlannerSlotValues, _ r: PlannerRequest, _ maxCount: Int, skip: Set<String> = []) -> Pick {
        let c: String? = s.city ?? (r.city.isEmpty ? nil : city(r.city))
        let from = live.filter { !skip.contains($0.id) }
        if live.isEmpty { return Pick(parties: [], line: "There's nothing on the calendar right now. New parties show up in the Party tab.") }
        if from.isEmpty { return Pick(parties: [], line: "That's everything on the calendar for now.") }
        func here(_ e: Event) -> Bool { c == nil || same(city(e.city), c!) }
        func music(_ e: Event) -> Bool { s.genres.isEmpty || e.genres.contains { g in s.genres.contains { same($0, g) } } }
        func then(_ e: Event) -> Bool { s.days == nil || s.days!.contains(day(e)) }
        func afford(_ e: Event) -> Bool { s.budget == nil || entry(e) <= s.budget! }
        func taste(_ e: Event) -> Int { e.genres.filter { g in r.genres.contains { same($0, g) } }.count }
        let order: (Event, Event) -> Bool = s.cheaper
            ? { ($0.fromPrice, $0.date) < ($1.fromPrice, $1.date) }
            : { taste($0) != taste($1) ? taste($0) > taste($1) : $0.date < $1.date }
        let what = s.genres.first.map { "\($0) party" } ?? "party"
        let place = c.map { " in \($0)" } ?? ""
        let date = s.days.map { " \($0.label)" } ?? ""
        let money = s.budget.map { " under \(rupees($0))" } ?? ""

        let all = from.filter { here($0) && music($0) && then($0) && afford($0) }.sorted(by: order)
        if let top = all.first {
            let liked = top.genres.first { g in r.genres.contains { same($0, g) } }
            let line: String
            if s.cheaper { line = "\(top.name) has the lowest entry\(place), from \(rupees(entry(top)))." }
            else if all.count == 1 { line = "There's one \(what)\(place)\(date)\(money): \(top.name), \(dateBadge(top.date))." }
            else if s.genres.isEmpty, let liked { line = "I'd go for \(top.name) on \(dateBadge(top.date)). It plays \(liked), which you like." }
            else { line = "There are \(all.count) \(s.genres.isEmpty ? "parties" : "\(s.genres[0]) parties")\(place)\(date)\(money). \(top.name) is first, on \(dateBadge(top.date))." }
            return Pick(parties: Array(all.prefix(maxCount)), line: line)
        }
        let missing = "No \(what)\(place)\(date)\(money)."
        // Loosen one thing at a time: the date, then the music, then the price, then the city.
        let local = from.filter(here)
        if let e = local.filter({ music($0) && afford($0) }).min(by: { $0.date < $1.date }) {
            return Pick(parties: [e], line: "\(missing) The next one is \(e.name), \(dateBadge(e.date)).")
        }
        if let e = local.filter({ then($0) && afford($0) }).min(by: { $0.date < $1.date }) {
            return Pick(parties: [e], line: "\(missing) \(e.name) plays \(e.genres.first ?? "other music") on \(dateBadge(e.date)).")
        }
        if let e = local.min(by: { $0.date < $1.date }) {
            return Pick(parties: [e], line: "\(missing) \(e.name) is on \(dateBadge(e.date)), from \(rupees(entry(e))).")
        }
        var pool = from.filter { music($0) && then($0) }
        if pool.isEmpty { pool = from.filter(music) }
        if pool.isEmpty { pool = from }
        let dist: (Event) -> Int = { e in c.flatMap { PlannerSlots.kmBetween($0, e.city) } ?? 5000 }
        let near = pool.min { (dist($0), $0.date) < (dist($1), $1.date) }!
        let close = c.flatMap { PlannerSlots.kmBetween($0, near.city) } != nil
        return Pick(parties: [near], line: "\(missing) \(close ? "The closest is" : "The next one is") \(near.name) in \(city(near.city)), \(dateBadge(near.date)).")
    }

    private func find(_ live: [Event], _ s: PlannerSlotValues, _ r: PlannerRequest, _ last: Memory?) -> PlannerReply {
        let named = s.party.flatMap { canonicalWord($0) == nil ? $0 : nil }
        let skip = (s.another && last != nil) ? last!.seen : []
        let p = named.map { Pick(parties: [$0], line: "\($0.name) is on \(dateBadge($0.date)) in \(city($0.city)).") } ?? pick(live, s, r, 3, skip: skip)
        memory = Memory(intent: .find, slots: s, parties: p.parties.isEmpty ? (last?.parties ?? []) : p.parties,
                        seen: skip.union(p.parties.map(\.id)))
        var chips = ["What do I wear?"]
        if !p.parties.isEmpty {
            chips.append("Find me a crew")
            if live.count > skip.count + p.parties.count { chips.append("Something else") }
        }
        return PlannerReply(reply: p.line, partyIds: p.parties.map(\.id), suggestions: chips)
    }

    /// The city in a name like "Pune Party", which reads as a place more than a title.
    private func canonicalWord(_ e: Event) -> String? {
        let w = plannerWords(e.name)
        guard w.count == 2, w[1] == "party", same(city(w[0]), city(e.city)) else { return nil }
        return w[0]
    }

    /// The party a question is about: named, then the last one shown, then the best pick.
    private func about(_ live: [Event], _ s: PlannerSlotValues, _ said: PlannerSlotValues, _ r: PlannerRequest, _ last: Memory?) -> Event? {
        let moved = said.city != nil || !said.genres.isEmpty || said.days != nil
        if let p = s.party { return p }
        if !moved, let p = last?.parties.first(where: { p in live.contains { $0.id == p.id } }) { return p }
        return pick(live, s, r, 1).parties.first
    }

    // MARK: Clothes

    private struct Look { let items: [Product]; let line: String }

    private func look(_ s: PlannerSlotValues, _ party: Event?, _ genre: String?, _ cityName: String?, _ today: Date,
                      skip: Set<String> = [], under: Int? = nil, named: Bool = true) -> Look {
        // SIN-1 is filed under accessories but is not something to wear.
        var seenNames = Set<String>()
        let all = shop().filter { $0.id != "sin-1" && seenNames.insert($0.name).inserted }
        let month = PlannerSlots.cal.component(.month, from: party.map(day) ?? today)
        let cold = s.warm || ([11, 12, 1, 2].contains(month) && cityName.map { PlannerSlots.coldCities.contains(city($0)) } == true)
        let items = all.filter { !skip.contains($0.id) && (under == nil || $0.price < under!) }

        if !s.kinds.isEmpty {
            let kind = items.filter { s.kinds.contains($0.category) }.sorted { $0.price < $1.price }
            let fit = kind.filter { s.budget == nil || $0.price <= s.budget! }
            if !fit.isEmpty { return Look(items: Array(fit.prefix(3)), line: fit.count == 1 ? "This one is in the shop now." : "These are in the shop now, lowest price first.") }
            if let k = kind.first { return Look(items: [k], line: "Nothing under \(rupees(s.budget ?? 0)). The lowest is \(k.name) at \(rupees(k.price)).") }
            if !all.contains(where: { s.kinds.contains($0.category) }) { return Look(items: [], line: "The shop doesn't have that right now.") }
        }
        let dark = ["Techno", "Industrial", "Melodic Techno", "Minimal"].contains(genre ?? "")
        let bass = ["Drum & Bass", "Bass"].contains(genre ?? "")
        let order: [String] = cold ? ["JACKETS", "HOODIES", "BOTTOMS", "HEADWEAR", "T-SHIRTS", "ACCESSORIES"]
            : dark ? ["BOTTOMS", "T-SHIRTS", "ACCESSORIES", "HEADWEAR", "HOODIES", "JACKETS"]
            : bass ? ["HOODIES", "BOTTOMS", "HEADWEAR", "T-SHIRTS", "ACCESSORIES", "JACKETS"]
            : ["T-SHIRTS", "BOTTOMS", "HEADWEAR", "ACCESSORIES", "HOODIES", "JACKETS"]
        // One item per kind, three at most, and the whole look stays inside the budget.
        var out: [Product] = []
        var total = 0
        for kind in order {
            if out.count == 3 { break }
            if kind == "HOODIES" && out.contains(where: { $0.category == "JACKETS" }) { continue }
            let left = s.budget.map { $0 - total }
            guard let p = items.filter({ $0.category == kind && (left == nil || $0.price <= left!) }).min(by: { $0.price < $1.price }) else { continue }
            out.append(p); total += p.price
        }
        if out.isEmpty {
            guard let lowest = all.min(by: { $0.price < $1.price }) else { return Look(items: [], line: "The shop is empty right now.") }
            return Look(items: [lowest], line: s.budget != nil
                ? "Nothing fits \(rupees(s.budget!)). The lowest price is \(lowest.name) at \(rupees(lowest.price))."
                : "\(lowest.name) is the lowest price in the shop, at \(rupees(lowest.price)).")
        }
        let whereText = (party != nil && named) ? " for \(party!.name)" : ""
        let why: String
        if cold && !s.warm, let cityName { why = "It gets cold in \(city(cityName)) at this time of year, so start with a layer\(whereText)." }
        else if cold { why = "These will keep you warm\(whereText)." }
        else if dark { why = "Keep it dark and easy to move in\(whereText)." }
        else if bass { why = "Go loose\(whereText). You'll be moving." }
        else { why = "Keep it light\(whereText)." }
        let sum = out.count > 1 ? " All \(out.count == 2 ? "two" : "three") come to \(rupees(total))." : " \(out[0].name) is \(rupees(total))."
        return Look(items: out, line: why + sum)
    }

    private func outfit(_ live: [Event], _ s: PlannerSlotValues, _ said: PlannerSlotValues, _ r: PlannerRequest, _ today: Date,
                        _ last: Memory?, _ followUp: Bool) -> PlannerReply {
        // Only dress for a party that was named or just shown. Nothing is guessed.
        let party = said.party ?? ((said.city == nil && said.genres.isEmpty) ? last?.parties.first : nil)
        let before = last?.products ?? []
        let cheaper = said.cheaper && followUp && !before.isEmpty
        let skip = (said.another && followUp) ? (last?.seen ?? []) : []
        let cityName = party?.city ?? said.city ?? (r.city.isEmpty ? nil : r.city)
        var kindless = s
        if said.cheaper && !cheaper && s.kinds.isEmpty { kindless.budget = s.budget ?? 5000 }
        var slots = kindless
        if cheaper && s.kinds.isEmpty { slots = s; slots.warm = false; slots.budget = before.reduce(0) { $0 + $1.price } - 1 }
        let l = look(slots, party, s.genres.first ?? party?.genres.first, cheaper ? nil : cityName, today, skip: skip,
                     under: (cheaper && !s.kinds.isEmpty) ? before.map(\.price).min() : nil)
        memory = Memory(intent: .outfit, slots: s, parties: party.map { [$0] } ?? (last?.parties ?? []), products: l.items,
                        seen: skip.union(l.items.map(\.id)))
        var chips: [String] = []
        if !l.items.isEmpty { chips.append("Something cheaper") }
        if !s.warm { chips.append("Something warm") }
        chips.append(party == nil ? "What's on near me?" : "Find me a crew")
        return PlannerReply(reply: l.line, productIds: l.items.map(\.id), suggestions: chips)
    }

    // MARK: Crews

    private func crewLine(_ party: Event, named: Bool = true) async -> ([PlannerCrew], String) {
        let whereText = named ? " for \(party.name)" : ""
        guard let open = await crews(party.id)?.filter({ $0.members < $0.maxMembers }) else {
            return ([], "I couldn't check crews just now. Tap Crews on the party to try again.")
        }
        if open.isEmpty { return ([], "No open crew\(whereText) yet. Tap Crews to start one.") }
        return (Array(open.prefix(3)), open.count == 1 ? "One crew is open\(whereText)." : "\(open.count) crews are open\(whereText).")
    }

    private func crew(_ live: [Event], _ s: PlannerSlotValues, _ said: PlannerSlotValues, _ r: PlannerRequest, _ last: Memory?) async -> PlannerReply {
        guard let party = about(live, s, said, r, last) else {
            return PlannerReply(reply: "Crews form around parties, and there's nothing on the calendar right now.")
        }
        let (open, line) = await crewLine(party)
        memory = Memory(intent: .crew, slots: s, parties: [party], seen: [party.id])
        return PlannerReply(reply: line, partyIds: [party.id], crews: open, suggestions: ["What do I wear?", "When does it start?"])
    }

    // MARK: The whole night

    private func night(_ live: [Event], _ s: PlannerSlotValues, _ said: PlannerSlotValues, _ r: PlannerRequest, _ today: Date, _ last: Memory?) async -> PlannerReply {
        let skip = (said.another && last != nil) ? last!.seen : []
        // "Cheaper" keeps the party unless there is a lower entry price, and always lowers the outfit.
        let before = (last?.products ?? []).reduce(0) { $0 + $1.price }
        let cheaper = said.cheaper && before > 0
        var noBudget = s; noBudget.budget = nil
        let p = s.party.map { Pick(parties: [$0], line: "\($0.name) is on \(dateBadge($0.date)).") } ?? pick(live, noBudget, r, 1, skip: skip)
        guard let party = p.parties.first else { return PlannerReply(reply: p.line, suggestions: ["What do I wear?"]) }
        var slots = s
        slots.budget = cheaper ? before - 1 : s.budget.map { max($0 - entry(party), 1) }
        let l = look(slots, party, party.genres.first, cheaper ? nil : party.city, today, named: false)
        let (open, crewText) = await crewLine(party, named: false)
        memory = Memory(intent: .night, slots: s, parties: [party], products: l.items, seen: skip.union([party.id]))
        return PlannerReply(reply: "\(p.line) \(l.line) \(crewText)", partyIds: [party.id], productIds: l.items.map(\.id), crews: open,
                            suggestions: ["When does it start?", "Something cheaper", "Something else"])
    }

    // MARK: Questions about one party

    private func details(_ live: [Event], _ s: PlannerSlotValues, _ said: PlannerSlotValues, _ r: PlannerRequest, _ text: String, _ last: Memory?) -> PlannerReply {
        guard let e = about(live, s, said, r, last) else { return PlannerReply(reply: "There's nothing on the calendar right now.") }
        func asks(_ w: String...) -> Bool { w.contains { text.contains(" \($0) ") } }
        let start = time(e.date)
        var placeParts = [e.venue]
        if !placeParts.contains(city(e.city)) { placeParts.append(city(e.city)) }
        let place = placeParts.joined(separator: ", ")
        let price = e.fromPrice > 0 ? "Entry starts at \(rupees(entry(e)))" : "The price isn't listed yet"
        let line: String
        if asks("playing", "dj", "djs", "lineup", "artist", "artists") {
            var names: [String] = []
            for a in e.lineup.map(\.artist) where !names.contains(a) { names.append(a) }
            line = names.isEmpty ? "The lineup for \(e.name) isn't announced yet." : "\(e.name) has \(names.joined(separator: ", "))."
        } else if asks("price", "cost", "much", "fee", "ticket", "tickets", "pass", "passes", "vip", "kitne", "kitni") && !asks("baje") {
            line = e.passes.isEmpty ? "\(price) for \(e.name)."
                : "\(e.name): \(e.passes.map { "\($0.name) \(rupees(PassGst.withGst($0.price)))" }.joined(separator: ", "))."
        } else if asks("where", "venue", "address", "kahan", "kaha", "location") {
            line = "\(e.name) is at \(place). The party page has the full address if the organiser has added it."
        } else if asks("music", "genre", "genres") {
            line = "\(e.name) plays \(e.genres.isEmpty ? "music the organiser hasn't listed yet" : e.genres.joined(separator: ", "))."
        } else if asks("when", "time", "start", "starts", "end", "ends", "late", "baje", "kab", "doors", "until") {
            line = "\(e.name) starts at \(start) on \(dateBadge(e.date))\(e.endTimeText.map { " and ends at \($0)" } ?? "")."
        } else {
            line = "\(e.name) is on \(dateBadge(e.date)) at \(start), \(place). \(price)."
        }
        memory = Memory(intent: .details, slots: s, parties: [e], seen: [e.id])
        return PlannerReply(reply: line, partyIds: [e.id], suggestions: ["What do I wear?", "Find me a crew"])
    }
}
