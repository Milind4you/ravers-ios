//
//  PlannerSlots.swift
//  Picks the city, music, dates, budget and clothes out of one message (Android PlannerSlots.kt).
//

import Foundation

/// Days someone asked about, with the words to say them back: "tonight", "on Fri 25 Dec".
struct PlannerDays {
    let from: Date
    let to: Date
    let label: String
    func contains(_ day: Date) -> Bool { day >= from && day <= to }
}

/// The facts picked out of one message. Nil or empty means it was not mentioned.
struct PlannerSlotValues {
    var city: String? = nil
    var genres: [String] = []
    var days: PlannerDays? = nil
    var budget: Int? = nil
    var kinds: Set<String> = []
    var party: Event? = nil
    var cheaper = false
    var another = false
    var warm = false
}

enum PlannerSlots {
    static var cal: Calendar { Calendar.current }

    private static let cityNames = (CityCatalog.popular.map(\.name) + CityCatalog.others).map { $0.lowercased() }
    private static let cityWords = ["delhi", "ncr", "gurgaon", "gurugram", "noida", "ghaziabad", "faridabad", "bombay", "thane", "bangalore", "calcutta", "madras",
        "secunderabad", "anjuna", "vagator", "panjim", "mohali", "cochin", "mysore", "mangalore", "pondicherry", "trivandrum", "vizag", "baroda", "banaras"]

    /// Common music names, as people type them, to the app's genre names.
    private static let genreWords: [(String, String)] = [
        ("melodic techno", "Melodic Techno"), ("melodic", "Melodic Techno"), ("drum and bass", "Drum & Bass"), ("drum n bass", "Drum & Bass"), ("dnb", "Drum & Bass"),
        ("jungle", "Drum & Bass"), ("hard techno", "Techno"), ("techno", "Techno"), ("industrial", "Industrial"), ("tech house", "House"), ("deep house", "House"),
        ("afro house", "House"), ("house", "House"), ("minimal", "Minimal"), ("psytrance", "Psytrance"), ("psy trance", "Psytrance"), ("psy", "Psytrance"), ("trance", "Psytrance"),
        ("bass", "Bass"),
    ]

    /// Words for clothes to the shop's category names.
    private static let kindWords: [(String, String)] = [
        ("t shirt", "T-SHIRTS"), ("tshirt", "T-SHIRTS"), ("tshirts", "T-SHIRTS"), ("tee", "T-SHIRTS"), ("tees", "T-SHIRTS"), ("shirt", "T-SHIRTS"), ("top", "T-SHIRTS"),
        ("hoodie", "HOODIES"), ("hoodies", "HOODIES"), ("hoody", "HOODIES"), ("sweatshirt", "HOODIES"), ("jacket", "JACKETS"), ("jackets", "JACKETS"), ("bomber", "JACKETS"), ("coat", "JACKETS"),
        ("cargo", "BOTTOMS"), ("cargos", "BOTTOMS"), ("pants", "BOTTOMS"), ("trousers", "BOTTOMS"), ("jeans", "BOTTOMS"), ("bottoms", "BOTTOMS"),
        ("cap", "HEADWEAR"), ("caps", "HEADWEAR"), ("hat", "HEADWEAR"), ("chain", "ACCESSORIES"), ("chains", "ACCESSORIES"), ("accessory", "ACCESSORIES"), ("accessories", "ACCESSORIES"), ("jewellery", "ACCESSORIES"),
        ("shoe", "SHOES"), ("shoes", "SHOES"), ("sneakers", "SHOES"), ("boots", "SHOES"),
    ]

    static func has(_ text: String, _ phrase: String) -> Bool { " \(text) ".contains(" \(phrase) ") }
    static func hasAny(_ text: String, _ phrases: String...) -> Bool { phrases.contains { has(text, $0) } }

    static func read(_ message: String, parties: [Event], today: Date) -> PlannerSlotValues {
        let list = plannerWords(message)
        let text = list.joined(separator: " ")
        let found = genreWords.filter { has(text, $0.0) }
        // "melodic techno" is one genre, so the shorter names inside it are dropped.
        let kept = found.filter { a in !found.contains { b in b.0 != a.0 && " \(b.0) ".contains(" \(a.0) ") } }
        var genres: [String] = []
        for g in kept.map(\.1) where !genres.contains(g) { genres.append(g) }
        return PlannerSlotValues(
            city: findCity(list, text),
            genres: genres,
            days: findDays(list, text, today),
            budget: findBudget(text),
            kinds: Set(kindWords.filter { has(text, $0.0) }.map(\.1)),
            party: findParty(text, parties),
            cheaper: hasAny(text, "cheaper", "cheapest", "cheap", "less expensive", "sasta", "sasti", "saste", "lower price", "too expensive", "mehenga", "mehnga"),
            another: hasAny(text, "something else", "anything else", "what else", "another", "another one", "other options", "different", "aur", "aur kuch", "more options", "after that"),
            warm: hasAny(text, "warm", "cold", "winter", "garam", "thand", "sardi", "open air", "outdoor")
        )
    }

