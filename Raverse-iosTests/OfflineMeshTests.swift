import CryptoKit
import Foundation
import Testing
import UIKit
@testable import Ravers_ios

/// The Bluetooth mesh shared with Android. The hex here was made by the Android app's own code.
@MainActor
struct OfflineMeshTests {
    private typealias P = OfflineGroupProtocol
    private let group = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
    private let sender = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
    private let groupKey = [UInt8](0..<32)
    private let seed = [UInt8](100..<132)
    private let ms: Int64 = 1_800_000_000_000

    private static let plain = "012507000001a3185c50000100d60102030405060708ffffffffffffffff010010111111112222333344445555555555550200040000000303000c0708090a0b0c0d0e0f1011120400aa516208d94fdbba5ded2ae33ad301e8feeef52d367c62dd2e8137d02605a2dbd8b14d134274a2d9e608ae875106bde5e59f65d0ece5b43dcc45c719483e2b9993da67986c77c3792e04229bccbc6f1943f1ceb306bf3c78e98fd0674dfe0690a1e6b7f185e353afccfbf65c2e70fcf16b096158b9a8ca81e8a211c90deffc7cfbc5405a30443548cceb33aec3ffcfe40bd19a66e1ec872e21abe167d0b4062841a02ab4357f7982bf500b"
    private static let packetID = "b34161821e30caccce5dfe065640101a"
    private static let zipped = "012507000001a3185c500005000f0102030405060708ffffffffffffffff012c636064626661656318a5085300"
    private static let fragments = [
        "012007000001a3185c50000101d30102030405060708ffffffffffffffff073ecde2995b712d0000000325012507000001a3185c50000103960102030405060708ffffffffffffffff010010111111112222333344445555555555550200040000000303000c0708090a0b0c0d0e0f10111204036a516208d94fdbba5ded2ae33ad301e8feeef52d367c62dd2e8137d02605a2dbd8b14d134274a2d9e608ae875106bde5e59f65d0ece5b43dcc45c719483e2b9993da67986c77c3792e04205bcfb8670c10e4dfb33cb63439f89ac75a9338598290d2686722d6b32a7c554c138eb5dd2bd34b46560566e94cfc381792f4bd5d1abad095fd8dea7ba59947733263f296b941e2438a683882f1430b80e99a914f643c5e2c5bb4f1fb6a58ff89bb31bfffff8c7afbfadedcde7c912def672cb370b30c955005a20b13091164eaab96d4e423414633be0618e17a796740d166aa4cbba819f1bbe55f3ed69141d08bee7524f123d12dfabd151a6fe3e9bf6e444176869905b2f57a175f41eb278322d1058a5ae99edc81da37620e552d5ae9a16f69a1e061c93a8a4cb04984f713c943d49473035fd5550ce6fa1c29bc6a2c6f8ed3b8921321f947268b462eff98c4069796e84e7a2920d7a6bb16370baf2deb6b501d85d5860eb6e5d71980b75c943fa3e64bca805e532ea47d2f9fd2c199a7",
        "012007000001a3185c50000101d30102030405060708ffffffffffffffff073ecde2995b712d000100032550500d199a5e2525058c523eda303d102af8f3592e9d20caa666b963536570e90b03c025da8940dc51b4f7c4e44698cb4473cdec3af8a30229ad51e0f0f0058270046529ee1a242456c87e0fdc1dc31a81e82abeec35c8ba5034a5ff3588e5dcb5e3de75d388d6d22a108121c659b0a3ff32ffd93eb46f7433cf976faab6d0395daa0062015b6d38688c8dab61318e99cbbc5dda8048755f0f6705c58f6d7dc7dd78ea0b0d38337c3484cf70b03ac5db8d65a3739e9bfe23019042fa057bebdca952191fd5b4397a5196d4d3ef25514de8c94b223be7aa5147d95e8eab1f08c20042a5f1a72acf05da317eaf9dd312fd6ce45c68ed8447fb0bd16ddad8d0aacea7a634602ee9c7a235ffb8bac97a1ca7d3cb183dfdf1e0d6f789f087af26be1954a0a7c2c311f6cb8a81244de9ddc4dfe9d3e39529f61dec017a55abee01acf5601b35ea177b7b5329ec988bd472f0bccf2fee8775c1eac5081a8f80e7bdef92b2deaed2b19baf9ac5014661e55f05da6f54ecb4ca1dbbd7287217645a95a3ab0eed4f58c6b2988aa0dd64bf1800132a6262d4fd77607b634d8fa8d23c7228bd0a132f8e04c972266f55083bd4aea4ea46e9b138d64e87c7a11806dd9e59abfd5188fef23c14",
        "012007000001a3185c50000100350102030405060708ffffffffffffffff073ecde2995b712d0002000325048bebd4d3c728fa2d5731cd358a817a7e957f40f9f7b12578e382b1546e7ce381b2cf62fcb9e9ff"
    ]

