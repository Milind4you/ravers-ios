//
//  OfflineMeshMedia.swift
//  Photos and voice notes over the mesh shared with Android. The twin of Android MeshMedia.kt, specified in
//  docs/offline-mesh-protocol.md section 9; change both together.
//
//  The message itself says which file belongs to it. Phones that want the file ask one neighbour at a time for a few
//  missing pieces ("want" packets), so a lost piece is asked for again and nothing is sent twice for no reason. A
//  phone that doesn't have the file asks its own neighbours and passes the pieces on without being able to read them.
//

import CryptoKit
import Foundation

/// How far a photo or voice note has come.
nonisolated struct OfflineMediaProgress: Equatable {
    var done: Int
    var total: Int
    var stalled = false
}

@MainActor
final class OfflineMeshMedia {
    private typealias P = OfflineGroupProtocol

    var links: () -> Set<String> = { [] }
    /// Packet type, hops, payload, link.
    var send: (UInt8, UInt8, [UInt8], String) -> Void = { _, _, _, _ in }
    /// The whole file when this phone has it: group, message id.
    var file: (UUID, UUID) -> Data? = { _, _ in nil }
    /// One sealed piece (group, id, index, total, plain), or nil when this phone isn't in the group.
    var seal: (UUID, UUID, Int, Int, [UInt8]) -> [UInt8]? = { _, _, _, _, _ in nil }
    var open: (OfflineGroupProtocol.Chunk) -> [UInt8]? = { _ in nil }
    var onDone: (UUID, UUID, Data) -> Void = { _, _, _ in }
    var onChange: () -> Void = {}
    var now: () -> Date = { .now }

    /// Pieces asked for at once.
    static let batch = 8
    static let askAgain: TimeInterval = 6, slowAsk: TimeInterval = 30, resend: TimeInterval = 5, stalledAfter: TimeInterval = 60
    private static let waiterLasts: TimeInterval = 60
    private static let maxRelayed = 32, maxRelayedBytes = 4_000_000

    private struct Waiter { var mask: UInt64; var ttl: UInt8; var at: Date }
    private struct Handed: Hashable { var link: String; var id: UUID; var index: Int }

    private final class Item {
        let group: UUID, id: UUID, total: Int
        /// Set when this phone wants the file for itself.
        var sha: [UInt8]?
        var size = 0
        var sealed: [Int: [UInt8]] = [:]
        var plain: [Int: [UInt8]] = [:]
        /// Phones that asked me for pieces I don't have yet.
        var waiters: [String: Waiter] = [:]
        var from: Set<String> = [], bad: Set<String> = []
        var link: String?
        var asked: UInt64 = 0, everAsked: UInt64 = 0
        var askedAt = Date.distantPast, progressAt: Date, touched: Date
        /// Asks in a row that brought nothing.
        var quiet = 0

        init(group: UUID, id: UUID, total: Int, now: Date) {
            self.group = group; self.id = id; self.total = total; progressAt = now; touched = now
        }
        var wanted: Bool { sha != nil }
        var missing: UInt64 {
            OfflineMeshMedia.all(total) & ~(wanted ? Array(plain.keys) : Array(sealed.keys)).reduce(0) { $0 | 1 << UInt64($1) }
        }
        var active: Bool { wanted || !waiters.isEmpty }
    }

    private var items: [UUID: Item] = [:]
    /// Pieces handed out: when (so a repeated ask isn't answered twice at once) and which (my progress).
    private var handed: [Handed: Date] = [:]
    private struct Served { var mask: UInt64 = 0; var total: Int; var at: Date; var done: Int { mask.nonzeroBitCount } }
    private var served: [UUID: Served] = [:]
    private var loaded: (id: UUID, data: Data)?
    private var outgoing: [() -> Void] = []
    private var flushing = false

    // MARK: From the app

    /// Starts fetching a file named by a message that was checked.
    func want(group: UUID, id: UUID, sha: [UInt8], size: Int) {
        defer { flush() }
        guard (1...P.maxMediaBytes).contains(size), items[id]?.wanted != true else { return }
        let total = Self.chunks(size)
        let item: Item
        if let old = items[id], old.total == total, old.group == group { item = old } else { item = Item(group: group, id: id, total: total, now: now()) }
        items[id] = item
        item.sha = sha
        item.size = size
        item.progressAt = now()
        // Pieces passed on for others before the message itself got here.
        for (i, bytes) in item.sealed {
            if let plain = P.Chunk(bytes).flatMap(open), plain.count == Self.length(size, i) { item.plain[i] = plain } else { item.sealed[i] = nil }
        }
        if item.missing == 0 { finish(item) } else { ask(item) }
    }

    /// Starts again after it stopped: every phone in range is asked afresh.
    func retry(_ id: UUID) {
        defer { flush() }
        guard let item = items[id] else { return }
        item.bad = []; item.quiet = 0; item.link = nil; item.progressAt = now()
        ask(item)
    }

