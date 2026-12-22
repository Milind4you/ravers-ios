//
//  NearbyChannel.swift
//  Nearby Partner's private link to each phone in Bluetooth range, iPhone or Android: fresh keys for every link,
//  then everything encrypted. The twin of Android's NearbyChannel.kt, specified in docs/offline-mesh-protocol.md
//  section 11; change both together.
//
//  It says nothing about who the other phone is: each side signs the `onOpen` proof with its account key
//  (NearbyIdentity.swift), and that signature can't be used on any other link.
//

import CryptoKit
import Foundation

@MainActor
final class NearbyChannel {
    /// The most one packet carries: a card with a small photo is well under it.
    static let maxBytes = 40_000
    static let retry: TimeInterval = 4
    static let retries = 5
    private static let maxLinks = 16
    private static let keyFrame: UInt8 = 1
    private static let dataFrame: UInt8 = 2

    private struct Session {
        let theirKey: [UInt8]
        let bind: Data
        let out: SymmetricKey
        let into: SymmetricKey
        var sent: UInt64 = 0
        var seen: UInt64 = 0
    }

    private struct Link {
        var mine: P256.KeyAgreement.PrivateKey
        var session: Session?
        var askedAt = Date.distantPast
        var asked = 0
        var myKey: [UInt8] { Array(mine.publicKey.x963Representation) }
    }

    private let write: ([UInt8], String) -> Bool
    /// Ready to talk. Called again when the other phone may have missed what was said first.
    private let onOpen: (_ link: String, _ proof: String) -> Void
    private let onData: (_ link: String, _ data: Data) -> Void
    private let onClosed: (_ link: String) -> Void
    private let newKey: () -> P256.KeyAgreement.PrivateKey
    private let clock: () -> Date
    private var links: [String: Link] = [:]
    private var on = false

    init(write: @escaping ([UInt8], String) -> Bool, onOpen: @escaping (String, String) -> Void, onData: @escaping (String, Data) -> Void,
         onClosed: @escaping (String) -> Void, newKey: @escaping () -> P256.KeyAgreement.PrivateKey = { .init() }, clock: @escaping () -> Date = { .now }) {
        self.write = write; self.onOpen = onOpen; self.onData = onData; self.onClosed = onClosed; self.newKey = newKey; self.clock = clock
    }

    func start(_ connected: [String] = []) {
        guard !on else { return }
        on = true
        connected.forEach(self.connected)
    }

    /// Tells the phones that stay in range (group chat may keep the link) with an empty message.
    func stop() {
        let open = links.filter { $0.value.session != nil }.keys
        for link in open { send(Data(), link) }
        on = false
        links = [:]
        open.forEach(onClosed)
    }

    func connected(_ link: String) {
        guard on, links[link] == nil, links.count < Self.maxLinks else { return }
        links[link] = Link(mine: newKey())
        ask(link)
    }

    func disconnected(_ link: String) {
        if links.removeValue(forKey: link)?.session != nil { onClosed(link) }
    }

    /// Call about once a second: a key that got no answer is sent a few more times.
    func tick() {
        guard on else { return }
        for (name, l) in links where l.session == nil && l.asked <= Self.retries && clock().timeIntervalSince(l.askedAt) >= Self.retry { ask(name) }
    }

    /// False when the other phone isn't ready or `data` doesn't fit one packet.
    @discardableResult
    func send(_ data: Data, _ link: String) -> Bool {
        guard var s = links[link]?.session, data.count <= Self.maxBytes else { return false }
        s.sent += 1
        links[link]?.session = s
        let count = s.sent.bigEndianBytes
        guard let nonce = try? AES.GCM.Nonce(data: [0, 0, 0, 0] + count),
              let box = try? AES.GCM.seal(data, using: s.out, nonce: nonce, authenticating: s.bind) else { return false }
        return write([Self.dataFrame] + count + Array(box.ciphertext) + Array(box.tag), link)
    }

    func received(_ payload: [UInt8], _ link: String) {
        guard on, let kind = payload.first else { return }
        if kind == Self.keyFrame, payload.count == 67 { keyArrived(wantsMine: payload[1] & 1 != 0, Array(payload[2...]), link) }
        if kind == Self.dataFrame { dataArrived(payload, link) }
    }

    // MARK: -

    private func ask(_ link: String) {
        guard let key = links[link]?.myKey else { return }
        links[link]?.asked += 1
        links[link]?.askedAt = clock()
        _ = write([Self.keyFrame, 1] + key, link)
    }

    private func keyArrived(wantsMine: Bool, _ theirs: [UInt8], _ link: String) {
        if links[link] == nil { connected(link) }
        guard var l = links[link], theirs != l.myKey else { return }
        if l.session?.theirKey != theirs {
            // Refuses a point that isn't on the curve.
            guard theirs.first == 4, let key = try? P256.KeyAgreement.PublicKey(x963Representation: theirs) else { return }
            // The other phone started again: never reuse my key with a second one of theirs.
            if l.session != nil {
                l.mine = newKey(); l.session = nil
                links[link] = l
                onClosed(link)
            }
            guard let made = Self.session(l.mine, l.myKey, theirs, key) else { return }
            l.session = made
            links[link] = l
        } else if !wantsMine { return }
        if wantsMine { _ = write([Self.keyFrame, 0] + l.myKey, link) }
        if let proof = l.session?.bind.base64EncodedString() { onOpen(link, proof) }
    }

    private func dataArrived(_ payload: [UInt8], _ link: String) {
        guard let s = links[link]?.session, payload.count >= 25, payload.count <= 25 + Self.maxBytes else { return }
        let count = Array(payload[1..<9])
        // Android counts in signed numbers.
        guard count.bigEndianValue > s.seen, count.bigEndianValue <= UInt64(Int64.max),
              let nonce = try? AES.GCM.Nonce(data: [0, 0, 0, 0] + count),
              let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: payload[9..<payload.count - 16], tag: payload.suffix(16)),
              let plain = try? AES.GCM.open(box, using: s.into, authenticating: s.bind) else { return }
        links[link]?.session?.seen = count.bigEndianValue
        if !plain.isEmpty { return onData(link, plain) }
        // They turned it off. It's their turn to ask, if they turn it on again.
        links[link] = Link(mine: newKey(), asked: Self.retries + 1)
        onClosed(link)
    }

    private static func session(_ mine: P256.KeyAgreement.PrivateKey, _ my: [UInt8], _ theirs: [UInt8], _ key: P256.KeyAgreement.PublicKey) -> Session? {
        guard let shared = try? mine.sharedSecretFromKeyAgreement(with: key) else { return nil }
        let iAmLow = my.lexicographicallyPrecedes(theirs)
        let bind = Data(SHA256.hash(data: Array("RVNEARBLE1".utf8) + (iAmLow ? my + theirs : theirs + my)))
        func derive(_ info: String) -> SymmetricKey {
            shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: bind, sharedInfo: Data(info.utf8), outputByteCount: 32)
        }
        let low = derive("rvnear lo"), high = derive("rvnear hi")
        return Session(theirKey: theirs, bind: bind, out: iAmLow ? low : high, into: iAmLow ? high : low)
    }
}