    private func bytes(_ hex: String) -> [UInt8] {
        let c = Array(hex)
        return stride(from: 0, to: c.count, by: 2).map { UInt8(String(c[$0...$0 + 1]), radix: 16)! }
    }

    private func signer() -> Curve25519.Signing.PrivateKey { try! .init(rawRepresentation: seed) }

    private func keys(epoch: UInt32 = 3, retiredAt: Date? = nil, publicKey: Data? = nil) -> OfflineGroupKeys {
        OfflineGroupKeys(epochs: [.init(epoch: epoch, key: Data(groupKey), retiredAt: retiredAt)],
                         members: [.init(id: sender.uuidString.lowercased(), publicKeys: publicKey.map { [$0, signer().publicKey.rawRepresentation] } ?? [signer().publicKey.rawRepresentation])])
    }

    private func envelope(_ body: String = "hi", id: UUID = UUID(), sentAt: Int64? = nil, key: Curve25519.Signing.PrivateKey? = nil) throws -> [UInt8] {
        let m = P.Message(id: id, sender: sender, sentAtMs: sentAt ?? ms, publicKey: [], body: body)
        return try P.seal(P.sign(m, group: group, epoch: 3, with: key ?? signer()), group: group, epoch: 3, key: groupKey)
    }

    // MARK: Same bytes as Android

    @Test func opensAnAndroidMessageAndMakesTheSameBytes() throws {
        let packet = try #require(MeshPacket(bytes(Self.plain)))
        #expect(packet.type == 0x25 && packet.ttl == 7 && packet.timestampMs == ms && packet.sender == [1, 2, 3, 4, 5, 6, 7, 8])
        #expect(packet.id.map { String(format: "%02x", $0) }.joined() == Self.packetID)
        #expect(packet.encoded() == bytes(Self.plain))

        let e = try #require(P.Envelope(packet.payload))
        #expect(e.group == group && e.epoch == 3)
        let m = try #require(P.open(e, key: groupKey))
        #expect(m.body == "Meet at the bar" && m.sender == sender && m.sentAtMs == ms)
        #expect(m.id == UUID(uuidString: "01234567-89ab-cdef-0123-456789abcdef"))
        #expect(m.publicKey == Array(signer().publicKey.rawRepresentation))
        #expect(P.verify(m, group: group, epoch: 3))
        #expect(!P.verify(m, group: group, epoch: 4))
        #expect(try P.seal(m, group: group, epoch: 3, key: groupKey, nonce: e.nonce) == packet.payload)
    }

    @Test func readsAndroidCompressionPaddingAndFragments() throws {
        #expect(MeshPacket(bytes(Self.zipped))?.payload == (0..<300).map { UInt8($0 % 7) })
        let padded = bytes(Self.plain) + [UInt8](repeating: 12, count: 12)
        #expect(MeshPacket(padded)?.payload == MeshPacket(bytes(Self.plain))?.payload)

        var joiner = MeshFragments()
        var whole: MeshPacket?
        for f in Self.fragments.reversed() {
            let part = try #require(MeshPacket(bytes(f)))
            whole = joiner.add(part, nowMs: ms) ?? whole
        }
        let e = try #require(P.Envelope(whole?.payload ?? []))
        #expect(P.open(e, key: groupKey)?.body == Array(repeating: "Namaste", count: 90).joined(separator: " "))
    }

