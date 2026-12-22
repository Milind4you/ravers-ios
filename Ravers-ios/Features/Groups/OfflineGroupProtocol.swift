//
//  OfflineGroupProtocol.swift
//  Group messages over the Bluetooth mesh that iPhone and Android share: sealing, opening and the rules for
//  accepting one. Every byte is specified in docs/offline-mesh-protocol.md (the same file Android uses,
//  mesh/OfflineGroupProtocol.kt); change both together.
//

import CryptoKit
import Foundation

nonisolated enum OfflineGroupProtocol {
    static let packetType: UInt8 = 0x25
    static let maxTTL: UInt8 = 7
    /// Store and forward window, and the oldest message a phone accepts.
    static let maxAgeMs: Int64 = 12 * 60 * 60 * 1000
    /// Allowed clock drift into the future.
    static let maxSkewMs: Int64 = 2 * 60 * 1000
    static let maxBodyBytes = 8000
    static let maxCharacters = 2000

    /// One sealed piece of a file, for the phone it is sent to.
    static let chunkType: UInt8 = 0x26
    /// "Send me these pieces".
    static let wantType: UInt8 = 0x27
    /// Nearby Partner (NearbyChannel.swift): for the phone at the other end of the link only.
    static let nearbyType: UInt8 = 0x2A
    static let chunkBytes = 4096
    static let maxChunks = 64
    /// Largest photo or voice note that goes over Bluetooth.
    static let maxMediaBytes = 150 * 1024
    static let maxVoiceMs = 61_000

    private static let aadPrefix = Array("RAVERS-GROUP-v1".utf8)
    private static let mediaPrefix = Array("RAVERS-MEDIA-v1".utf8)
    private static let sigPrefix = Array("RAVERS-GROUP-SIG-v1".utf8)

    struct Envelope {
        var group: UUID
        var epoch: UInt32
        var nonce: [UInt8]
        var ciphertext: [UInt8]   // with the 16-byte tag

        func encoded() -> [UInt8] {
            func field(_ type: UInt8, _ v: [UInt8]) -> [UInt8] { [type, UInt8(v.count >> 8), UInt8(v.count & 0xff)] + v }
            return field(1, group.bytes) + field(2, epoch.bigEndianBytes) + field(3, nonce) + field(4, ciphertext)
        }

        /// Nil unless each field appears exactly once with the right length and nothing else is there.
        init?(_ bytes: [UInt8]) {
            var fields: [UInt8: [UInt8]] = [:]
            var i = 0
            while i < bytes.count {
                guard i + 3 <= bytes.count else { return nil }
                let type = bytes[i], len = Int(bytes[i + 1]) << 8 | Int(bytes[i + 2])
                i += 3
                guard i + len <= bytes.count, (1...4).contains(type), fields[type] == nil else { return nil }
                fields[type] = Array(bytes[i..<i + len])
                i += len
            }
            guard let g = fields[1], let group = UUID(bytes: g), let e = fields[2], e.count == 4,
                  let n = fields[3], n.count == 12, let c = fields[4], c.count >= 16 else { return nil }
            self.init(group: group, epoch: UInt32(e.bigEndianValue), nonce: n, ciphertext: c)
        }

        init(group: UUID, epoch: UInt32, nonce: [UInt8], ciphertext: [UInt8]) {
            self.group = group; self.epoch = epoch; self.nonce = nonce; self.ciphertext = ciphertext
        }
    }

    /// What a message carries besides its text. App versions that only know text pass the others on without showing them.
    enum Content: Equatable {
        case text
        /// Fetched piece by piece (OfflineMeshMedia).
        case photo(sha: [UInt8], size: Int)
        case voice(sha: [UInt8], size: Int, ms: Int)
        case sticker(String)
        /// In millionths of a degree.
        case location(lat: Int32, lng: Int32)

        var code: UInt8 {
            switch self { case .text: 0; case .photo: 1; case .voice: 2; case .sticker: 3; case .location: 4 }
        }

        var meta: [UInt8] {
            switch self {
            case .text: []
            case .photo(let sha, let size): sha + UInt32(size).bigEndianBytes
            case .voice(let sha, let size, let ms): sha + UInt32(size).bigEndianBytes + UInt32(ms).bigEndianBytes
            case .sticker(let id): Array(id.utf8)
            case .location(let lat, let lng): lat.bigEndianBytes + lng.bigEndianBytes
            }
        }

        /// Nil when the bytes don't describe something the app can show.
        init?(code: UInt8, meta m: [UInt8]) {
            func number(_ from: Int) -> Int { Int(Array(m[from..<from + 4]).bigEndianValue) }
            switch code {
            case 1 where m.count == 36, 2 where m.count == 40:
                let size = number(32)
                guard (1...OfflineGroupProtocol.maxMediaBytes).contains(size) else { return nil }
                if code == 1 { self = .photo(sha: Array(m[0..<32]), size: size); return }
                guard (1...OfflineGroupProtocol.maxVoiceMs).contains(number(36)) else { return nil }
                self = .voice(sha: Array(m[0..<32]), size: size, ms: number(36))
            case 3:
                guard (1...32).contains(m.count), m.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }) else { return nil }
                self = .sticker(String(decoding: m, as: UTF8.self))
            case 4 where m.count == 8:
                let lat = Int32(bitPattern: UInt32(number(0))), lng = Int32(bitPattern: UInt32(number(4)))
                guard (-90_000_000...90_000_000).contains(lat), (-180_000_000...180_000_000).contains(lng) else { return nil }
                self = .location(lat: lat, lng: lng)
            default: return nil
            }
        }
    }

    struct Message: Equatable {
        var id: UUID
        var sender: UUID
        var sentAtMs: Int64
        /// The sender's account Ed25519 key.
        var publicKey: [UInt8]
        var body: String
        var signature: [UInt8] = []
        var content: Content = .text

        /// Everything the signature covers in the plaintext.
        var unsigned: [UInt8] {
            let text = Array(body.utf8)
            let start: [UInt8] = content == .text ? [1] : [2, content.code]
            let common = start + id.bytes + sender.bytes + UInt64(bitPattern: sentAtMs).bigEndianBytes + publicKey
                + UInt16(text.count).bigEndianBytes + text
            let meta = content.meta
            return content == .text ? common : common + UInt16(meta.count).bigEndianBytes + meta
        }

        init(id: UUID, sender: UUID, sentAtMs: Int64, publicKey: [UInt8], body: String, signature: [UInt8] = [], content: Content = .text) {
            self.id = id; self.sender = sender; self.sentAtMs = sentAtMs; self.content = content
            self.publicKey = publicKey; self.body = body; self.signature = signature
        }

        init?(plaintext all: [UInt8]) {
            guard let version = all.first, version == 1 || version == 2, all.count > 2 else { return nil }
            let p = Array(all.dropFirst(version == 1 ? 1 : 2))
            let fixed = 16 + 16 + 8 + 32 + 2
            guard p.count >= fixed + 64, let id = UUID(bytes: Array(p[0..<16])), let sender = UUID(bytes: Array(p[16..<32])) else { return nil }
            let len = Int(p[72]) << 8 | Int(p[73])
            guard len <= OfflineGroupProtocol.maxBodyBytes, p.count >= fixed + len + 64,
                  let body = String(validating: p[fixed..<fixed + len], as: UTF8.self) else { return nil }
            var rest = Array(p[(fixed + len)...])
            var content = Content.text
            if version == 2 {
                guard rest.count >= 2 + 64 else { return nil }
                let size = Int(rest[0]) << 8 | Int(rest[1])
                guard rest.count == 2 + size + 64, let c = Content(code: all[1], meta: Array(rest[2..<2 + size])) else { return nil }
                content = c
                rest = Array(rest[(2 + size)...])
            }
            guard rest.count == 64 else { return nil }
            self.init(id: id, sender: sender, sentAtMs: Int64(bitPattern: Array(p[32..<40]).bigEndianValue),
                      publicKey: Array(p[40..<72]), body: body, signature: rest, content: content)
        }
    }

    private static func signingInput(_ m: Message, group: UUID, epoch: UInt32) -> Data {
        Data(sigPrefix + group.bytes + epoch.bigEndianBytes + m.unsigned)
    }

    private static func aad(_ group: UUID, _ epoch: UInt32) -> Data { Data(aadPrefix + group.bytes + epoch.bigEndianBytes) }

    static func sign(_ m: Message, group: UUID, epoch: UInt32, with key: Curve25519.Signing.PrivateKey) throws -> Message {
        var m = m
        m.publicKey = Array(key.publicKey.rawRepresentation)
        m.signature = Array(try key.signature(for: signingInput(m, group: group, epoch: epoch)))
        return m
    }

    static func verify(_ m: Message, group: UUID, epoch: UInt32) -> Bool {
        guard let key = try? Curve25519.Signing.PublicKey(rawRepresentation: m.publicKey) else { return false }
        return key.isValidSignature(m.signature, for: signingInput(m, group: group, epoch: epoch))
    }

    /// Encrypts a signed message with the group key. Returns the envelope bytes.
    static func seal(_ m: Message, group: UUID, epoch: UInt32, key: [UInt8], nonce: [UInt8]? = nil) throws -> [UInt8] {
        let n = try nonce.map { try AES.GCM.Nonce(data: $0) } ?? AES.GCM.Nonce()
        let box = try AES.GCM.seal(Data(m.unsigned + m.signature), using: SymmetricKey(data: key), nonce: n,
                                   authenticating: aad(group, epoch))
        return Envelope(group: group, epoch: epoch, nonce: Array(n), ciphertext: Array(box.ciphertext) + Array(box.tag)).encoded()
    }

    /// Nil when the key is wrong or a byte was changed. Doesn't check the signature.
    static func open(_ e: Envelope, key: [UInt8]) -> Message? {
        guard key.count == 32, let nonce = try? AES.GCM.Nonce(data: e.nonce),
              let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: e.ciphertext.dropLast(16), tag: e.ciphertext.suffix(16)),
              let plain = try? AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: aad(e.group, e.epoch))
        else { return nil }
        return Message(plaintext: Array(plain))
    }

    // MARK: Files, piece by piece

    struct Chunk {
        var group: UUID, epoch: UInt32, id: UUID, index: Int, total: Int, nonce: [UInt8], ciphertext: [UInt8]

        init?(_ p: [UInt8]) {
            guard (53 + 17...53 + 16 + OfflineGroupProtocol.chunkBytes).contains(p.count), p[0] == 1,
                  let group = UUID(bytes: Array(p[1..<17])), let id = UUID(bytes: Array(p[21..<37])) else { return nil }
            self.group = group; self.id = id
            epoch = UInt32(Array(p[17..<21]).bigEndianValue)
            index = Int(p[37]) << 8 | Int(p[38])
            total = Int(p[39]) << 8 | Int(p[40])
            guard (1...OfflineGroupProtocol.maxChunks).contains(total), index < total else { return nil }
            nonce = Array(p[41..<53])
            ciphertext = Array(p[53...])
        }
    }

    /// Bit n of `mask` asks for piece n.
    struct Want {
        var group: UUID, id: UUID, total: Int, mask: UInt64

        init(group: UUID, id: UUID, total: Int, mask: UInt64) { self.group = group; self.id = id; self.total = total; self.mask = mask }

        func encoded() -> [UInt8] { [1] + group.bytes + id.bytes + UInt16(total).bigEndianBytes + mask.bigEndianBytes }

        init?(_ p: [UInt8]) {
            guard p.count == 43, p[0] == 1, let group = UUID(bytes: Array(p[1..<17])), let id = UUID(bytes: Array(p[17..<33])) else { return nil }
            self.init(group: group, id: id, total: Int(p[33]) << 8 | Int(p[34]), mask: Array(p[35..<43]).bigEndianValue)
            guard (1...OfflineGroupProtocol.maxChunks).contains(total), mask != 0, total == 64 || mask >> UInt64(total) == 0 else { return nil }
        }
    }

    private static func chunkAAD(_ group: UUID, _ epoch: UInt32, _ id: UUID, _ index: Int, _ total: Int) -> Data {
        Data(mediaPrefix + group.bytes + epoch.bigEndianBytes + id.bytes + UInt16(index).bigEndianBytes + UInt16(total).bigEndianBytes)
    }

    static func sealChunk(group: UUID, epoch: UInt32, key: [UInt8], id: UUID, index: Int, total: Int, plain: [UInt8],
                          nonce: [UInt8]? = nil) throws -> [UInt8] {
        let n = try nonce.map { try AES.GCM.Nonce(data: $0) } ?? AES.GCM.Nonce()
        let box = try AES.GCM.seal(Data(plain), using: SymmetricKey(data: key), nonce: n, authenticating: chunkAAD(group, epoch, id, index, total))
        return [1] + group.bytes + epoch.bigEndianBytes + id.bytes + UInt16(index).bigEndianBytes + UInt16(total).bigEndianBytes
            + Array(n) + Array(box.ciphertext) + Array(box.tag)
    }

    static func openChunk(_ c: Chunk, key: [UInt8]) -> [UInt8]? {
        guard let nonce = try? AES.GCM.Nonce(data: c.nonce),
              let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: c.ciphertext.dropLast(16), tag: c.ciphertext.suffix(16)),
              let plain = try? AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: chunkAAD(c.group, c.epoch, c.id, c.index, c.total))
        else { return nil }
        return Array(plain)
    }
}

