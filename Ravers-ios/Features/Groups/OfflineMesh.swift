//
//  OfflineMesh.swift
//  The Bluetooth mesh iPhone and Android share for group chat with no internet: packets, fragments,
//  duplicates, relaying (up to 7 hops) and 12 hour store and forward. Phones relay groups they aren't in;
//  they can't read them. The packet format is BitChat's, see docs/offline-mesh-protocol.md sections 3, 4 and 7.
//  The radio itself is OfflineMeshBluetooth.swift.
//

import Compression
import CryptoKit
import Foundation

/// One packet as it travels: group chat, Nearby Partner, and fragments of them.
nonisolated struct MeshPacket: Equatable {
    static let fragment: UInt8 = 0x20
    private static let maxPayload = 128 * 1024

    var type: UInt8
    var ttl: UInt8
    var timestampMs: Int64
    var sender: [UInt8]
    var payload: [UInt8]

    /// Version 1, broadcast, not compressed (the payload is encrypted, so it wouldn't shrink), no padding.
    func encoded() -> [UInt8] {
        [1, type, ttl] + UInt64(bitPattern: timestampMs).bigEndianBytes + [0x01] + UInt16(payload.count).bigEndianBytes
            + sender + [UInt8](repeating: 0xff, count: 8) + payload
    }

    init(type: UInt8, ttl: UInt8, timestampMs: Int64, sender: [UInt8], payload: [UInt8]) {
        self.type = type; self.ttl = ttl; self.timestampMs = timestampMs; self.sender = sender; self.payload = payload
    }

    /// Reads the bytes as they are, then without PKCS#7 padding.
    init?(_ bytes: [UInt8]) {
        if let p = Self.parse(bytes) { self = p; return }
        guard let pad = bytes.last, pad > 0, Int(pad) <= bytes.count, bytes.suffix(Int(pad)).allSatisfy({ $0 == pad }),
              let p = Self.parse(Array(bytes.dropLast(Int(pad)))) else { return nil }
        self = p
    }

    private static func parse(_ b: [UInt8]) -> MeshPacket? {
        guard b.count >= 22, b[0] == 1 || b[0] == 2 else { return nil }
        let v2 = b[0] == 2
        let sizeBytes = v2 ? 4 : 2
        var i = 12
        func take(_ n: Int) -> [UInt8]? {
            guard n >= 0, i + n <= b.count else { return nil }
            defer { i += n }
            return Array(b[i..<i + n])
        }
        let flags = b[11]
        guard let length = take(sizeBytes).map({ Int($0.bigEndianValue) }), length <= maxPayload, let sender = take(8) else { return nil }
        if flags & 0x01 != 0, take(8) == nil { return nil }
        if v2, flags & 0x08 != 0 {
            guard let hops = take(1), take(Int(hops[0]) * 8) != nil else { return nil }
        }
        guard var payload = take(length) else { return nil }
        if flags & 0x02 != 0, take(64) == nil { return nil }
        if flags & 0x04 != 0 {
            guard payload.count > sizeBytes else { return nil }
            let size = Int(Array(payload.prefix(sizeBytes)).bigEndianValue)
            guard (1...maxPayload).contains(size), let out = inflate(Array(payload.dropFirst(sizeBytes)), size: size) else { return nil }
            payload = out
        }
        return MeshPacket(type: b[1], ttl: b[2], timestampMs: Int64(bitPattern: Array(b[3..<11]).bigEndianValue),
                          sender: sender, payload: payload)
    }

    /// Raw DEFLATE to exactly `size` bytes; also accepts a zlib header.
    private static func inflate(_ data: [UInt8], size: Int) -> [UInt8]? {
        func run(_ input: [UInt8]) -> [UInt8]? {
            guard !input.isEmpty else { return nil }
            var out = [UInt8](repeating: 0, count: size + 1)   // one spare byte shows an under-declared size
            let n = compression_decode_buffer(&out, size + 1, input, input.count, nil, COMPRESSION_ZLIB)
            return n == size ? Array(out.prefix(size)) : nil
        }
        if data.count > 6, data[0] & 0x0f == 8, (Int(data[0]) << 8 | Int(data[1])) % 31 == 0,
           let out = run(Array(data[2..<data.count - 4])) { return out }
        return run(data)
    }

    /// Same for every relayed copy: TTL is left out.
    var id: Data { Data(SHA256.hash(data: [type] + sender + UInt64(bitPattern: timestampMs).bigEndianBytes + payload).prefix(16)) }

    /// The writes for one link: the packet itself, or fragments when it doesn't fit.
    /// `limit` is the most bytes that link takes in one write.
    func frames(limit: Int) -> [[UInt8]] {
        let whole = encoded()
        if whole.count <= min(512, limit) { return [whole] }
        let slice = min(469, limit - 43)   // 14 header + 8 sender + 8 recipient + 13 fragment header
        guard slice > 0 else { return [] }
        let set = (0..<8).map { _ in UInt8.random(in: .min ... .max) }
        let starts = Array(stride(from: 0, to: whole.count, by: slice))
        guard starts.count <= 10_000 else { return [] }
        return starts.enumerated().map { index, from in
            var part = self
            part.type = Self.fragment
            part.payload = set + UInt16(index).bigEndianBytes + UInt16(starts.count).bigEndianBytes + [type]
                + whole[from..<min(from + slice, whole.count)]
            return part.encoded()
        }
    }
}

