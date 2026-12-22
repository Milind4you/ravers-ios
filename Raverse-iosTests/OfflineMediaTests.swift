import AVFoundation
import CryptoKit
import Foundation
import Testing
@testable import Ravers_ios

/// Photos, voice notes, stickers and pins over the mesh. The same cases as Android MeshMediaTest.kt.
@MainActor
struct OfflineMediaTests {
    private typealias P = OfflineGroupProtocol
    private let group = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
    private let id = UUID(uuidString: "01234567-89ab-cdef-0123-456789abcdef")!
    private let key = [UInt8](0..<32)
    private let photo = Data((0..<150 * 1024).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 8) })

    // Made by the Android app (MeshMediaTest.printBytesForTheIPhoneTest).
    private static let photo = "010010111111112222333344445555555555550200040000000303000c0708090a0b0c0d0e0f1011120400cc52622abf6d35983bcfc4c15cf1efca98ccb02d367c73dd598126d01505a2dbd8b1a31343d6199dea58a530d95880d4ffdb5cf171c45795febdf66ac80bf66371aec869db03baa96c515a948b9f78020de49aff17b12d58af87799454603d19f477b37e12bbd9221c17d771c448999ea3795e4b011847982e4c72a13235f6ff2ae479d58874ab70ff917b7409e8ae53a06cb8a3a733fc7ae12947791ae7f55d259f2c7f9e526385882757032fa4e8057801961bebf475e3f303a4976217235000664042bbc1f11b345abee60c"
    private static let voice = "010010111111112222333344445555555555550200040000000303000c0708090a0b0c0d0e0f1011120400c652612abf6d35983bcfc4c15cf1efca98ccb02d367c73dd598126d01505a2dbd8b1a31343d6199dea58a530d95880d4ffdb5cf171c45795febdf66ac80bf66371aec869db03baa96c515a9481d92204b87e33aa7b2d4e8935d7dc76da3027d51de409db4563dd0d721c632c0361114aa02cab764b17ec102898eead2e278de22bfd2798db6da1c5d52d3276d9c85fbca73786780488eb6a5af559d2df40c09996d2bf6f3ab07757774958d707a4f1f811c2e29d10dabed74f660f23bcf8c3560c4b958be0180d"
    private static let sticker = "010010111111112222333344445555555555550200040000000303000c0708090a0b0c0d0e0f1011120400a752602abf6d35983bcfc4c15cf1efca98ccb02d367c73dd598126d01505a2dbd8b1a31343d6199dea58a530d95880d4ffdb5cf171c45795febdf66ac80bf66371aec869db03baa96c515a9481d9030911ffcacc14be2b3d46568a15e29907bc6377373be4af2c5d07c3bae5a3ba5393796fe92c18b1cdd1e69a0b65553ee839087e0166b96358cda08efd750a27d3a1387cc3940ff1299259652345ba8599c1365a3309397b4295"
    private static let location = "010010111111112222333344445555555555550200040000000303000c0708090a0b0c0d0e0f1011120400b052672abf6d35983bcfc4c15cf1efca98ccb02d367c73dd598126d01505a2dbd8b1a31343d6199dea58a530d95880d4ffdb5cf171c45795febdf66ac80bf66371aec869db03baa96c515a948bae63190bf9d4b34af7345883ef816927a293196d5688ffca37be71fe3b67c7209d8d1ab92c046693ebf6cd9db0038f420d87fc6030b24cc10785de958a8b119a676aa2afcd793df3c37297e6f34f9a6adc5ea649287481959c0085d48d47557753df9953"
    private static let chunk = "0111111111222233334444555555555555000000030123456789abcdef0123456789abcdef000100020708090a0b0c0d0e0f101112003279cf7c0747c75a729a24e8d51d6c613ee5ffb2bc0085258367a387215b592f3c6130a3cff3c170dc411e1097fde627e572d2fd4e6caed062cc1c5891da3311020f4d25e98094e4bb0e1a4597f3fc301b31d173fcfe2c460bd076f5994d4c16bcf5df036bfdb89990897b680df41fffe2b488c341eb4884bb787110fdb50674210f105fc3123debcfc8f64f2606ed76c748c5bd0a76d7970c233f1ccfeba0dab889096463fddc7315617fdf909dfb0b98dd98b4b916ee54844872c30fc16bf42332f47364737e0d9194f894ab61161770b96050a630263e0bde18fa13e9ef58a2ac9307698cde088b94e0550bd314e00e9dbb3d3d45dcd094015a7149b4be2481826c2f687bc40eb85dff058558fe8fdfc6fc3f65044a3451a69f7f76b3e760da6dbc54a7538bfe08968d347b91f4ae36f2ca0e1df6d6458183b17e2c4a75f2d24e91de7cbcc116637be857592a99abeaa7316e7cdce8d264a215bb8fcf42145599403d00c34f7e870bb10349e97d31fdb4a80cda85206b6a7639e0efbfbe3bedd2b3bd3be891738bc2beaa7771cebf1ee76c2ee133fccaeebf579b9c52a25b1a976ac92396b69220bc802319a49644968f4146cf2082968631d9077e1c438064187729ba3f5d8a5bc771c6a263e4b27bc4d91f76f4bd73def1a7e2b9873f9dd6caa17542a013f07fd4a8d818d6e3009a03771ceda64d8c80a4226a9039482f65112b57be8cb97737cab2ccb654c09e46397c006514c7897b29fcca62f30103266f4f2b962e8246dc61106a8f4a89607552e0ee72b318e38d5f075ea8e0f53b4a85a9ae64150139e3d5a62f0382f8e52926b2881b8f4c6dc99c39d7987c3b69f453f605e3df1d2b75f676cb4ef5d2532aab78a473dc787e665e55101c8dca80573b318a4d39285ffcd80c544191a7637f2c75780b610529b06aa2c33a3e484d74d787e8e840389ab0ed9b83b28fe852832cb0730321ce8d7c95a11a6a49877c3e7a3f6ba5dcde873ff9d8856ea2da2e94fbb95a43dbc5a4e0f6e6e88ff29ffabece96e7286254d6726cde4575c089f128cacb1a4b234179a8dabf34dc7375edb7d9a6a2d460aa0b0d5a0e6863d8e06c752a5f5f96bcd73f6f40bad9f9ce6a6935cfeaefc8ade951f86b6c1d708af9feb8bed126265bc5b7d6f4bf8ee76adb5be28a71602981f6ffee0b214f79eb191c4105a2aece3c323b91ad4e917e9392072362c9f6d02e94342191f301662c53a5ca3227b4de025d4adc183b786541b30af376c9bc915374187827823aa0aaaca380c34747fc05d7"
    private static let want = "01111111112222333344445555555555550123456789abcdef0123456789abcdef00260000000000000a01"

    private func bytes(_ hex: String) -> [UInt8] {
        let c = Array(hex)
        return stride(from: 0, to: c.count, by: 2).map { UInt8(String(c[$0...$0 + 1]), radix: 16)! }
    }

    @Test func sameBytesAsAndroid() throws {
        let small = (0..<5000).map { UInt8($0 % 251) }
        let sha = Array(SHA256.hash(data: Data(small)))
        let expected: [(String, P.Content, String)] = [
            (Self.photo, .photo(sha: sha, size: 5000), "Front left"), (Self.voice, .voice(sha: sha, size: 5000, ms: 4200), ""),
            (Self.sticker, .sticker("drop_fire"), ""), (Self.location, .location(lat: 19_076_090, lng: -72_877_426), "within 8 m"),
        ]
        for (hex, content, body) in expected {
            let e = try #require(P.Envelope(bytes(hex)))
            let m = try #require(P.open(e, key: key))
            #expect(m.content == content && m.body == body)
            #expect(P.verify(m, group: group, epoch: 3))
            #expect(try P.seal(m, group: group, epoch: 3, key: key, nonce: e.nonce) == bytes(hex))
            var moved = m
            moved.content = .sticker("lost")
            #expect(!P.verify(moved, group: group, epoch: 3))
        }
        let c = try #require(P.Chunk(bytes(Self.chunk)))
        #expect(c.index == 1 && c.total == 2 && P.openChunk(c, key: key) == Array(small[4096...]))
        #expect(try P.sealChunk(group: group, epoch: 3, key: key, id: id, index: 1, total: 2, plain: Array(small[4096...]), nonce: c.nonce) == bytes(Self.chunk))
        let w = try #require(P.Want(bytes(Self.want)))
        #expect(w.group == group && w.id == id && w.total == 38 && w.mask == 0b1010_0000_0001 && w.encoded() == bytes(Self.want))
    }

    @Test func badMessagesAreRefused() {
        let sha = [UInt8](repeating: 1, count: 32)
        for c in [P.Content.photo(sha: sha, size: 150 * 1024 + 1), .voice(sha: sha, size: 10, ms: 61_001), .sticker("Bad id"), .location(lat: 90_000_001, lng: 0)] {
            #expect(P.Content(code: c.code, meta: c.meta) == nil)
        }
        #expect(P.Want(P.Want(group: group, id: id, total: 3, mask: 0b1101).encoded()) == nil)
        #expect(P.Want(P.Want(group: group, id: id, total: 65, mask: 1).encoded()) == nil)
        let good = bytes(Self.chunk)
        for n in stride(from: 0, to: good.count, by: 7) { _ = P.Chunk(Array(good.prefix(n))) }
    }

    @Test func aPhotoCrossesPieceByPiece() {
        let r = Room(key), a = r.phone("a"), b = r.phone("b")
        a.files[id] = photo
        b.want(group, id, photo)
        #expect(b.media.receiving(id) == .init(done: 0, total: 38))
        r.join(a, b)
        #expect(b.files[id] == photo && b.media.receiving(id) == nil)
        #expect(a.media.sending(id, size: photo.count) == .init(done: 38, total: 38))
        #expect(a.chunksSent == 38)
    }

    @Test func aPhoneOutsideTheGroupPassesPiecesOn() {
        let r = Room(key), a = r.phone("a"), b = r.phone("b", member: false), c = r.phone("c")
        a.files[id] = photo
        r.join(a, b); r.join(b, c)
        c.want(group, id, photo)
        r.wait(20)
        #expect(c.files[id] == photo && b.files[id] == nil)
        r.part(a, b)
        let d = r.phone("d")
        d.want(group, id, photo)
        r.join(b, d)
        r.wait(10)
        #expect(d.files[id] == photo && a.chunksSent == 38)
    }

    @Test func lostPiecesAreAskedForAgain() {
        let r = Room(key), a = r.phone("a"), b = r.phone("b")
        a.files[id] = photo
        var n = 0
        a.keeps = { n += 1; return n % 5 != 0 }
        r.join(a, b)
        b.want(group, id, photo)
        #expect((1...37).contains(b.media.receiving(id)?.done ?? 0))
        r.wait(120)
        #expect(b.files[id] == photo && a.chunksSent <= 60)
    }

    @Test func aBrokenLinkGoesOnWithAnotherPhoneAndRetryWorks() {
        let r = Room(key), a = r.phone("a"), b = r.phone("b"), c = r.phone("c")
        a.files[id] = photo; c.files[id] = photo
        var n = 0
        a.keeps = { n += 1; return n <= 10 }
        r.join(a, b)
        b.want(group, id, photo)
        #expect(b.media.receiving(id)?.done == 10)
        r.part(a, b)
        r.wait(61)
        #expect(b.media.receiving(id)?.stalled == true)
        b.media.retry(id)
        #expect(b.media.receiving(id) == .init(done: 10, total: 38))
        r.join(b, c)
        #expect(b.files[id] == photo && c.chunksSent == 28)
    }

    /// The real encoder with the app's settings: a full minute must fit through Bluetooth and play again.
    @Test func aFullMinuteOfVoiceFits() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        try autoreleasepool {
            let file = try AVAudioFile(forWriting: url, settings: SquadRecorder.settings)
            let one = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 16_000))
            one.frameLength = 16_000
            for _ in 0..<60 {
                for i in 0..<16_000 { one.floatChannelData![0][i] = .random(in: -0.8...0.8) }
                try file.write(from: one)
            }
        }
        let data = try Data(contentsOf: url)
        #expect(data.count > 20_000 && data.count <= P.maxMediaBytes, "\(data.count) bytes")
        #expect(abs(try AVAudioPlayer(data: data).duration - 60) < 1)
    }

    @Test func wrongPiecesAreThrownAway() {
        let r = Room(key), a = r.phone("a"), b = r.phone("b"), c = r.phone("c")
        var wrong = photo
        wrong[70_000] &+= 1
        a.files[id] = wrong; c.files[id] = photo
        r.join(a, b)
        b.want(group, id, photo)
        #expect(b.files[id] == nil)
        r.join(b, c)
        r.wait(10)
        #expect(b.files[id] == photo)
    }
}

