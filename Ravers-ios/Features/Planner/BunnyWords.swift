//
//  BunnyWords.swift
//  Turns a reply into the sounds Rave Bunny's own voice speaks (Android BunnyWords.kt).
//
//  The words come from Resources/Bunny/bunny_words.bin (hexgrad/misaki, Apache 2.0); names that are not in it are read
//  by simple letter rules. `bunny_speech.tsv` in both test folders keeps the two apps equal.
//

import Foundation

nonisolated struct BunnyWords: Sendable {
    /// Sorted lines of "word, tab, sounds" in UTF-8, searched in place because it has 170,000 words.
    let list: [UInt8]

    init?(packed: Data) {
        guard let raw = try? (packed as NSData).decompressed(using: .zlib) else { return nil }
        list = [UInt8](raw as Data)
    }

    /// The sounds of `text`, or an empty string when there is nothing it can read.
    func sounds(_ text: String) -> String {
        let tokens = Self.matches("[A-Za-z']+|[.,!?;:]", Self.spoken(text)).map { $0[0] }
        var out = ""
        for (i, t) in tokens.enumerated() {
            if Self.stops.contains(t.first!) {
                while out.hasSuffix(" ") { out.removeLast() }
                out += t + " "
                continue
            }
            var p = word(t)
            let next = i + 1 < tokens.count && !Self.stops.contains(tokens[i + 1].first!) ? word(tokens[i + 1]) : ""
            if let c = next.first(where: { $0 != "ˈ" && $0 != "ˌ" }), Self.vowels.contains(c) {
                if t.lowercased() == "the" { p = "ði" }
                if t.lowercased() == "to" { p = "tʊ" }
            }
            if !p.isEmpty { out += p + " " }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Dates, prices and times written out the way people say them.
    private static func spoken(_ text: String) -> String {
        var t = text.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: "%", with: " percent").replacingOccurrences(of: "+", with: " plus ").replacingOccurrences(of: "·", with: ",")
        t = replace("(?<=[0-9]),(?=[0-9])", t) { _ in "" }
        t = replace("₹\\s*([0-9]{1,9})(?![0-9])", t) { number(Int($0[1])!) + ($0[1] == "1" ? " rupee" : " rupees") }
        t = replace("\\b([0-9]{1,2}):([0-9]{2})\\b", t) { m in
            let minutes = Int(m[2])!
            return number(Int(m[1])!) + (minutes == 0 ? "" : (minutes < 10 ? " oh " : " ") + number(minutes))
        }
        t = replace("\\b112\\b", t) { _ in "one one two" }
        t = replace("[0-9]+", t) { m in
            " " + (m[0].count < 10 ? number(Int(m[0])!) : m[0].map { ones[$0.wholeNumberValue!] }.joined(separator: " ")) + " "
        }
        // "Wed, 23 Dec": the day and month in full, with no pause between them.
        t = replace("\\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun),", t) { $0[1] }
        return replace("\\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun|Jan|Feb|Mar|Apr|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec)\\b", t) { full[$0[0]]! }
    }

    private func word(_ raw: String) -> String {
        let w = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "'"))
        if w.isEmpty { return "" }
        if raw == "AM" { return "ˌAˈɛm" }
        if let found = find(w) { return found }
        if w.count == 1 || (raw == raw.uppercased() && w.count <= 3) || !w.contains(where: { "aeiouy".contains($0) }) {
            return w.compactMap { Self.letters[$0] }.joined()
        }
        let c = Array(w)
        func cut(_ n: Int, _ add: String = "") -> String { String(c.dropLast(n)) + add }
        if w.hasSuffix("'s") { return Self.plural(word(String(raw.dropLast(2)))) }
        if c.count > 3, w.hasSuffix("es"), "sxzh".contains(c[c.count - 3]), let p = find(cut(2)) { return Self.plural(p) }
        if c.count > 3, w.hasSuffix("s"), let p = find(cut(1)) { return Self.plural(p) }
        if c.count > 4, w.hasSuffix("ed"), let p = find(cut(2)) ?? find(cut(1)) ?? find(cut(3)), let end = p.last {
            return p + ("td".contains(end) ? "ᵻd" : "pkfθʃsʧ".contains(end) ? "t" : "d")
        }
        if c.count > 5, w.hasSuffix("ing"), let p = find(cut(3)) ?? find(cut(3, "e")) ?? find(cut(4)) { return p + "ɪŋ" }
        for i in stride(from: c.count - 4, through: 3, by: -1) {
            if let a = find(String(c[..<i])), let b = find(String(c[i...])) { return a + b.replacingOccurrences(of: "ˈ", with: "ˌ") }
        }
        return Self.byLetters(c)
    }

    private static func plural(_ p: String) -> String {
        guard let end = p.last else { return "z" }
        return p + ("szʃʒʧʤ".contains(end) ? "ᵻz" : "ptkfθ".contains(end) ? "s" : "z")
    }

    /// A name the list does not have: Kohra, Anyasa.
    private static func byLetters(_ name: [Character]) -> String {
        func vowel(_ c: Character) -> Bool { "aeiou".contains(c) }
        let w = name.count > 3 && name.last == "e" && !vowel(name[name.count - 2]) ? Array(name.dropLast()) : name
        var out: [Character] = []
        var i = 0
        while i < w.count {
            if i > 0, w[i] == w[i - 1], !vowel(w[i]) { i += 1; continue }
            if i == w.count - 1, w.count > 1, "aiyu".contains(w[i]) {
                out.append(w[i] == "a" ? "ə" : w[i] == "u" ? "u" : "i")
                break
            }
            guard let rule = rules.first(where: { w[i...].starts(with: $0.0) }) else { i += 1; continue }
            out += rule.1
            i += rule.0.count
        }
        if let v = out.firstIndex(where: { vowels.contains($0) }) { out.insert("ˈ", at: v) }
        return String(out)
    }

    /// Binary search over the lines of `list`.
    private func find(_ word: String) -> String? {
        let key = Array(word.utf8)
        let newline: UInt8 = 10, tab: UInt8 = 9
        return list.withUnsafeBufferPointer { b in
            var low = 0, high = b.count
            while low < high {
                var start = (low + high) / 2
                while start > low, b[start - 1] != newline { start -= 1 }
                var mid = start
                while b[mid] != tab { mid += 1 }
                var end = mid
                while end < b.count, b[end] != newline { end += 1 }
                let entry = b[start..<mid]
                if entry.elementsEqual(key) { return String(decoding: b[(mid + 1)..<end], as: UTF8.self) }
                if key.lexicographicallyPrecedes(entry) { high = start } else { low = end + 1 }
            }
            return nil
        }
    }

    // MARK: Shared pieces

    /// Sentences short enough to speak one by one, so the first is heard while the rest are being made.
    static func sentences(_ sounds: String) -> [String] {
        var out: [String] = []
        for s in replace("(?<=[.!?]) ", sounds, { _ in "\n" }).split(separator: "\n").map(String.init) {
            // Very short ones sound better with their neighbour.
            if let last = out.last, last.count < 30 || s.count < 30, last.count + s.count < longest { out[out.count - 1] = last + " " + s } else { out.append(s) }
        }
        return out.flatMap { s -> [String] in
            if s.count <= longest { return [s] }
            var parts = [""]
            for w in s.split(separator: " ") {
                if parts.last!.count + w.count < longest { parts[parts.count - 1] += (parts.last!.isEmpty ? "" : " ") + w } else { parts.append(String(w.prefix(longest))) }
            }
            return parts
        }
    }

    /// The numbers the voice file uses for each sound.
    static func ids(_ sounds: String) -> [Int64] { [0] + sounds.compactMap { soundIDs[$0] } + [0] }

    static func number(_ n: Int) -> String {
        if n < 20 { return ones[n] }
        if n < 100 { return tens[n / 10] + (n % 10 > 0 ? " " + ones[n % 10] : "") }
        let (size, name) = [(10_000_000, "crore"), (100_000, "lakh"), (1000, "thousand"), (100, "hundred")].first { n >= $0.0 }!
        return number(n / size) + " " + name + (n % size > 0 ? " " + number(n % size) : "")
    }

    private static func matches(_ pattern: String, _ text: String) -> [[String]] {
        let ns = text as NSString
        return try! NSRegularExpression(pattern: pattern).matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { ns.substring(with: m.range(at: $0)) }
        }
    }

    private static func replace(_ pattern: String, _ text: String, _ with: ([String]) -> String) -> String {
        let ns = text as NSString
        var out = "", at = 0
        for m in try! NSRegularExpression(pattern: pattern).matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: at, length: m.range.location - at))
            out += with((0..<m.numberOfRanges).map { ns.substring(with: m.range(at: $0)) })
            at = m.range.location + m.range.length
        }
        return out + ns.substring(from: at)
    }

    private static let longest = 300
    private static let stops = Set(".,!?;:")
    private static let vowels = Set("AIOQWYaeiouæɑɐɔəɚɛɜɪʊʌᵻ")
    private static let ones = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".components(separatedBy: " ")
    private static let tens = "_ _ twenty thirty forty fifty sixty seventy eighty ninety".components(separatedBy: " ")
    private static let full = [
        "Mon": "Monday", "Tue": "Tuesday", "Wed": "Wednesday", "Thu": "Thursday", "Fri": "Friday", "Sat": "Saturday", "Sun": "Sunday",
        "Jan": "January", "Feb": "February", "Mar": "March", "Apr": "April", "Jun": "June", "Jul": "July", "Aug": "August",
        "Sep": "September", "Sept": "September", "Oct": "October", "Nov": "November", "Dec": "December",
    ]
    private static let letters = Dictionary(uniqueKeysWithValues: zip("abcdefghijklmnopqrstuvwxyz",
        "ˈA bˈi sˈi dˈi ˈi ˈɛf ʤˈi ˈAʧ ˈI ʤˈA kˈA ˈɛl ˈɛm ˈɛn ˈO pˈi kjˈu ˈɑɹ ˈɛs tˈi jˈu vˈi dˈʌbᵊlju ˈɛks wˈI zˈi".components(separatedBy: " ")))
    private static let rules: [([Character], [Character])] = "tion=ʃən sch=ʃ tch=ʧ igh=I sh=ʃ ch=ʧ ph=f th=θ dh=d bh=b kh=k gh=ɡ jh=ʤ ck=k qu=kw ng=ŋ aa=ɑ ee=i oo=u ai=I ay=A au=W ou=u ow=O ea=i ei=A ey=A oa=O oy=Y oi=Y ie=i ar=ɑɹ er=əɹ ir=ɪɹ or=ɔɹ ur=ɜɹ a=ɑ b=b c=k d=d e=ɛ f=f g=ɡ h=h i=ɪ j=ʤ k=k l=l m=m n=n o=O p=p q=k r=ɹ s=s t=t u=ʊ v=v w=w x=ks y=j z=z"
        .components(separatedBy: " ").map { let r = $0.components(separatedBy: "="); return (Array(r[0]), Array(r[1])) }
    private static let soundIDs = Dictionary(uniqueKeysWithValues: zip(";:,.!? AIOSTWYᵊabcdefhijklmnopqrstuvwxyzɑɐæɔðʤəɛɜɡɪŋθɹɾʃʧʊʌʒʔˈˌᵻ", [
        1, 2, 3, 4, 5, 6, 16, 24, 25, 31, 35, 36, 39, 41, 42, 43, 44, 45, 46, 47, 48, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 70, 72, 76, 81, 82, 83, 86, 87, 92, 102, 112, 119, 123, 125, 131, 133, 135, 138, 147, 148, 156, 157, 177,
    ] as [Int64]))
}