    @Test func longMessagesFitAnyLink() throws {
        let packet = MeshPacket(type: 0x25, ttl: 7, timestampMs: ms, sender: [1, 2, 3, 4, 5, 6, 7, 8],
                                payload: try envelope(String(repeating: "नमस्ते ", count: 280)))
        for limit in [100, 182, 512, 514] {
            let frames = packet.frames(limit: limit)
            #expect(frames.count > 1 && frames.allSatisfy { $0.count <= min(limit, 512) })
            var joiner = MeshFragments()
            var whole: MeshPacket?
            for f in frames {
                let part = try #require(MeshPacket(f))
                whole = joiner.add(part, nowMs: ms) ?? whole
            }
            #expect(whole == packet)
        }
        #expect(packet.frames(limit: 20).isEmpty)
        #expect(OfflineMeshBluetooth.joined([(0, Data([1, 2])), (2, Data([3])), (0, Data([9]))]) == [[1, 2, 3], [9]])
    }

    @Test func brokenBytesAreIgnored() {
        let good = bytes(Self.plain)
        for n in 0..<good.count { _ = MeshPacket(Array(good.prefix(n))) }
        #expect(MeshPacket(Array(good.prefix(100))) == nil)
        let payload = Array(good.dropFirst(30))
        #expect(P.Envelope(payload + [0]) == nil)
        #expect(P.Envelope(payload + [1, 0, 0]) == nil)
        #expect(P.Envelope(Array(payload.dropLast())) == nil)
    }

    // MARK: Who may write

    @Test func acceptsOnlyValidMessagesOnce() throws {
        var r = OfflineGroupReceiver()
        func refusal(_ p: [UInt8], keys k: OfflineGroupKeys?, packetMs: Int64? = nil, ttl: UInt8 = 7) -> OfflineGroupReceiver.Refusal? {
            if case .failure(let e) = r.accept(p, packetMs: packetMs ?? ms, ttl: ttl, nowMs: ms, keys: { _ in k }) { e } else { nil }
        }
        let good = try envelope()
        #expect(refusal(good, keys: keys(), ttl: 8) == .badTTL)
        #expect(refusal(good, keys: nil) == .unknownGroup)
        #expect(refusal(good, keys: keys(epoch: 4)) == .unknownEpoch)
        #expect(refusal(good, keys: keys(retiredAt: Date(timeIntervalSince1970: Double(ms) / 1000 - 13 * 3600))) == .unknownEpoch)
        var changed = good; changed[changed.count - 1] ^= 1
        #expect(refusal(changed, keys: keys()) == .decryptFailed)
        #expect(refusal(good, keys: OfflineGroupKeys(epochs: keys().epochs, members: [])) == .notAMember)
        #expect(refusal(try envelope(key: .init()), keys: keys()) == .keyMismatch)
        #expect(refusal(try envelope(sentAt: ms - P.maxAgeMs - 1), keys: keys()) == .tooOld)
        #expect(refusal(try envelope(sentAt: ms + P.maxSkewMs + 1), keys: keys()) == .inFuture)
        #expect(refusal(good, keys: keys(), packetMs: ms - P.maxAgeMs - 1) == .tooOld)
        #expect(refusal(good, keys: keys()) == nil)
        #expect(refusal(good, keys: keys()) == .duplicate)

        // A member who holds the group key can't write as someone else.
        let opened = try #require(P.Envelope(good))
        var forged = try #require(P.open(opened, key: groupKey))
        forged.body = "changed"; forged.id = UUID()
        #expect(refusal(try P.seal(forged, group: group, epoch: 3, key: groupKey), keys: keys()) == .badSignature)
    }

    // MARK: Relaying