/// Joins fragments back into packets, with limits so a stranger can't fill the memory.
nonisolated struct MeshFragments {
    private struct Parts { var total: Int; var type: UInt8; var startedMs: Int64; var lastMs: Int64; var bytes = 0; var parts: [Int: [UInt8]] = [:] }
    private static let maxSets = 64
    private static let maxBytes = 130 * 1024
    private var sets: [[UInt8]: Parts] = [:]

    mutating func add(_ p: MeshPacket, nowMs: Int64) -> MeshPacket? {
        sets = sets.filter { nowMs - $0.value.lastMs <= 30_000 && nowMs - $0.value.startedMs <= 300_000 }
        let b = p.payload
        guard b.count > 13 else { return nil }
        let id = Array(b[0..<8]), index = Int(b[8]) << 8 | Int(b[9]), total = Int(b[10]) << 8 | Int(b[11]), type = b[12]
        guard OfflineMesh.types.contains(type), (1...10_000).contains(total), index < total else { return nil }
        var set = sets[id] ?? Parts(total: total, type: type, startedMs: nowMs, lastMs: nowMs)
        guard sets[id] != nil || sets.count < Self.maxSets, set.total == total, set.type == type,
              set.parts[index] == nil, set.bytes + b.count - 13 <= Self.maxBytes else { return nil }
        set.parts[index] = Array(b[13...])
        set.bytes += b.count - 13
        set.lastMs = nowMs
        guard set.parts.count == total else { sets[id] = set; return nil }
        sets[id] = nil
        guard let whole = MeshPacket((0..<total).flatMap { set.parts[$0] ?? [] }), whole.type == type else { return nil }
        return whole
    }
}

/// The radio under the mesh. Links are one connected phone each, named by the radio.
@MainActor
protocol OfflineMeshRadio: AnyObject {
    var mesh: OfflineMesh? { get set }
    func start()
    func stop()
    /// The most bytes one write takes on this link.
    func limit(_ link: String) -> Int
    /// `media` waits until everything else has gone.
    func send(_ frames: [[UInt8]], on link: String, media: Bool)
    var access: OfflineRadioAccess { get }
    /// iOS had kept Bluetooth going for the app and handed it back.
    var restored: Bool { get }
    func background(_ on: Bool)
    func ask()
}

extension OfflineMeshRadio {
    var access: OfflineRadioAccess { .ready }
    var restored: Bool { false }
    func background(_ on: Bool) {}
    func ask() {}
}

nonisolated enum OfflineRadioAccess { case ready, notAllowed, off }

