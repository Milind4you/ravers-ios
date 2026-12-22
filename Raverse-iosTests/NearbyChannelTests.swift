import CryptoKit
import Foundation
import Testing
@testable import Ravers_ios

/// Nearby Partner's encrypted Bluetooth link, the same checks as Android's NearbyChannelTest.kt. The fixed bytes are in
/// docs/offline-mesh-protocol.md section 11.
@MainActor
struct NearbyChannelTests {
    @MainActor
    private final class Phone {
        var out: [[UInt8]] = []
        var opened: [String] = []
        var got: [String] = []
        var closed = 0
        var now = Date(timeIntervalSince1970: 0)
        private var fixed: [P256.KeyAgreement.PrivateKey]
        private(set) var channel: NearbyChannel!

        init(_ keys: [P256.KeyAgreement.PrivateKey] = []) {
            fixed = keys
            channel = NearbyChannel(
                write: { [unowned self] payload, _ in out.append(payload); return true },
                onOpen: { [unowned self] _, proof in opened.append(proof) },
                onData: { [unowned self] _, data in got.append(String(decoding: data, as: UTF8.self)) },
                onClosed: { [unowned self] _ in closed += 1 },
                newKey: { [unowned self] in fixed.isEmpty ? P256.KeyAgreement.PrivateKey() : fixed.removeFirst() },
                clock: { [unowned self] in now })
        }
    }

    /// Carries everything waiting both ways until it is quiet.
    private func settle(_ a: Phone, _ b: Phone) {
        var n = 0
        while !a.out.isEmpty || !b.out.isEmpty {
            n += 1
            guard n < 50 else { Issue.record("they never stop talking"); return }
            if !a.out.isEmpty { b.channel.received(a.out.removeFirst(), "a") }
            if !b.out.isEmpty { a.channel.received(b.out.removeFirst(), "b") }
        }
    }

    private func joined() -> (Phone, Phone) {
        let a = Phone(), b = Phone()
        a.channel.start(["b"]); b.channel.start(["a"])
        settle(a, b)
        return (a, b)
    }

    private func scalar(_ from: UInt8) throws -> P256.KeyAgreement.PrivateKey { try .init(rawRepresentation: Data((0..<32).map { from + $0 })) }
    private func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined() }

    @Test func fixedBytesMatchAndroid() throws {
        let a = Phone([try scalar(1)]), b = Phone([try scalar(33)])
        a.channel.start(["b"]); b.channel.start(["a"])
        #expect(hex(a.out[0]) == "0101" + "04515c3d6eb9e396b904d3feca7f54fdcd0cc1e997bf375dca515ad0a6c3b4035f4536be3a50f318fbf9a5475902a221502bef0d57e08c53b2cc0a56f17d9f9354")
        settle(a, b)
        #expect(a.opened == ["hvDpvLPA56WsGFLPmX5FdOlqtY4ByH7pzn0sM5xjZOU="] && b.opened == a.opened)
        #expect(a.channel.send(Data("meet at the bar".utf8), "b"))
        #expect(hex(a.out[0]) == "020000000000000001bdf950f4e919378207d9ecca71613e2b98f0a351de7049a4043bd2094850de")
        settle(a, b)
        #expect(b.got == ["meet at the bar"])
    }

    @Test func messagesGoBothWaysAndBrokenOnesAreDropped() {
        let (a, b) = joined()
        #expect(b.channel.send(Data("b1".utf8), "a")); settle(a, b)
        #expect(a.got == ["b1"])
        a.channel.send(Data("one".utf8), "b")
        let packet = a.out.removeFirst()
        b.channel.received(packet, "a"); b.channel.received(packet, "a")
        a.channel.received(packet, "b")   // its own packet back
        a.channel.send(Data("two".utf8), "b")
        var changed = a.out.removeFirst()
        changed[changed.count - 1] &+= 1
        b.channel.received(changed, "a")
        a.channel.send(Data("three".utf8), "b"); settle(a, b)
        #expect(b.got == ["one", "three"] && a.got == ["b1"])
    }

    @Test func badKeysAndRubbishAreIgnored() {
        let a = Phone()
        a.channel.start(["b"])
        #expect(!a.channel.send(Data("hi".utf8), "b"))
        let mine = a.out.removeFirst()
        for r: [UInt8] in [mine, [1, 1, 4] + [UInt8](repeating: 7, count: 64), [1, 1] + [UInt8](repeating: 0, count: 65), [], [9], [1], [2, 0],
                           [UInt8](repeating: 2, count: 40)] { a.channel.received(r, "b") }
        #expect(a.opened.isEmpty && a.got.isEmpty && a.out.isEmpty)
    }

    @Test func aLostAnswerIsAskedForAgainButNotForEver() {
        let a = Phone(), b = Phone()
        a.channel.start(["b"]); b.channel.start(["a"])
        b.out = []
        b.channel.received(a.out.removeFirst(), "a")
        b.out = []   // b's key never reached a
        a.now += NearbyChannel.retry; a.channel.tick()
        settle(a, b)
        #expect(a.opened.count == 1 && b.opened.count == 2)
        let alone = Phone()
        alone.channel.start(["x"])
        for _ in 1...100 { alone.now += NearbyChannel.retry; alone.channel.tick() }
        #expect(alone.out.count == 1 + NearbyChannel.retries)
    }

    @Test func aPhoneThatTurnsItOffSaysSo() {
        let (a, b) = joined()
        b.channel.stop()
        settle(a, b)
        #expect(a.closed == 1 && !a.channel.send(Data("anyone?".utf8), "b"))
        for _ in 1...10 { a.now += NearbyChannel.retry; a.channel.tick() }
        #expect(a.out.isEmpty)   // it doesn't keep asking
        b.channel.start(["a"]); settle(a, b)
        #expect(a.channel.send(Data("back".utf8), "b")); settle(a, b)
        #expect(b.got == ["back"] && a.closed == 1)
    }

    @Test func aPhoneThatStartsAgainGetsNewKeys() {
        let (a, b) = joined()
        b.channel.stop(); b.channel.start(["a"])
        settle(a, b)
        #expect(a.opened.count == 2 && a.opened[0] != a.opened[1] && a.closed == 1)
        a.channel.send(Data("still here".utf8), "b"); settle(a, b)
        #expect(b.got == ["still here"])
        #expect(!a.channel.send(Data(count: NearbyChannel.maxBytes + 1), "b"))
        a.channel.disconnected("b")
        #expect(a.closed == 2 && !a.channel.send(Data("x".utf8), "b"))
    }
}