    private static func findCity(_ list: [String], _ text: String) -> String? {
        let all = cityNames + cityWords
        if let hit = all.filter({ has(text, $0) }).max(by: { $0.count < $1.count }) { return CityCatalog.canonical(hit) }
        // One slip of the finger: "mumbia", "banglore".
        for w in list where w.count >= 5 {
            if let hit = all.first(where: { $0.count >= 5 && $0.first == w.first && oneTypo(w, $0) }) { return CityCatalog.canonical(hit) }
        }
        return nil
    }

    /// True when one letter is wrong, missing, extra or swapped with its neighbour.
    static func oneTypo(_ a: String, _ b: String) -> Bool {
        let a = Array(a), b = Array(b)
        if abs(a.count - b.count) > 1 { return false }
        var i = 0
        while i < a.count && i < b.count && a[i] == b[i] { i += 1 }
        let x = Array(a[i...]), y = Array(b[i...])
        if x.isEmpty || y.isEmpty { return true }
        let x1 = Array(x.dropFirst()), y1 = Array(y.dropFirst())
        return x1 == y1 || x1 == y || x == y1 ||
            (x.count > 1 && y.count > 1 && x[0] == y[1] && x[1] == y[0] && Array(x.dropFirst(2)) == Array(y.dropFirst(2)))
    }

    private static func findParty(_ text: String, _ parties: [Event]) -> Event? {
        parties.filter { let n = plannerWords($0.name).joined(separator: " "); return n.count >= 5 && has(text, n) }
            .max { $0.name.count < $1.name.count }
    }

    private static func firstMatch(_ pattern: String, _ text: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
    }

    private static func findBudget(_ text: String) -> Int? {
        guard let g = firstMatch("\\b(?:under|below|less than|within|upto|up to|max|budget|budget of|rs|inr|around|about|only)(?: rs| inr| of| is)* (\\d+)\\s?(k|thousand|hazar|hazaar)?\\b", text)
            ?? firstMatch("\\b(\\d+)\\s?(k|thousand|hazar|hazaar)\\b", text)
            ?? firstMatch("\\b(\\d{3,6})\\b(?= ?(?:rs|rupees|rupaye|bucks|inr|ke andar|se kam|tak|budget))()", text),
              let n = Int(g[1]) else { return nil }
        let value = g.count > 2 && !g[2].isEmpty ? n * 1000 : n
        return (100...1_000_000).contains(value) ? value : nil
    }