/// Nearby Partner on the same radio. Its packets go to one phone and are never kept or passed on.
@MainActor
protocol OfflineMeshNearby: AnyObject {
    func meshConnected(_ link: String)
    func meshDisconnected(_ link: String)
    func meshReceived(_ payload: [UInt8], _ link: String)
    /// About once a second.
    func meshTick()
}

@MainActor
final class OfflineMesh {
    /// A fresh group packet arrived (not yet decrypted): payload, packet time, hops left.
    var onPayload: (([UInt8], Int64, UInt8) -> Void)?
    var onPhonesChanged: (() -> Void)?
    /// Bluetooth woke the app.
    var onWake: (() -> Void)?
    var now: () -> Date = { .now }
    var inBackground = false { didSet { if oldValue != inBackground { radio?.background(inBackground) } } }
    var access: OfflineRadioAccess { radio?.access ?? .ready }
    var restored: Bool { radio?.restored ?? false }
    func askForBluetooth() { radio?.ask() }
    func accessChanged() { onPhonesChanged?() }

    /// Group chat is on. Nearby Partner can have the radio on without it.
    private(set) var isRunning = false
    /// The phones group chat can use now.
    var links: Set<String> { isRunning ? phones : [] }
    private var phones: Set<String> = []
    private weak var nearby: OfflineMeshNearby?
    private var nearbyOn = false

    /// Group messages, and pieces of files, requests for them and Nearby Partner, which go to one phone and are never
    /// relayed as they are.
    nonisolated static let types: Set<UInt8> = [OfflineGroupProtocol.packetType, OfflineGroupProtocol.chunkType,
                                                OfflineGroupProtocol.wantType, OfflineGroupProtocol.nearbyType]
    let media = OfflineMeshMedia()
    private var ticking: Task<Void, Never>?

    private static let maxStored = 1000
    /// Random per launch, so the mesh never shows the account.
    private let sender = (0..<8).map { _ in UInt8.random(in: .min ... .max) }
    private let radio: OfflineMeshRadio?
    private var fragments = MeshFragments()
    private var seen: [Data: Int64] = [:]
    private var stored: [(id: Data, packet: MeshPacket)] = []

    init(radio: OfflineMeshRadio?) {
        self.radio = radio
        radio?.mesh = self
        media.links = { [unowned self] in links }
        media.now = { [unowned self] in now() }
        media.send = { [unowned self] type, ttl, payload, link in
            guard isRunning, links.contains(link) else { return }
            transmit(MeshPacket(type: type, ttl: ttl, timestampMs: nowMs, sender: sender, payload: payload), on: link)
        }
    }