/// What this phone knows about one group, from `community_group_key`. Kept in the Keychain.
nonisolated struct OfflineGroupKeys: Codable, Equatable {
    struct Epoch: Codable, Equatable { var epoch: UInt32; var key: Data; var retiredAt: Date? }
    struct Member: Codable, Equatable {
        var id: String
        /// One key for each phone the member uses.
        var publicKeys: [Data]

        init(id: String, publicKeys: [Data]) { self.id = id; self.publicKeys = publicKeys }

        private enum Keys: String, CodingKey { case id, publicKeys, publicKey }

        /// Also reads what app versions with one key per member saved.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            id = try c.decode(String.self, forKey: .id)
            publicKeys = try c.decodeIfPresent([Data].self, forKey: .publicKeys)
                ?? c.decodeIfPresent(Data.self, forKey: .publicKey).map { [$0] } ?? []
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: Keys.self)
            try c.encode(id, forKey: .id)
            try c.encode(publicKeys, forKey: .publicKeys)
        }
    }
    var epochs: [Epoch]
    var members: [Member]

    var newest: Epoch? { epochs.max { $0.epoch < $1.epoch } }

    /// The key for an epoch: current, or retired less than 12 hours ago.
    func key(_ epoch: UInt32, nowMs: Int64) -> [UInt8]? {
        guard let e = epochs.first(where: { $0.epoch == epoch }) else { return nil }
        if let gone = e.retiredAt, Int64(gone.timeIntervalSince1970 * 1000) <= nowMs - OfflineGroupProtocol.maxAgeMs { return nil }
        return Array(e.key)
    }
}