/// Two phones with the real service, the real encrypted link and the real mesh packets, and no Bluetooth.
@MainActor
struct NearbyBluetoothTests {
    @MainActor
    private final class Room {
        var phones: [String: OfflineMesh] = [:]
        var sentAsMedia: [Bool] = []
        /// Strong references: the mesh holds its radio, the radio knows the room.
        final class Radio: OfflineMeshRadio {
            weak var mesh: OfflineMesh?
            let name: String
            unowned let room: Room
            var running = false
            init(_ name: String, _ room: Room) { self.name = name; self.room = room }
            func start() { running = true }
            func stop() { running = false }
            func limit(_ link: String) -> Int { 182 }
            func send(_ frames: [[UInt8]], on link: String, media: Bool) {
                room.sentAsMedia.append(media)
                for f in frames { room.waiting.append { [room, name] in room.phones[link]?.received(f, on: name) } }
            }
        }
        var waiting: [() -> Void] = []
        var radios: [String: Radio] = [:]
        func phone(_ name: String) -> OfflineMesh {
            let r = Radio(name, self)
            let m = OfflineMesh(radio: r)
            radios[name] = r; phones[name] = m
            return m
        }
        func settle() { var n = 0; while !waiting.isEmpty, n < 20_000 { n += 1; waiting.removeFirst()() } }
        func join(_ a: String, _ b: String) { phones[a]?.connected(b); phones[b]?.connected(a); settle() }
        func part(_ a: String, _ b: String) { phones[a]?.disconnected(b); phones[b]?.disconnected(a); settle() }
    }

    private func service(_ name: String, _ mesh: OfflineMesh, id: UUID = UUID(), key: NearbySigning = NearbySoftwareKey()) -> NearbyPartnerService {
        let s = NearbyPartnerService(userID: id, identity: key, wifi: false)
        s.updateCard(from: UserProfile(id: id.uuidString, displayName: name, handle: "", email: "", phone: "", city: "Mumbai", memberSince: "",
                                      avatarName: "", personality: "Night Owl", genres: ["Techno"], venues: [], favoriteArtists: ["é"],
                                      partiesCount: 0, piecesOwned: 0, crewCount: 0))
        s.attach(mesh)
        s.isVisible = true
        return s
    }