    func cancel(_ id: UUID) { items[id] = nil; served[id] = nil }

    func clear() { items = [:]; handed = [:]; served = [:]; loaded = nil }

    var isReceiving: Bool { items.values.contains { $0.wanted } }
    /// Pieces are still coming in.
    var isMoving: Bool { items.values.contains { $0.wanted && !$0.plain.isEmpty && now().timeIntervalSince($0.progressAt) < Self.stalledAfter } }

    /// A file this phone is fetching, or nil.
    func receiving(_ id: UUID) -> OfflineMediaProgress? {
        guard let i = items[id], i.wanted else { return nil }
        return .init(done: i.plain.count, total: i.total, stalled: now().timeIntervalSince(i.progressAt) >= Self.stalledAfter)
    }

    /// How much of my file other phones have taken, or nil when nobody has asked for it.
    func sending(_ id: UUID, size: Int) -> OfflineMediaProgress? {
        served[id].flatMap { s in
            s.total == Self.chunks(size)
                ? .init(done: s.done, total: s.total, stalled: s.done < s.total && now().timeIntervalSince(s.at) >= Self.stalledAfter) : nil
        }
    }

    // MARK: From the mesh

    func connected() {
        defer { flush() }
        for i in items.values where i.active && (i.link == nil || i.quiet > 0) { i.quiet = 0; ask(i) }
    }

    func disconnected(_ link: String) {
        defer { flush() }
        for i in items.values {
            i.waiters[link] = nil
            if i.link == link { i.link = nil; ask(i) }
        }
    }

    /// Call about once a second while the mesh runs, and whenever Bluetooth wakes the app.
    func tick() {
        defer { flush() }
        let t = now()
        handed = handed.filter { t.timeIntervalSince($0.value) < Self.resend }
        items = items.filter { t.timeIntervalSince($0.value.touched) <= Double(P.maxAgeMs) / 1000 }
        if served.values.contains(where: {
            let still = t.timeIntervalSince($0.at)
            return $0.done < $0.total && still >= Self.stalledAfter && still < Self.stalledAfter + 2
        }) { outgoing.append(onChange) }
        for i in items.values {
            i.waiters = i.waiters.filter { t.timeIntervalSince($0.value.at) <= Self.waiterLasts }
            guard i.active else { continue }
            let patience = i.quiet < 6 ? Self.askAgain : Self.slowAsk
            if i.link == nil || i.asked == 0 { if t.timeIntervalSince(i.askedAt) >= Self.askAgain { ask(i) } }
            else if t.timeIntervalSince(max(i.askedAt, i.progressAt)) >= patience { i.quiet += 1; ask(i, next: true) }
            let still = t.timeIntervalSince(i.progressAt)
            if i.wanted, still >= Self.stalledAfter, still < Self.stalledAfter + 2 { outgoing.append(onChange) }
        }
    }

    func received(type: UInt8, payload: [UInt8], ttl: UInt8, link: String) {
        defer { flush() }
        guard ttl >= 1, ttl <= P.maxTTL else { return }
        if type == P.wantType, let w = P.Want(payload) { asked(w, ttl: ttl, link: link) }
        if type == P.chunkType, let c = P.Chunk(payload) { arrived(c, payload, link: link) }
    }

    private func asked(_ w: OfflineGroupProtocol.Want, ttl: UInt8, link: String) {
        if let whole = whole(w.group, w.id), Self.chunks(whole.count) == w.total {
            var any = false
            for i in Self.bits(w.mask) where !recently(link, w.id, i) {
                let from = i * P.chunkBytes
                guard let piece = seal(w.group, w.id, i, w.total, Array(whole[from..<from + Self.length(whole.count, i)])) else { return }
                hand(piece, to: link, id: w.id, index: i, total: w.total)
                any = true
            }
            if any { outgoing.append(onChange) }
            return
        }
        if items[w.id] == nil {
            guard ttl >= 2, items.values.filter({ !$0.wanted }).count < Self.maxRelayed || dropOldest() else { return }
            items[w.id] = Item(group: w.group, id: w.id, total: w.total, now: now())
        }
        guard let item = items[w.id], item.total == w.total, item.group == w.group else { return }
        item.touched = now()
        var rest: UInt64 = 0
        for i in Self.bits(w.mask) {
            if let have = item.sealed[i] { if !recently(link, w.id, i) { hand(have, to: link, id: w.id, index: i, total: w.total) } }
            else { rest |= 1 << UInt64(i) }
        }
        guard rest != 0, ttl >= 2 else { return }
        item.waiters[link] = Waiter(mask: rest, ttl: ttl, at: now())
        if item.asked & item.missing == 0 { ask(item) }
    }