/// The acceptance rules of the protocol doc (section 7), in order. A message is shown only when all pass.
nonisolated struct OfflineGroupReceiver {
    enum Refusal: Error, Equatable {
        case badTTL, badEnvelope, unknownGroup, unknownEpoch, decryptFailed, notAMember, keyMismatch, badSignature
        case tooOld, inFuture, duplicate
    }

    private var seen: [UUID: Int64] = [:]

    mutating func accept(_ payload: [UInt8], packetMs: Int64, ttl: UInt8, nowMs: Int64,
                         keys: (UUID) -> OfflineGroupKeys?) -> Result<(group: UUID, message: OfflineGroupProtocol.Message), Refusal> {
        typealias P = OfflineGroupProtocol
        guard ttl <= P.maxTTL else { return .failure(.badTTL) }
        guard let e = P.Envelope(payload) else { return .failure(.badEnvelope) }
        guard let group = keys(e.group) else { return .failure(.unknownGroup) }
        guard let key = group.key(e.epoch, nowMs: nowMs) else { return .failure(.unknownEpoch) }
        guard let m = P.open(e, key: key) else { return .failure(.decryptFailed) }
        let sender = m.sender.uuidString.lowercased()
        guard let listed = group.members.first(where: { $0.id == sender })?.publicKeys, !listed.isEmpty else { return .failure(.notAMember) }
        guard listed.contains(Data(m.publicKey)) else { return .failure(.keyMismatch) }
        guard P.verify(m, group: e.group, epoch: e.epoch) else { return .failure(.badSignature) }
        for t in [m.sentAtMs, packetMs] {
            if t > nowMs + P.maxSkewMs { return .failure(.inFuture) }
            if t < nowMs - P.maxAgeMs { return .failure(.tooOld) }
        }
        seen = seen.filter { $0.value >= nowMs - P.maxAgeMs - P.maxSkewMs }
        guard seen[m.id] == nil else { return .failure(.duplicate) }
        seen[m.id] = nowMs
        return .success((e.group, m))
    }

    /// My own messages, so a copy that comes back isn't shown again.
    mutating func markSeen(_ id: UUID, nowMs: Int64) { seen[id] = nowMs }
}

// MARK: - Bytes

nonisolated extension UUID {
    var bytes: [UInt8] { withUnsafeBytes(of: uuid) { Array($0) } }
    init?(bytes b: [UInt8]) {
        guard b.count == 16 else { return nil }
        self.init(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
}

nonisolated extension FixedWidthInteger {
    var bigEndianBytes: [UInt8] { withUnsafeBytes(of: bigEndian) { Array($0) } }
}

nonisolated extension Array where Element == UInt8 {
    /// Up to 8 bytes as a big-endian number.
    var bigEndianValue: UInt64 { reduce(0) { $0 << 8 | UInt64($1) } }
}