    @Test func twoPhonesFindLikeAndMessageEachOther() throws {
        let room = Room()
        let ma = room.phone("a"), mb = room.phone("b")
        let aID = UUID(), bID = UUID(), bKey = NearbySoftwareKey()
        let a = service("Asha", ma, id: aID), b = service("Bo", mb, id: bID, key: bKey)
        defer { a.isVisible = false; b.isVisible = false }
        a.canChat = { _, _ in true }; b.canChat = { _, _ in true }
        room.join("a", "b")
        #expect(a.ravers.map(\.profile.name) == ["Bo"] && b.ravers.map(\.profile.name) == ["Asha"])
        #expect(a.ravers.first?.connected == true && a.ravers.first?.verified == false)
        #expect(room.sentAsMedia.allSatisfy { $0 })   // group messages go first

        let them = bID.uuidString.lowercased(), me = aID.uuidString.lowercased()
        a.like(them); room.settle(); b.like(me); room.settle()
        #expect(a.ledger.matchedAt[them] != nil && b.ledger.matchedAt[me] != nil)
        #expect(a.isConnected(them))
        #expect(a.send("where are you?", id: UUID().uuidString, to: them, at: .now)); room.settle()
        #expect(b.ledger.messages[me]?.map(\.text) == ["where are you?"])

        room.part("a", "b")
        #expect(a.ravers.first?.connected == false && !a.isConnected(them))
        room.join("a", "b")
        #expect(a.ravers.first?.connected == true)
        a.updateKnownKeys([them: [bKey.publicKey]], for: [them])
        #expect(a.ravers.first?.verified == true)
        a.updateKnownKeys([them: [NearbySoftwareKey().publicKey]], for: [them])
        #expect(a.ravers.isEmpty && !a.isConnected(them))
    }

    @Test func twoLinksToOnePhoneAreOnePerson() {
        let room = Room()
        let a = service("Asha", room.phone("a"))
        let id = UUID(), key = NearbySoftwareKey()
        let one = service("Bo", room.phone("b"), id: id, key: key), two = service("Bo", room.phone("c"), id: id, key: key)
        defer { [a, one, two].forEach { $0.isVisible = false } }
        room.join("a", "b"); room.join("a", "c")
        #expect(a.ravers.count == 1)
        room.part("a", "b")
        #expect(a.ravers.first?.connected == true)
        room.part("a", "c")
        #expect(a.ravers.first?.connected == false)
    }

    @Test func aBlockedPersonStaysAway() {
        let room = Room()
        let id = UUID()
        let a = service("Asha", room.phone("a")), b = service("Bo", room.phone("b"), id: id)
        defer { a.isVisible = false; b.isVisible = false }
        room.join("a", "b")
        a.block(id.uuidString.lowercased())
        #expect(a.ravers.isEmpty)
        room.part("a", "b"); room.join("a", "b")
        #expect(a.ravers.isEmpty)
    }

    @Test func nearbyAndGroupChatShareTheRadio() {
        let room = Room()
        let mesh = room.phone("a"), other = room.phone("b")
        let a = service("Asha", mesh)
        let radio = room.radios["a"]!
        #expect(radio.running && !mesh.isRunning)
        room.join("a", "b")
        #expect(mesh.links.isEmpty)       // group chat is off and sees nobody
        mesh.start()
        #expect(mesh.links == ["b"])      // the phone that was already here
        mesh.stop()
        #expect(radio.running && mesh.links.isEmpty)
        mesh.start(); a.isVisible = false
        #expect(radio.running && mesh.links == ["b"])
        mesh.stop()
        #expect(!radio.running)
        _ = other
    }

    @Test func nearbyPacketsAreNeverPassedOn() {
        let room = Room()
        let mesh = room.phone("a")
        mesh.start(); mesh.connected("b"); mesh.connected("c")
        final class Ear: OfflineMeshNearby {
            var got: [String] = []
            func meshConnected(_ link: String) {}
            func meshDisconnected(_ link: String) {}
            func meshReceived(_ payload: [UInt8], _ link: String) { got.append(String(decoding: payload, as: UTF8.self) + "@" + link) }
            func meshTick() {}
        }
        let ear = Ear()
        let ms = Int64(Date.now.timeIntervalSince1970 * 1000)
        func packet(_ ttl: UInt8) -> [UInt8] {
            MeshPacket(type: OfflineGroupProtocol.nearbyType, ttl: ttl, timestampMs: ms, sender: [UInt8](repeating: 1, count: 8), payload: [120]).encoded()
        }
        mesh.received(packet(1), on: "b")   // Nearby is off
        mesh.startNearby(ear)
        mesh.received(packet(1), on: "b")
        mesh.received(packet(3), on: "b")   // someone relayed it: refused
        #expect(ear.got == ["x@b"] && room.waiting.isEmpty)
        mesh.stopNearby(); mesh.stop()
    }
}