/// Phones in a room, with the real packets and pieces but no Bluetooth.
@MainActor
private final class Room {
    final class Phone: OfflineMeshRadio {
        weak var mesh: OfflineMesh?
        let name: String
        /// Strong on purpose: the mesh's one second timer may still run after the test.
        let room: Room
        var files: [UUID: Data] = [:]
        var chunksSent = 0
        /// False loses that chunk on its way out.
        var keeps: () -> Bool = { true }
        var core: OfflineMesh!
        var media: OfflineMeshMedia { core.media }

        init(_ name: String, member: Bool, _ room: Room) {
            self.name = name; self.room = room
            core = OfflineMesh(radio: self)
            core.now = { room.time }
            media.file = { [unowned self] in files[$1] }
            media.onDone = { [unowned self] in files[$1] = $2 }
            guard member else { core.start(); return }
            let key = room.key
            media.seal = { try? OfflineGroupProtocol.sealChunk(group: $0, epoch: 3, key: key, id: $1, index: $2, total: $3, plain: $4) }
            media.open = { OfflineGroupProtocol.openChunk($0, key: key) }
            core.start()
        }
        func start() {}
        func stop() {}
        func limit(_ link: String) -> Int { 182 }
        func send(_ frames: [[UInt8]], on link: String, media: Bool) {
            if media { chunksSent += 1; if !keeps() { return } }
            for f in frames { room.phones[link]?.core.received(f, on: name) }
        }
        func want(_ group: UUID, _ id: UUID, _ data: Data) {
            media.want(group: group, id: id, sha: Array(SHA256.hash(data: data)), size: data.count)
        }
    }

    let key: [UInt8]
    var time = Date(timeIntervalSince1970: 1_800_000_000)
    var phones: [String: Phone] = [:]
    init(_ key: [UInt8]) { self.key = key }
    func phone(_ name: String, member: Bool = true) -> Phone { let p = Phone(name, member: member, self); phones[name] = p; return p }
    func join(_ a: Phone, _ b: Phone) { a.core.connected(b.name); b.core.connected(a.name); wait(7) }
    func part(_ a: Phone, _ b: Phone) { a.core.disconnected(b.name); b.core.disconnected(a.name) }
    func wait(_ seconds: Int) { for _ in 0..<seconds { time += 1; phones.values.forEach { $0.media.tick() } } }
}