    @Test func messagesHopAndArePassedToPhonesThatComeLater() throws {
        let air = Air()
        let a = air.phone("a", at: ms), b = air.phone("b", at: ms), c = air.phone("c", at: ms)
        var got: [String: Int] = [:]
        b.onPayload = { _, _, _ in got["b", default: 0] += 1 }
        c.onPayload = { _, _, ttl in got["c", default: 0] += 1; #expect(ttl == 6) }
        air.join("a", "b")
        a.send(try envelope(String(repeating: "long ", count: 200)))
        #expect(got == ["b": 1])
        air.join("b", "c")               // c was out of range of a, and arrives after the message
        #expect(got == ["b": 1, "c": 1])
        air.join("a", "c")               // a loop: copies are dropped
        #expect(got == ["b": 1, "c": 1])
    }

    @Test func hopsRunOutAndOldPacketsAreDropped() throws {
        let air = Air()
        let a = air.phone("a", at: ms), b = air.phone("b", at: ms)
        var got = 0
        a.onPayload = { _, _, _ in got += 1 }
        b.onPayload = { _, _, _ in Issue.record("relayed too far") }
        air.join("a", "b")
        func packet(ttl: UInt8, at: Int64) throws -> [UInt8] {
            MeshPacket(type: 0x25, ttl: ttl, timestampMs: at, sender: [9, 9, 9, 9, 9, 9, 9, 9], payload: try envelope()).encoded()
        }
        a.received(try packet(ttl: 1, at: ms), on: "x")
        a.received(try packet(ttl: 8, at: ms), on: "x")
        a.received(try packet(ttl: 7, at: ms - P.maxAgeMs - 1), on: "x")
        a.received(try packet(ttl: 7, at: ms + P.maxSkewMs + 1), on: "x")
        #expect(got == 1)
    }

    // MARK: Keys

    @Test func readsTheServersAnswer() throws {
        let k = Data(groupKey).base64EncodedString()
        let answer = """
        {"ok":true,"group_id":"\(group)","epoch":4,"key":"\(k)",
         "previous":[{"epoch":3,"key":"\(k)","retired_at":"2026-12-22T01:02:03.123456+00:00"}],
         "members":[{"user_id":"\(sender)","name":"Asha","public_key":"\(k)","public_keys":["\(k)","\(k)"]},{"user_id":"c","name":"C","public_key":"\(k)"},{"user_id":"b","name":"B","public_key":null}]}
        """
        let keys = try #require(OfflineKeyService.decode(Data(answer.utf8)))
        #expect(keys.newest?.epoch == 4 && keys.epochs.count == 2 && keys.epochs[1].retiredAt != nil)
        #expect(keys.members[0] == .init(id: sender.uuidString.lowercased(), publicKeys: [Data(groupKey), Data(groupKey)]))
        #expect(keys.members[1].publicKeys == [Data(groupKey)] && keys.members[2].publicKeys.isEmpty)
        // What the version with one key per member saved in the Keychain.
        let old = #"{"epochs":[],"members":[{"id":"a","publicKey":"\#(k)"},{"id":"b"}]}"#
        let saved = try JSONDecoder().decode(OfflineGroupKeys.self, from: Data(old.utf8))
        #expect(saved.members.map(\.publicKeys) == [[Data(groupKey)], []])
        #expect(try JSONDecoder().decode(OfflineGroupKeys.self, from: JSONEncoder().encode(keys)) == keys)
        let device = try JSONDecoder().decode(OfflineDevice.self, from: Data(#"{"public_key":"k","name":"iPhone","last_seen_at":"2026-12-22T01:02:03.123456+00:00"}"#.utf8))
        #expect(device.id == "k" && device.name == "iPhone" && device.lastSeen != nil)
        #expect(OfflineKeyService.decode(Data(#"{"ok":false,"code":"NOT_FOUND"}"#.utf8)) == nil)
    }

    // MARK: In the group chat

    @Test func offlineTextTravelsBetweenPhonesAndUploadsOnce() async throws {
        let air = Air(), server = Server()
        let one = UUID(), two = UUID()
        server.members = [one, two].map { $0.uuidString.lowercased() }
        let a = air.store(one, "a", server), b = air.store(two, "b", server)
        for _ in 0..<2 { await a.refresh(); await b.refresh(); a.offline?.mesh.now = { .now.addingTimeInterval(61) } }
        a.setActive(true); b.setActive(true)
        #expect(a.offline?.mesh.isRunning == false)   // online: the mesh stays off

        server.offline = true
        await a.refresh(); await b.refresh()
        a.offline?.mesh.now = { .now }
        #expect(a.offline?.mesh.isRunning == true && b.offline?.mesh.isRunning == true)
        #expect(a.send(.text("Meet at the bar"), to: server.group))
        #expect(a.thread(server.group).last?.delivery == .waiting)
        air.join("a", "b")
        #expect(a.thread(server.group).last?.delivery == .nearby)
        #expect(a.link(for: server.group) == .offlineMesh(1))
        let got = try #require(b.thread(server.group).last)
        #expect(got.body == "Meet at the bar" && got.senderName == "Asha" && got.delivery == .nearby)

        server.offline = false
        await b.refresh()
        #expect(server.sent.isEmpty)                  // only the author uploads
        await a.refresh(); await b.refresh()
        #expect(server.sent.map(\.id) == [got.id])
        #expect(b.thread(server.group).map(\.id) == [got.id])
        #expect(a.offline?.mesh.isRunning == false)
    }

    /// Photos, voice notes, stickers and pins between two stores, the way they go between two phones.
    @Test func everyKindTravelsOfflineAndUploadsOnce() async throws {
        let air = Air(), server = Server()
        let one = UUID(), two = UUID()
        server.members = [one, two].map { $0.uuidString.lowercased() }
        let a = air.store(one, "a", server), b = air.store(two, "b", server)
        for _ in 0..<2 { await a.refresh(); await b.refresh(); a.offline?.mesh.now = { .now.addingTimeInterval(61) } }
        a.setActive(true); b.setActive(true)
        server.offline = true
        await a.refresh(); await b.refresh()
        a.offline?.mesh.now = { .now }
        air.join("a", "b")

        let sound = Data((0..<90_000).map { UInt8(truncatingIfNeeded: $0 &* 7) })
        #expect(a.send(.photo(noise(1400), caption: ""), to: server.group))
        #expect(a.send(.voice(sound, ms: 42_000), to: server.group))
        #expect(a.send(.sticker("meet_here"), to: server.group))
        #expect(a.send(.location(lat: 19.07609, lng: -72.877426, label: "within 8 m"), to: server.group))
        #expect(!a.send(.voice(sound, ms: 61_001), to: server.group))
        #expect(!a.send(.voice(Data(count: 150 * 1024 + 1), ms: 1000), to: server.group))

        let got = b.thread(server.group)
        #expect(Set(got.map(\.kind)) == [.image, .voice, .sticker, .location] && got.allSatisfy { $0.delivery == .nearby })
        #expect(a.thread(server.group).allSatisfy { $0.delivery == .nearby })
        let photo = try #require(got.first { $0.kind == .image }), voice = try #require(got.first { $0.kind == .voice })
        let crossed = try #require(await b.file(for: photo))
        #expect(crossed.count <= 150 * 1024 && crossed == a.photoData(photo.id))
        #expect(await b.file(for: voice) == sound && voice.durationMs == 42_000)
        #expect(got.first { $0.kind == .location }?.lng == -72.877426)

        server.offline = false
        await b.refresh()
        #expect(server.sent.isEmpty)
        await a.refresh(); await b.refresh()
        #expect(server.sent.count == 4 && server.files["\(server.group)/\(voice.id).m4a"] == sound)
        #expect(b.thread(server.group).count == 4)
    }

    @Test func whatTheServerRefusesSaysNotSentUntilRetried() async throws {
        let air = Air(), server = Server()
        let one = UUID()
        server.members = [one.uuidString.lowercased()]
        let a = air.store(one, "a", server)
        await a.refresh()
        server.refuses = true
        a.send(.sticker("bass"), to: server.group)
        await a.refresh()
        for _ in 0..<20 where a.thread(server.group).last?.delivery != .failed { try await Task.sleep(for: .milliseconds(20)) }
        let m = try #require(a.thread(server.group).last)
        #expect(m.delivery == .failed && a.isOnline)
        server.refuses = false
        await a.refresh()
        #expect(server.sent.isEmpty)
        a.retry(m)
        await a.refresh()
        #expect(server.sent.map(\.id) == [m.id])
    }

    /// A photo that is hard to shrink.
    private func noise(_ side: Int) -> Data {
        let size = CGSize(width: side, height: side)
        let f = UIGraphicsImageRendererFormat.default(); f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).jpegData(withCompressionQuality: 0.95) { c in
            for x in stride(from: 0, to: side, by: 8) { for y in stride(from: 0, to: side, by: 8) {
                UIColor(hue: .random(in: 0...1), saturation: 1, brightness: .random(in: 0...1), alpha: 1).setFill()
                c.fill(CGRect(x: x, y: y, width: 8, height: 8))
            } }
        }
    }

    @Test func onePersonOnTwoPhones() async throws {
        let air = Air(), server = Server()
        let me = UUID(), friend = UUID()
        server.members = [me, friend].map { $0.uuidString.lowercased() }
        let one = air.store(me, "one", server), two = air.store(me, "two", server), b = air.store(friend, "b", server)
        var later: TimeInterval = 0
        func refreshAll() async {
            later += 400
            for s in [one, two, b] { s.offline?.mesh.now = { [later] in .now.addingTimeInterval(later) }; await s.refresh() }
        }
        await refreshAll(); await refreshAll()
        #expect(server.keys[me.uuidString.lowercased()]?.count == 2)
        for s in [one, two, b] { s.setActive(true); s.offline?.mesh.now = { .now } }
        server.offline = true
        for s in [one, two, b] { await s.refresh() }
        air.join("one", "b"); air.join("one", "two")
        #expect(one.send(.text("From phone one"), to: server.group) && two.send(.text("From phone two"), to: server.group))
        #expect(Set(b.thread(server.group).map(\.body)) == ["From phone one", "From phone two"])
        #expect(Set(one.thread(server.group).map(\.body)) == ["From phone one", "From phone two"])
        #expect(two.thread(server.group).allSatisfy { two.isMine($0) })
        #expect(b.thread(server.group).count == 2)

        // Phone two is lost: a new key, and nothing it writes is accepted.
        server.offline = false
        let lost = try #require(two.offline?.myPublicKey)
        #expect(await one.offline?.removeDevice(lost) == true)
        #expect(server.epoch == 2)
        later += 400
        for s in [one, b] { s.offline?.mesh.now = { [later] in .now.addingTimeInterval(later) }; await s.refresh() }
        server.offline = true
        for s in [one, two, b] { s.offline?.mesh.now = { .now }; await s.refresh() }
        // Going online stopped the mesh, so the phones find each other again.
        air.join("one", "b"); air.join("one", "two"); air.join("two", "b")
        #expect(b.offline?.mesh.links.count == 2 && two.offline?.mesh.links.count == 2)
        let before = b.thread(server.group).count
        #expect(two.send(.text("Pretending"), to: server.group))
        #expect(b.thread(server.group).count == before)
        #expect(one.send(.text("Only for us"), to: server.group))
        #expect(!two.thread(server.group).contains { $0.body == "Only for us" })
        #expect(b.thread(server.group).contains { $0.body == "Only for us" })

        // With internet it learns it was removed and forgets its keys.
        server.offline = false
        two.offline?.mesh.now = { .now.addingTimeInterval(5000) }
        await two.refresh()
        #expect(two.offline?.removed == true && two.offline?.canChat(server.group) == false)
    }

    @Test func signingOutClearsThisPhone() async throws {
        let air = Air(), server = Server()
        let me = UUID()
        server.members = [me.uuidString.lowercased()]
        let s = air.store(me, "a", server), other = air.store(me, "b", server)
        await s.refresh(); await other.refresh()
        s.send(.text("hi"), to: server.group)
        await s.signOut()
        #expect(s.squads.isEmpty && s.messages.isEmpty && s.offline?.ready == false)
        #expect(air.vaults["a"]?.items.isEmpty == true)
        #expect(server.keys[me.uuidString.lowercased()] == [try #require(other.offline?.myPublicKey)])
        #expect(server.epoch == 1)
        await s.refresh()
        #expect(s.squads.isEmpty && air.vaults["a"]?.items.isEmpty == true)
    }

    @Test func missingServerFunctionsChangeNothing() async {
        let air = Air(), server = Server()
        let me = UUID()
        server.members = [me.uuidString.lowercased()]
        server.hasKeys = false
        let s = air.store(me, "a", server)
        await s.refresh()
        #expect(s.isOnline && s.squads.count == 1)
        s.setActive(true)
        server.offline = true
        await s.refresh()
        #expect(s.offline?.mesh.isRunning == false && s.link(for: server.group) == .noKey)
    }
}

/// Phones in a room without real Bluetooth.
@MainActor
private final class Air {
    final class Radio: OfflineMeshRadio {
        weak var mesh: OfflineMesh?
        let name: String
        unowned let air: Air
        init(_ name: String, _ air: Air) { self.name = name; self.air = air }
        func start() {}
        func stop() {}
        func limit(_ link: String) -> Int { 182 }
        func send(_ frames: [[UInt8]], on link: String, media: Bool) {
            for f in frames { #expect(f.count <= 182); air.meshes[link]?.received(f, on: name) }
        }
    }

    var meshes: [String: OfflineMesh] = [:]
    var vaults: [String: Vault] = [:]

    func phone(_ name: String, at ms: Int64) -> OfflineMesh {
        let m = OfflineMesh(radio: Radio(name, self))
        m.now = { Date(timeIntervalSince1970: Double(ms) / 1000) }
        meshes[name] = m
        m.start()
        return m
    }

    func store(_ user: UUID, _ name: String, _ server: Server) -> SquadStore {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("mesh-\(UUID())", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let vault = Vault()
        vaults[name] = vault
        let offline = OfflineGroups(userID: user, service: Server.Keys(server, user), vault: vault, radio: Radio(name, self))
        meshes[name] = offline.mesh
        return SquadStore(userID: user, identity: NearbySoftwareKey(), service: server, root: root, watchNetwork: false,
                          radios: false, offline: offline)
    }

    func join(_ a: String, _ b: String) { meshes[a]?.connected(b); meshes[b]?.connected(a) }
}

@MainActor
private final class Vault: OfflineVault {
    var items: [String: Data] = [:]
    func read(_ name: String) throws -> Data? { items[name] }
    func write(_ name: String, _ data: Data) { items[name] = data }
    func delete(_ name: String) { items[name] = nil }
}

@MainActor
private final class Server: SquadServicing {
    final class Keys: OfflineKeyServicing {
        let server: Server
        let user: String
        var mine: String?
        init(_ server: Server, _ user: UUID) { self.server = server; self.user = user.uuidString.lowercased() }
        private func check() throws {
            try server.checkKeys()
            if let mine, server.lost.contains(mine) { throw OfflinePhoneRemoved() }
        }
        func setDeviceKey(_ publicKey: String, name: String) async throws {
            try check()
            mine = publicKey
            if server.keys[user]?.contains(publicKey) != true { server.keys[user, default: []].append(publicKey) }
        }
        func groupKeys(_ groupID: String) async throws -> OfflineGroupKeys {
            try check()
            return OfflineGroupKeys(epochs: [.init(epoch: server.epoch, key: Data(repeating: UInt8(server.epoch), count: 32), retiredAt: nil)],
                                    members: server.members.map { m in .init(id: m, publicKeys: (server.keys[m] ?? []).compactMap { Data(base64Encoded: $0) }) })
        }
        func myDevices() async throws -> [OfflineDevice] { try check(); return (server.keys[user] ?? []).map { OfflineDevice(id: $0) } }
        func removeDevice(_ publicKey: String, lost: Bool) async throws {
            try check()
            server.keys[user]?.removeAll { $0 == publicKey }
            if lost { server.epoch += 1; server.lost.insert(publicKey) }
        }
    }

    let group = UUID().uuidString.lowercased()
    var members: [String] = []
    var keys: [String: [String]] = [:]
    var lost: Set<String> = []
    var epoch: UInt32 = 1
    var hasKeys = true
    var offline = false
    var sent: [SquadMessage] = []

    private func check() throws { if offline { throw URLError(.notConnectedToInternet) } }
    func checkKeys() throws { try check(); if !hasKeys { throw URLError(.badServerResponse) } }
    func mySquads() async throws -> [Squad] {
        try check()
        return [Squad(id: group, name: "Crew", inviteCode: nil, partyName: nil, isOwner: false,
                      members: members.map { SquadMember(id: $0, name: "Asha", avatarPath: nil, role: "member") },
                      lastMessageAt: nil, lastMessage: nil)]
    }
    func create(name: String) async throws -> String { group }
    func join(code: String) async throws -> String { group }
    func leave(_ groupID: String) async throws {}
    func messages(_ groupID: String, me: String) async throws -> [SquadMessage] {
        try check()
        return sent.map { var m = $0; m.delivery = .server; return m }
    }
    func send(_ message: SquadMessage) async throws {
        try check()
        if refuses { throw SquadError.server("No") }
        if !sent.contains(where: { $0.id == message.id }) { sent.append(message) }
    }
    var files: [String: Data] = [:]
    var refuses = false
    func upload(photo: Data, path: String) async throws { try check(); files[path] = photo }
    func download(path: String) async throws -> Data {
        try check()
        guard let data = files[path] else { throw URLError(.fileDoesNotExist) }
        return data
    }
    func registerKey(_ publicKey: String) async throws {}
    func keys(_ users: [String]) async throws -> [String: [String]] { [:] }
}