    private func arrived(_ c: OfflineGroupProtocol.Chunk, _ payload: [UInt8], link: String) {
        let bit: UInt64 = 1 << UInt64(c.index)
        guard let item = items[c.id], item.total == c.total, item.group == c.group,
              item.everAsked & bit != 0, item.missing & bit != 0 else { return }
        if item.wanted {
            guard let plain = open(c), plain.count == Self.length(item.size, c.index) else { item.bad.insert(link); return }
            item.plain[c.index] = plain
        }
        item.sealed[c.index] = payload
        item.from.insert(link)
        item.quiet = 0
        item.progressAt = now()
        item.touched = item.progressAt
        for (to, w) in item.waiters where w.mask & bit != 0 && to != link && !recently(to, c.id, c.index) {
            hand(payload, to: to, id: c.id, index: c.index, total: c.total)
        }
        if item.wanted { outgoing.append(onChange) } else {
            while relayedBytes > Self.maxRelayedBytes, dropOldest(except: item) {}
        }
        if item.wanted, item.missing == 0 { finish(item) } else if item.asked & item.missing == 0 { ask(item) }
    }

    // MARK: Inside

    private func finish(_ item: Item) {
        let data = Data((0..<item.total).flatMap { item.plain[$0] ?? [] })
        if data.count == item.size, Array(SHA256.hash(data: data)) == item.sha {
            items[item.id] = nil
            outgoing.append { [self] in onDone(item.group, item.id, data); onChange() }
            return
        }
        // Someone in the group sent wrong pieces: start over with other phones.
        item.plain = [:]; item.sealed = [:]
        item.bad.formUnion(item.from)
        item.from = []
        ask(item, next: true)
    }

    private func ask(_ item: Item, next: Bool = false) {
        item.asked = 0
        let goal = item.missing & (item.wanted ? .max : item.waiters.values.reduce(0) { $0 | $1.mask })
        guard goal != 0 else { return }
        let hops = item.wanted ? P.maxTTL : (item.waiters.values.map(\.ttl).max() ?? 1) - 1
        let able = links().filter { !item.bad.contains($0) && (item.wanted || item.waiters[$0] == nil) }.sorted()
        guard hops >= 1, let first = able.first else { item.link = nil; return }
        let link: String
        if let now = item.link, able.contains(now), !next { link = now } else {
            link = able.first { l in item.link.map { l > $0 } ?? false } ?? first
        }
        let mask = Self.bits(goal).prefix(Self.batch).reduce(UInt64(0)) { $0 | 1 << UInt64($1) }
        item.link = link
        item.asked = mask
        item.everAsked |= mask
        item.askedAt = now()
        let payload = P.Want(group: item.group, id: item.id, total: item.total, mask: mask).encoded()
        outgoing.append { [self] in send(P.wantType, hops, payload, link) }
    }

    private func recently(_ link: String, _ id: UUID, _ index: Int) -> Bool {
        handed[Handed(link: link, id: id, index: index)].map { now().timeIntervalSince($0) < Self.resend } ?? false
    }

    private func hand(_ piece: [UInt8], to link: String, id: UUID, index: Int, total: Int) {
        handed[Handed(link: link, id: id, index: index)] = now()
        var s = served[id].flatMap { $0.total == total ? $0 : nil } ?? Served(total: total, at: now())
        s.mask |= 1 << UInt64(index)
        s.at = now()
        served[id] = s
        outgoing.append { [self] in send(P.chunkType, 1, piece, link) }
    }

    private func whole(_ group: UUID, _ id: UUID) -> Data? {
        if let loaded, loaded.id == id { return loaded.data }
        guard let data = file(group, id), (1...P.maxMediaBytes).contains(data.count) else { return nil }
        loaded = (id, data)
        return data
    }

    private var relayedBytes: Int { items.values.filter { !$0.wanted }.reduce(0) { $0 + $1.sealed.values.reduce(0) { $0 + $1.count } } }

    private func dropOldest(except: Item? = nil) -> Bool {
        guard let old = items.values.filter({ !$0.wanted && $0 !== except }).min(by: { $0.touched < $1.touched }) else { return false }
        items[old.id] = nil
        return true
    }

    /// Sends and calls back only after the state has settled, in order.
    private func flush() {
        guard !flushing else { return }
        flushing = true
        while !outgoing.isEmpty { outgoing.removeFirst()() }
        flushing = false
    }

    nonisolated static func chunks(_ size: Int) -> Int { (size + OfflineGroupProtocol.chunkBytes - 1) / OfflineGroupProtocol.chunkBytes }
    nonisolated private static func length(_ size: Int, _ index: Int) -> Int {
        min(OfflineGroupProtocol.chunkBytes, size - index * OfflineGroupProtocol.chunkBytes)
    }
    nonisolated fileprivate static func all(_ total: Int) -> UInt64 { total >= 64 ? .max : (1 << UInt64(total)) - 1 }
    nonisolated private static func bits(_ mask: UInt64) -> [Int] { (0..<64).filter { mask & (1 << UInt64($0)) != 0 } }
}