    private var nowMs: Int64 { Int64(now().timeIntervalSince1970 * 1000) }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        radioOn()
        guard !phones.isEmpty else { return }
        for link in phones { handOver(to: link) }
        onPhonesChanged?()
    }

    private func radioOn() {
        guard ticking == nil else { return }
        radio?.start()
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                self.tick()
            }
        }
    }

    private func tick() {
        if isRunning { media.tick() }
        guard nearbyOn else { return }
        if let nearby { nearby.meshTick() } else { stopNearby() }
    }

    private func radioOffIfUnused() {
        guard !isRunning, !nearbyOn else { return }
        ticking?.cancel()
        ticking = nil
        radio?.stop()
        phones = []
    }

    // MARK: Nearby Partner

    func startNearby(_ ear: OfflineMeshNearby) {
        nearby = ear
        nearbyOn = true
        radioOn()
        phones.forEach(ear.meshConnected)
    }

    func stopNearby() {
        guard nearbyOn else { return }
        nearbyOn = false
        nearby = nil
        radioOffIfUnused()
    }

    /// False when that phone is out of reach.
    func sendNearby(_ payload: [UInt8], _ link: String) -> Bool {
        guard nearbyOn, phones.contains(link), payload.count <= Int(UInt16.max) else { return false }
        transmit(MeshPacket(type: OfflineGroupProtocol.nearbyType, ttl: 1, timestampMs: nowMs, sender: sender, payload: payload), on: link)
        return true
    }

    func stop() {
        guard isRunning else { return }
        let gone = links
        isRunning = false
        radioOffIfUnused()
        gone.forEach(media.disconnected)
        onPhonesChanged?()
    }

    /// Sends a sealed envelope to every phone in range and keeps it for phones that arrive later.
    func send(_ envelope: [UInt8]) {
        let packet = MeshPacket(type: OfflineGroupProtocol.packetType, ttl: OfflineGroupProtocol.maxTTL,
                                timestampMs: nowMs, sender: sender, payload: envelope)
        seen[packet.id] = packet.timestampMs
        keep(packet)
        broadcast(packet, except: nil)
    }

    /// Signing out: nothing held for other phones stays behind.
    func forgetAll() {
        stored = []
        seen = [:]
        media.clear()
    }

    // MARK: From the radio

    func connected(_ link: String) {
        onWake?()
        guard isRunning || nearbyOn, phones.insert(link).inserted else { return }
        nearby?.meshConnected(link)
        guard isRunning else { return }
        handOver(to: link)
        onPhonesChanged?()
    }

    private func handOver(to link: String) {
        prune()
        for s in stored { transmit(s.packet, on: link) }
        media.connected()
    }

    func disconnected(_ link: String) {
        guard phones.remove(link) != nil else { return }
        nearby?.meshDisconnected(link)
        if isRunning { media.disconnected(link); onPhonesChanged?() }
    }

    func received(_ bytes: [UInt8], on link: String) {
        guard isRunning || nearbyOn, let raw = MeshPacket(bytes) else { return }
        let now = nowMs
        let packet: MeshPacket
        if raw.type == MeshPacket.fragment {
            guard let whole = fragments.add(raw, nowMs: now) else { return }
            packet = whole
        } else { packet = raw }
        guard Self.types.contains(packet.type), packet.ttl <= OfflineGroupProtocol.maxTTL,
              packet.timestampMs >= now - OfflineGroupProtocol.maxAgeMs,
              packet.timestampMs <= now + OfflineGroupProtocol.maxSkewMs else { return }
        if packet.type == OfflineGroupProtocol.nearbyType {
            if packet.ttl <= 1 { nearby?.meshReceived(packet.payload, link) }
            return
        }
        guard isRunning else { return }
        if packet.type != OfflineGroupProtocol.packetType {
            media.received(type: packet.type, payload: packet.payload, ttl: packet.ttl, link: link)
            return
        }
        prune()
        guard seen[packet.id] == nil else { return }
        seen[packet.id] = packet.timestampMs
        guard OfflineGroupProtocol.Envelope(packet.payload) != nil else { return }
        onPayload?(packet.payload, packet.timestampMs, packet.ttl)
        guard packet.ttl >= 2 else { return }
        var next = packet
        next.ttl -= 1
        keep(next)
        broadcast(next, except: link)
    }

    // MARK: -

    private func broadcast(_ packet: MeshPacket, except: String?) {
        guard isRunning else { return }
        for link in links where link != except { transmit(packet, on: link) }
    }

    private func transmit(_ packet: MeshPacket, on link: String) {
        guard let radio else { return }
        radio.send(packet.frames(limit: radio.limit(link)), on: link,
                   media: packet.type == OfflineGroupProtocol.chunkType || packet.type == OfflineGroupProtocol.nearbyType)
    }

    private func keep(_ packet: MeshPacket) {
        prune()
        stored.append((packet.id, packet))
        if stored.count > Self.maxStored { stored.removeFirst(stored.count - Self.maxStored) }
    }

    private func prune() {
        let oldest = nowMs - OfflineGroupProtocol.maxAgeMs
        stored.removeAll { $0.packet.timestampMs < oldest }
        seen = seen.filter { $0.value >= oldest - OfflineGroupProtocol.maxSkewMs }
        if seen.count > Self.maxStored * 4 {
            for (id, _) in seen.sorted(by: { $0.value < $1.value }).prefix(seen.count - Self.maxStored * 4) { seen[id] = nil }
        }
    }
}