    private static let weekdays: [String: Int] = ["monday": 1, "tuesday": 2, "wednesday": 3, "thursday": 4, "friday": 5, "saturday": 6, "sunday": 7,
        "mon": 1, "tue": 2, "wed": 3, "thu": 4, "fri": 5, "sat": 6, "shukravar": 5, "shanivar": 6, "ravivar": 7]
    private static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]

    private static let labelFormat: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "EEE d MMM"; return f
    }()
    private static func label(_ d: Date) -> String { "on " + labelFormat.string(from: d) }

    /// ISO weekday: Monday 1 ... Sunday 7.
    static func isoWeekday(_ d: Date) -> Int { (cal.component(.weekday, from: d) + 5) % 7 + 1 }
    static func plus(_ d: Date, _ days: Int) -> Date { cal.date(byAdding: .day, value: days, to: d)! }
    private static func make(_ y: Int, _ m: Int, _ d: Int) -> Date? {
        let c = DateComponents(year: y, month: m, day: d)
        guard let date = cal.date(from: c), cal.component(.day, from: date) == d else { return nil }
        return date
    }

    private static func findDays(_ list: [String], _ text: String, _ today: Date) -> PlannerDays? {
        func one(_ d: Date, _ l: String? = nil) -> PlannerDays { PlannerDays(from: d, to: d, label: l ?? label(d)) }
        let year = cal.component(.year, from: today), month = cal.component(.month, from: today)
        // "25 dec", "25th of december", "dec 25"
        for (i, w) in list.enumerated() {
            guard let mi = months.firstIndex(where: { w == $0 || w == String($0.prefix(3)) || (w == "sept" && $0 == "september") }) else { continue }
            let m = mi + 1
            var near: [String] = []
            if i >= 1 { near.append(list[i - 1]) }
            if i >= 2, list[i - 1] == "of" { near.append(list[i - 2]) }
            if i + 1 < list.count { near.append(list[i + 1]) }
            let day = near.lazy.compactMap { s -> Int? in
                var t = s
                for suf in ["st", "nd", "rd", "th"] where t.hasSuffix(suf) { t = String(t.dropLast(2)); break }
                guard let n = Int(t), (1...31).contains(n) else { return nil }
                return n
            }.first
            guard let day else {
                // "may" and "march" are also plain words, so a month alone needs "in" before it.
                guard i >= 1, list[i - 1] == "in" else { continue }
                let first = make(m < month ? year + 1 : year, m, 1)!
                let last = plus(cal.date(byAdding: .month, value: 1, to: first)!, -1)
                return PlannerDays(from: max(first, today), to: last, label: "in " + w.prefix(1).uppercased() + w.dropFirst())
            }
            guard let date = make(year, m, day) else { continue }
            return one(date < today ? cal.date(byAdding: .year, value: 1, to: date)! : date)
        }
        let dayOfYear = cal.ordinality(of: .day, in: .year, for: today) ?? 2
        if hasAny(text, "new year", "new years", "nye", "new years eve") {
            let eve = dayOfYear <= 1 ? today : make(year, 12, 31)!
            return PlannerDays(from: eve, to: (eve == today && dayOfYear == 1) ? eve : plus(eve, 1), label: "for New Year")
        }
        if hasAny(text, "christmas", "xmas") {
            return PlannerDays(from: max(make(year, 12, 24)!, today), to: max(make(year, 12, 25)!, today), label: "for Christmas")
        }
        if hasAny(text, "tonight", "today", "aaj") { return one(today, "tonight") }
        if hasAny(text, "tomorrow", "tmrw", "kal") { return one(plus(today, 1), "tomorrow") }
        let dow = isoWeekday(today)
        let friday = plus(today, 5 - dow)
        if has(text, "next weekend") {
            var f = today >= friday ? plus(friday, 7) : friday
            if friday > today { f = plus(f, 7) }
            return PlannerDays(from: f, to: plus(f, 2), label: "next weekend")
        }
        if has(text, "weekend") { return PlannerDays(from: max(friday, today), to: plus(friday, 2), label: "this weekend") }
        if has(text, "next week") { let m = plus(today, 8 - dow); return PlannerDays(from: m, to: plus(m, 6), label: "next week") }
        if has(text, "this week") { return PlannerDays(from: today, to: plus(today, 7 - dow), label: "this week") }
        if has(text, "this month") {
            let days = cal.range(of: .day, in: .month, for: today)?.count ?? 30
            return PlannerDays(from: today, to: make(year, month, days)!, label: "this month")
        }
        if let d = list.lazy.compactMap({ weekdays[$0] }).first { return one(plus(today, (d - dow + 7) % 7)) }
        return nil
    }

    private static let places: [String: (Double, Double)] = [
        "Mumbai": (19.08, 72.88), "Delhi-NCR": (28.61, 77.21), "Bengaluru": (12.97, 77.59), "Hyderabad": (17.39, 78.49), "Pune": (18.52, 73.86),
        "Goa": (15.49, 73.83), "Chennai": (13.08, 80.27), "Kolkata": (22.57, 88.36), "Chandigarh": (30.73, 76.78), "Ahmedabad": (23.02, 72.57),
        "Jaipur": (26.91, 75.79), "Agra": (27.18, 78.01), "Indore": (22.72, 75.86), "Kochi": (9.93, 76.27), "Lucknow": (26.85, 80.95),
        "Nagpur": (21.15, 79.09), "Nashik": (20.0, 73.79), "Surat": (21.17, 72.83), "Dehradun": (30.32, 78.03), "Udaipur": (24.59, 73.71),
    ]

    /// Rough straight-line kilometres between two cities, or nil when one is not on the small map.
    static func kmBetween(_ a: String, _ b: String) -> Int? {
        guard let (lat1, lon1) = places[CityCatalog.canonical(a)], let (lat2, lon2) = places[CityCatalog.canonical(b)] else { return nil }
        return Int(hypot(lat1 - lat2, (lon1 - lon2) * cos((lat1 + lat2) / 2 * .pi / 180)) * 111)
    }

    /// Cities whose winter nights call for a layer.
    static let coldCities: Set<String> = ["Delhi-NCR", "Chandigarh", "Jaipur", "Agra", "Lucknow", "Dehradun", "Amritsar", "Ludhiana", "Shimla", "Manali", "Gangtok", "Shillong", "Rishikesh"]
}
