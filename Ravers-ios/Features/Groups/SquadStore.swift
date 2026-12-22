//
//  SquadStore.swift
//  Offline Groups state: my groups and their chats, kept on this phone so they open and work offline.
//
//  Sending: every message is signed on the phone, shown at once, passed to group members in range
//  (SquadMesh: Wi-Fi between iPhones, Bluetooth with iPhones and Android) and sent to the server when
//  there's internet. Messages written offline are uploaded by their
//  author when internet comes back; others' messages arrive from the server or hop in from nearby phones.
//  With no internet, text also goes over the mesh shared with Android (OfflineGroups).
//  The chat switches between online and offline by itself (SquadLink).
//

import CryptoKit
import Foundation
import Network
import Observation
import UIKit

@MainActor
@Observable
final class SquadStore {
    private(set) var squads: [Squad] = []
    private(set) var messages: [String: [SquadMessage]] = [:]
    private(set) var isOnline = true { didSet { if oldValue != isOnline { updateOfflineMesh() } } }
    private(set) var loaded = false
    private(set) var error: String?
    /// Bumped when phones in range change, so views re-read `link(for:)`.
    private(set) var peersVersion = 0
    /// Bumped when a photo or voice note moves over Bluetooth.
    private(set) var mediaVersion = 0

    let userID: String
    @ObservationIgnored let mesh: SquadMesh
    /// The mesh shared with Android, used for text while there's no internet.
    @ObservationIgnored let offline: OfflineGroups?
    @ObservationIgnored private var offered: Set<String> = []
    @ObservationIgnored private var pausedPlanned = false
    @ObservationIgnored private let service: SquadServicing
    @ObservationIgnored private let identity: NearbySigning
    @ObservationIgnored private var knownKeys: [String: [String]] = [:]
    @ObservationIgnored private var pinnedKeys: [String: String] = [:]
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var pathOK = true
    @ObservationIgnored private var active = false
    /// Signed out: nothing may be saved again.
    @ObservationIgnored private var closed = false
    @ObservationIgnored private let control: OfflineChatControl
    @ObservationIgnored private var openedOnce = false
    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var keyRegistered = false
    @ObservationIgnored private var delivering: Set<String> = []
    @ObservationIgnored private let stateURL: URL?
    @ObservationIgnored private let mediaDir: URL?

    private static let keepPerGroup = 500

    private struct Saved: Codable {
        var squads: [Squad] = []
        var messages: [String: [SquadMessage]] = [:]
        var knownKeys: [String: [String]] = [:]
        var pinnedKeys: [String: String] = [:]
    }

    init(userID: UUID, identity: NearbySigning, service: SquadServicing? = nil, root: URL? = nil, watchNetwork: Bool = true,
         radios: Bool = true, offline: OfflineGroups? = nil, control: OfflineChatControl? = nil) {
        self.control = control ?? .shared
        let uid = userID.uuidString.lowercased()
        self.userID = uid
        self.identity = identity
        self.service = service ?? SquadService()
        let base = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        stateURL = base?.appendingPathComponent("squads-\(uid).json")
        mediaDir = base?.appendingPathComponent("squad-media-\(uid)", isDirectory: true)
        mesh = SquadMesh(userID: uid, identity: identity, radios: radios)
        // A stubbed server (tests) never talks to the real key service.
        self.offline = offline ?? (service == nil ? OfflineGroups(userID: userID, service: OfflineKeyService(), vault: OfflineKeychain(),
                                                                  radio: radios ? OfflineMeshBluetooth() : nil) : nil)
        if let mediaDir { try? FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true) }
        restore()
        wireMesh()
        wireOfflineMesh()
        if watchNetwork {
            monitor.pathUpdateHandler = { [weak self] path in
                let ok = path.status == .satisfied
                guard let self else { return }
                Task { @MainActor in self.setPath(ok) }
            }
            monitor.start(queue: DispatchQueue(label: "ravers.squads.path"))
        }
    }

    @ObservationIgnored private static var current: SquadStore?

    /// The signed-in account's one store, shared by the screens and by iOS starting the app in the background.
    static func live(userID: UUID, identity: () -> NearbySigning) -> SquadStore {
        if let current, !current.closed, current.userID == userID.uuidString.lowercased() { return current }
        let made = SquadStore(userID: userID, identity: identity())
        current = made
        made.updateOfflineMesh()
        return made
    }

    // MARK: - Reading

    /// Friends groups only; ride, ticket and crew chats open from their own pages.
    var friendGroups: [Squad] { squads.filter(\.isFriends) }
    var radioAccess: OfflineRadioAccess { _ = peersVersion; return offline?.mesh.access ?? .ready }

    func squad(_ id: String) -> Squad? { squads.first { $0.id == id } }
    func thread(_ id: String) -> [SquadMessage] { messages[id] ?? [] }
    func isMine(_ m: SquadMessage) -> Bool { m.senderID == userID }

    func link(for group: String) -> SquadLink {
        _ = peersVersion
        let n = mesh.membersInRange(group).count
        if isOnline { return .online(nearby: n) }
        if n > 0 { return .offlineNearby(n) }
        guard let offline else { return .offlineAlone }
        if offline.removed { return .removed }
        guard offline.canChat(group) else { return .noKey }
        switch offline.mesh.access {
        case .notAllowed: return .notAllowed
        case .off: return .bluetoothOff
        case .ready: break
        }
        let phones = offline.mesh.links.count
        return phones > 0 ? .offlineMesh(phones) : .offlineAlone
    }

    /// Latest shared location per member of a group.
    func latestLocations(_ group: String) -> [SquadMessage] {
        var seen: [String: SquadMessage] = [:]
        for m in thread(group) where m.kind == .location {
            if let old = seen[m.senderID], old.sentAt >= m.sentAt { continue }
            seen[m.senderID] = m
        }
        return seen.values.sorted { $0.sentAt > $1.sentAt }
    }

    // MARK: - Lifecycle

    /// Foreground: look for members nearby and keep in sync. Background: iOS pauses the iPhone link; the mesh shared
    /// with Android goes on when "Keep offline chat on" is on.
    func setActive(_ on: Bool) {
        active = on
        if on, !openedOnce {
            openedOnce = true
            // Bluetooth needs a moment to say whether iOS had kept it going.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard let self else { return }
                self.control.opened(restored: self.offline?.mesh.restored ?? false)
            }
        }
        updateMesh()
        planPaused()
        if on { Task { await refresh() } }
    }

    private func updateMesh() {
        if active && !squads.isEmpty { mesh.start(); mesh.refreshTags() } else if mesh.isRunning { mesh.stop() }
        updateOfflineMesh()
    }

    /// Keeps refreshing while the app is open (call from a .task).
    func run() async {
        while !Task.isCancelled {
            await refresh()
            updateMesh()   // the hour may have turned: new tags
            do { try await Task.sleep(for: .seconds(isOnline ? 20 : 10)) } catch { return }
        }
    }

    private func setPath(_ ok: Bool) {
        let cameBack = ok && !pathOK
        pathOK = ok
        if !ok { isOnline = false }
        if cameBack { Task { await refresh() } }
    }

    private func serverWorked() { if pathOK { isOnline = true } }
    private func serverFailed(_ error: Error) {
        if SquadError.answered(error) { return }   // the server answered: still online
        isOnline = false
    }

    // MARK: - Server sync

    func refresh() async {
        guard pathOK, !refreshing, !closed else { loaded = true; return }
        refreshing = true
        defer { refreshing = false; loaded = true }
        // In the background iOS gives a few seconds; ask for enough to finish.
        let work = active ? UIBackgroundTaskIdentifier.invalid : UIApplication.shared.beginBackgroundTask()
        defer { if work != .invalid { UIApplication.shared.endBackgroundTask(work) } }
        do {
            let fresh = try await service.mySquads()
            guard !closed else { return }
            serverWorked()
            let ids = Set(fresh.map(\.id))
            for gone in squads.map(\.id) where !ids.contains(gone) { messages[gone] = nil }
            squads = fresh
            error = nil
            for s in squads.prefix(12) {
                if let list = try? await service.messages(s.id, me: userID) { merge(list, into: s.id) }
            }
            updateMesh()
            await syncKeys()
            await offline?.refresh(squads)
            await deliverWaiting()
            await cachePhotos()
            save()
        } catch {
            serverFailed(error)
            if squads.isEmpty { self.error = (error as? SquadError)?.errorDescription }
        }
    }

    /// Re-read one group's messages (realtime nudge from the chat screen).
    func refresh(group: String) async {
        guard pathOK else { return }
        do {
            let list = try await service.messages(group, me: userID)
            serverWorked()
            merge(list, into: group)
            save()
        } catch { serverFailed(error) }
    }

    private func merge(_ server: [SquadMessage], into group: String) {
        var byID = Dictionary((messages[group] ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for var m in server {
            if let local = byID[m.id] {
                m.pk = m.pk ?? local.pk
                m.sig = m.sig ?? local.sig
                m.sha = local.sha
                m.size = local.size
                m.durationMs = m.durationMs ?? local.durationMs
            }
            m.delivery = .server
            byID[m.id] = m
        }
        messages[group] = Array(byID.values.sorted { $0.sentAt < $1.sentAt }.suffix(Self.keepPerGroup))
    }

    private func syncKeys() async {
        if !keyRegistered { keyRegistered = (try? await service.registerKey(identity.publicKey)) != nil }
        let ids = Array(Set(squads.flatMap { $0.members.map(\.id) }).subtracting([userID]).sorted().prefix(100))
        guard !ids.isEmpty, let keys = try? await service.keys(ids) else { return }
        for uid in ids {
            let real = keys[uid] ?? []
            knownKeys[uid] = real.isEmpty ? nil : real
            if !real.isEmpty, let pinned = pinnedKeys[uid], !real.contains(pinned) { pinnedKeys[uid] = nil }
            else if !real.isEmpty { pinnedKeys[uid] = nil }
        }
    }

    /// Download recent photos so they show offline and can be passed on to members who missed them.
    private func cachePhotos() async {
        for (_, list) in messages {
            for m in list.suffix(40) where m.hasFile && m.delivery == .server { _ = await file(for: m) }
        }
    }

    // MARK: - Groups

    func create(name: String) async throws -> String {
        guard let clean = SquadText.clean(name, max: 40) else { throw SquadError.server("Give the group a name.") }
        let id = try await service.create(name: clean)
        await refresh()
        return id
    }

    func join(code: String) async throws -> String {
        let clean = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard (4...12).contains(clean.count) else { throw SquadError.server("Enter the code you were sent.") }
        let id = try await service.join(code: clean)
        await refresh()
        return id
    }

    func leave(_ id: String) async throws {
        try await service.leave(id)
        squads.removeAll { $0.id == id }
        messages[id] = nil
        offline?.forget(id)
        updateMesh()
        save()
    }

    // MARK: - Sending

    enum Draft {
        case text(String)
        case sticker(String)
        case photo(Data, caption: String)
        case voice(Data, ms: Int)
        case location(lat: Double, lng: Double, label: String)
    }

    /// Shows the message at once and sends it every way it can. False when there's nothing to send.
    @discardableResult
    func send(_ draft: Draft, to group: String) -> Bool {
        guard let squad = squad(group) else { return false }
        let id = UUID().uuidString.lowercased()
        let now = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded(.down))
        let name = squad.member(userID)?.name ?? "Me"
        var photo: Data?
        var m: SquadMessage
        func make(_ kind: SquadMessageKind, body: String) -> SquadMessage {
            SquadMessage(id: id, groupID: group, senderID: userID, senderName: name, kind: kind, body: body,
                         sentAt: now, delivery: .waiting)
        }
        switch draft {
        case .text(let text):
            guard let body = SquadText.clean(text, max: 2000) else { return false }
            m = make(.text, body: body)
        case .sticker(let sticker):
            guard SquadSticker.find(sticker) != nil else { return false }
            m = make(.sticker, body: "")
            m.sticker = sticker
        case .photo(let data, let caption):
            guard let jpeg = SquadPhoto.prepare(data, maxBytes: isOnline ? SquadPhoto.maxBytes : OfflineGroupProtocol.maxMediaBytes) else { return false }
            photo = jpeg
            m = make(.image, body: SquadText.clean(caption, max: 500) ?? "")
            m.mediaPath = "\(group)/\(id).jpg"
            storeFile(jpeg, for: m)
        case .voice(let sound, let ms):
            guard (1...OfflineGroupProtocol.maxMediaBytes).contains(sound.count), (1...OfflineGroupProtocol.maxVoiceMs).contains(ms) else { return false }
            m = make(.voice, body: "")
            m.durationMs = ms
            m.mediaPath = "\(group)/\(id).m4a"
            storeFile(sound, for: m)
        case .location(let lat, let lng, let label):
            guard (-90...90).contains(lat), (-180...180).contains(lng) else { return false }
            m = make(.location, body: SquadText.clean(label, max: 120) ?? "")
            m.lat = (lat * 1e6).rounded() / 1e6
            m.lng = (lng * 1e6).rounded() / 1e6
        }
        // Signed so nearby phones can check it; if the key can't sign, it still goes online (unsigned).
        if m.kind != .voice, let sig = identity.sign(m.proofText(photo: photo)) { m.pk = identity.publicKey; m.sig = sig }
        if let wire = SquadWire(m, photo: photo), mesh.broadcast(wire) > 0 { m.delivery = .nearby }
        messages[group, default: []].append(m)
        save()
        offerToMesh()
        Task { await deliver(m.id, group: group) }
        return true
    }

    /// "Not sent · tap to retry" and "Stopped at 40% · tap to retry".
    func retry(_ m: SquadMessage) {
        if m.delivery == .failed {
            setDelivery(.waiting, id: m.id, group: m.groupID)
            Task { await deliver(m.id, group: m.groupID) }
        } else if let id = UUID(uuidString: m.id) { offline?.mesh.media.retry(id) }
    }

    /// Sends one of my messages to the server (uploading its photo or voice note first).
    private func deliver(_ id: String, group: String) async {
        guard pathOK, !delivering.contains(id),
              let m = messages[group]?.first(where: { $0.id == id }), m.delivery != .server, m.delivery != .failed, isMine(m) else { return }
        delivering.insert(id)
        defer { delivering.remove(id) }
        do {
            if m.hasFile {
                guard let path = m.mediaPath, let data = fileData(m) else { return }
                try await service.upload(photo: data, path: path)
            }
            try await service.send(m)
            serverWorked()
            setDelivery(.server, id: id, group: group)
        } catch is SquadError {
            setDelivery(.failed, id: id, group: group)
        } catch {
            serverFailed(error)
        }
    }

    private func deliverWaiting() async {
        for (group, list) in messages {
            for m in list where isMine(m) && m.delivery != .server && m.delivery != .failed { await deliver(m.id, group: group) }
        }
    }

    private func setDelivery(_ d: SquadDelivery, id: String, group: String) {
        guard let i = messages[group]?.firstIndex(where: { $0.id == id }) else { return }
        messages[group]?[i].delivery = d
        save()
    }

    // MARK: - Nearby (mesh)

    private func wireMesh() {
        mesh.groupIDs = { [weak self] in self?.squads.map(\.id) ?? [] }
        mesh.sharedGroups = { [weak self] uid in
            self?.squads.filter { $0.isMember(uid) }.map(\.id) ?? []
        }
        mesh.allowPeer = { [weak self] uid, key in
            guard let self, self.squads.contains(where: { $0.isMember(uid) }) else { return false }
            return self.trust(uid, key: key)
        }
        mesh.inventory = { [weak self] group in
            guard let self else { return [] }
            return self.thread(group).reversed().filter { $0.sig != nil && ($0.kind != .image || self.photoData($0.id) != nil) }
                .prefix(300).map(\.id)
        }
        mesh.wire = { [weak self] group, id in
            guard let self, let m = self.thread(group).first(where: { $0.id == id }) else { return nil }
            return SquadWire(m, photo: m.kind == .image ? self.photoData(id) : nil)
        }
        mesh.onMessage = { [weak self] wire, _ in self?.accept(wire) ?? false }
        mesh.onPeersChanged = { [weak self] in
            guard let self else { return }
            self.peersVersion &+= 1
            // A member came into range: anything of mine still waiting goes to them now.
            for (_, list) in self.messages {
                for m in list where self.isMine(m) && m.delivery == .waiting {
                    let photo = m.kind == .image ? self.photoData(m.id) : nil
                    if let w = SquadWire(m, photo: photo), self.mesh.broadcast(w) > 0 {
                        self.setDelivery(.nearby, id: m.id, group: m.groupID)
                    }
                }
            }
        }
    }

    /// A key is trusted for an account when the server has it, or (never seen online) it's the first one seen.
    private func trust(_ uid: String, key: String) -> Bool {
        if let real = knownKeys[uid], !real.isEmpty { return real.contains(key) }
        if let pinned = pinnedKeys[uid] { return pinned == key }
        pinnedKeys[uid] = key
        save()
        return true
    }

    /// Checks a message that came from a nearby phone. True when it's new and valid (it's then passed on).
    func accept(_ wire: SquadWire) -> Bool {
        takePhoto(wire)
        guard var m = wire.message, UUID(uuidString: m.id) != nil, let squad = squad(m.groupID),
              squad.isMember(m.senderID), !(messages[m.groupID] ?? []).contains(where: { $0.id == m.id }),
              let key = m.pk, trust(m.senderID, key: key),
              NearbyProof.verify(m.proofText(photo: wire.photo), signature: m.sig, publicKey: key) else { return false }
        // The content must be what the server would accept, and the time believable.
        guard m.sentAt <= .now.addingTimeInterval(300), m.sentAt >= .now.addingTimeInterval(-7 * 86_400) else { return false }
        switch m.kind {
        case .text: guard SquadText.clean(m.body, max: 2000) == m.body else { return false }
        case .image:
            guard let photo = wire.photo, photo.count <= SquadPhoto.maxBytes, UIImage(data: photo) != nil,
                  m.body.isEmpty || SquadText.clean(m.body, max: 500) == m.body else { return false }
            storeFile(photo, for: m)
            m.mediaPath = "\(m.groupID)/\(m.id).jpg"
        case .voice: return false
        case .sticker: guard m.body.isEmpty, let s = m.sticker, s.range(of: "^[a-z0-9_]{1,32}$", options: .regularExpression) != nil else { return false }
        case .location:
            guard let lat = m.lat, let lng = m.lng, (-90...90).contains(lat), (-180...180).contains(lng),
                  m.body.isEmpty || SquadText.clean(m.body, max: 120) == m.body else { return false }
        }
        m.senderName = squad.member(m.senderID)?.name ?? "Raver"
        m.delivery = .nearby
        messages[m.groupID, default: []].append(m)
        messages[m.groupID]?.sort { $0.sentAt < $1.sentAt }
        save()
        return true
    }

    /// An iPhone in range has the photo of a message that came over the mesh without it yet.
    private func takePhoto(_ wire: SquadWire) {
        guard let photo = wire.photo, let id = wire.id?.lowercased(), let group = wire.group?.lowercased(),
              let m = thread(group).first(where: { $0.id == id }), m.kind == .image, let sha = m.sha,
              Data(SHA256.hash(data: photo)).base64EncodedString() == sha, fileData(m) == nil else { return }
        storeFile(photo, for: m)
        mediaVersion &+= 1
    }

    // MARK: - Mesh shared with Android

    private func wireOfflineMesh() {
        control.onChange = { [weak self] in self?.updateOfflineMesh() }
        offline?.mesh.onWake = { [weak self] in self?.control.tick() }
        offline?.onMessage = { [weak self] in self?.accept($1, group: $0) }
        offline?.mesh.onPhonesChanged = { [weak self] in
            self?.peersVersion &+= 1
            self?.markOffered()
        }
        guard let media = offline?.mesh.media else { return }
        // Only a file of that very group: a request under another group's key gets nothing.
        media.file = { [weak self] group, id in
            guard let self, let m = self.thread(group.uuidString.lowercased()).first(where: { $0.id == id.uuidString.lowercased() }) else { return nil }
            return self.fileData(m)
        }
        media.onDone = { [weak self] group, id, data in
            guard let self, let m = self.thread(group.uuidString.lowercased()).first(where: { $0.id == id.uuidString.lowercased() }) else { return }
            self.storeFile(data, for: m)
        }
        media.onChange = { [weak self] in
            guard let self else { return }
            self.mediaVersion &+= 1
            self.markFiles()
            self.planPaused()
        }
    }

    /// How a photo or voice note is moving over Bluetooth, or nil when it isn't.
    func transfer(_ m: SquadMessage) -> SquadTransfer? {
        _ = mediaVersion
        guard m.hasFile, let id = UUID(uuidString: m.id), let media = offline?.mesh.media else { return nil }
        if let p = media.receiving(id) { return SquadTransfer(p) }
        guard isMine(m), m.delivery == .waiting, let size = m.size else { return nil }
        return media.sending(id, size: size).map(SquadTransfer.init)
    }

    /// In the background: if a photo stops coming in, iOS may have paused RAVERS, so the user is told.
    private func planPaused() {
        guard let media = offline?.mesh.media else { return }
        if active || !media.isReceiving {
            if pausedPlanned { OfflineNotifier.shared.clearPaused() }
            pausedPlanned = false
        } else if media.isMoving {
            OfflineNotifier.shared.pausedSoon()
            pausedPlanned = true
        }
    }

    /// Runs while the app is open with no internet, and in the background with "Keep offline chat on".
    private func updateOfflineMesh() {
        guard let offline, !closed else { return }
        control.tick()
        offline.mesh.inBackground = !active
        if offlineMeshRuns(keepOn: control.keepOn, appOpen: active, online: isOnline, ready: offline.ready && !squads.isEmpty) {
            offline.mesh.start()
            control.meshRunning()
            offerToMesh()
            fetchFiles()
        } else { offline.mesh.stop() }
    }

    /// Photos and voice notes that were still on their way when the app closed.
    private func fetchFiles() {
        let oldest = Date.now.addingTimeInterval(-Double(OfflineGroupProtocol.maxAgeMs) / 1000)
        for list in messages.values { for m in list where m.sha != nil && m.sentAt > oldest { fetch(m) } }
    }

    private func fetch(_ m: SquadMessage) {
        guard let sha = m.sha.flatMap({ Data(base64Encoded: $0) }), let size = m.size, let url = fileURL(m),
              !FileManager.default.fileExists(atPath: url.path), let id = UUID(uuidString: m.id), let group = UUID(uuidString: m.groupID) else { return }
        offline?.mesh.media.want(group: group, id: id, sha: Array(sha), size: size)
    }

    /// Hands my messages that haven't reached the server to the mesh, once each. It keeps them for phones that come later.
    private func offerToMesh() {
        guard let offline, offline.mesh.isRunning else { return }
        let oldest = Date.now.addingTimeInterval(-Double(OfflineGroupProtocol.maxAgeMs) / 1000)
        for (group, list) in messages {
            for m in list where isMine(m) && m.delivery != .server && m.delivery != .failed && m.sentAt > oldest && !offered.contains(m.id) {
                guard offline.canChat(group), let id = UUID(uuidString: m.id), let content = content(m),
                      offline.send(id: id, body: m.body, sentAt: m.sentAt, group: group, content: content) else { continue }
                offered.insert(m.id)
            }
        }
        markOffered()
    }

    /// With a phone connected, what the mesh holds has been handed over.
    private func markOffered() {
        guard let offline, !offline.mesh.links.isEmpty else { return }
        for (group, list) in messages {
            for m in list where m.delivery == .waiting && !m.hasFile && offered.contains(m.id) { setDelivery(.nearby, id: m.id, group: group) }
        }
    }

    /// A file of mine that another phone has whole counts as handed over.
    private func markFiles() {
        guard let media = offline?.mesh.media else { return }
        for (group, list) in messages {
            for m in list where m.delivery == .waiting && m.hasFile {
                if let id = UUID(uuidString: m.id), let size = m.size, let p = media.sending(id, size: size), p.done == p.total {
                    setDelivery(.nearby, id: m.id, group: group)
                }
            }
        }
    }

    /// What the message carries. A photo sent with internet may be larger than Bluetooth takes, so it is shrunk here.
    private func content(_ m: SquadMessage) -> OfflineGroupProtocol.Content? {
        switch m.kind {
        case .text: return .text
        case .sticker: return m.sticker.map { .sticker($0) }
        case .location:
            guard let lat = m.lat, let lng = m.lng else { return nil }
            return .location(lat: Int32((lat * 1e6).rounded()), lng: Int32((lng * 1e6).rounded()))
        case .image, .voice:
            guard !delivering.contains(m.id), var data = fileData(m), let i = messages[m.groupID]?.firstIndex(where: { $0.id == m.id }) else { return nil }
            if data.count > OfflineGroupProtocol.maxMediaBytes {
                guard m.kind == .image, let small = SquadPhoto.prepare(data, maxBytes: OfflineGroupProtocol.maxMediaBytes) else { return nil }
                data = small
                storeFile(small, for: m)
                if let sig = identity.sign(m.proofText(photo: small)) { messages[m.groupID]?[i].pk = identity.publicKey; messages[m.groupID]?[i].sig = sig }
            }
            let sha = Array(SHA256.hash(data: data))
            messages[m.groupID]?[i].sha = Data(sha).base64EncodedString()
            messages[m.groupID]?[i].size = data.count
            save()
            return m.kind == .image ? .photo(sha: sha, size: data.count) : .voice(sha: sha, size: data.count, ms: m.durationMs ?? 1)
        }
    }

    /// A message the mesh opened and checked. Only its author uploads it.
    private func accept(_ m: OfflineGroupProtocol.Message, group: String) {
        let id = m.id.uuidString.lowercased(), sender = m.sender.uuidString.lowercased()
        let body = SquadText.clean(m.body, max: OfflineGroupProtocol.maxCharacters)
        guard let member = squad(group)?.member(sender), !thread(group).contains(where: { $0.id == id }),
              body != nil || m.content != .text else { return }
        func make(_ kind: SquadMessageKind) -> SquadMessage {
            SquadMessage(id: id, groupID: group, senderID: sender, senderName: member.name, kind: kind, body: body ?? "",
                         sentAt: Date(timeIntervalSince1970: Double(m.sentAtMs) / 1000), delivery: .nearby)
        }
        var new: SquadMessage
        switch m.content {
        case .text: new = make(.text)
        case .photo(let sha, let size):
            new = make(.image)
            new.mediaPath = "\(group)/\(id).jpg"
            new.sha = Data(sha).base64EncodedString(); new.size = size
        case .voice(let sha, let size, let ms):
            new = make(.voice)
            new.mediaPath = "\(group)/\(id).m4a"
            new.sha = Data(sha).base64EncodedString(); new.size = size; new.durationMs = ms
        case .sticker(let s): new = make(.sticker); new.sticker = s
        case .location(let lat, let lng): new = make(.location); new.lat = Double(lat) / 1e6; new.lng = Double(lng) / 1e6
        }
        messages[group, default: []].append(new)
        fetch(new)
        // Written on my other phone: that phone hands it to the mesh.
        if sender == userID { offered.insert(id) } else { announce(id: id, group: group) }
        messages[group] = Array(messages[group, default: []].sorted { $0.sentAt < $1.sentAt }.suffix(Self.keepPerGroup))
        save()
    }

    private func announce(id: String, group: String) {
        guard !(active && control.openChat == group), let m = thread(group).first(where: { $0.id == id }) else { return }
        OfflineNotifier.shared.show(group: group, name: squad(group)?.name ?? "Your group", sender: m.senderName, preview: m.preview)
    }

    func chatOpened(_ group: String) { control.openChat = group; OfflineNotifier.shared.clear(group: group) }
    func chatClosed(_ group: String) { if control.openChat == group { control.openChat = nil } }

    // MARK: - Photos and voice notes

    private func fileURL(_ m: SquadMessage) -> URL? {
        guard UUID(uuidString: m.id) != nil, m.hasFile else { return nil }
        return mediaDir?.appendingPathComponent("\(m.id.lowercased()).\(m.kind == .voice ? "m4a" : "jpg")")
    }

    private func fileData(_ m: SquadMessage) -> Data? { fileURL(m).flatMap { try? Data(contentsOf: $0) } }

    func photoData(_ id: String) -> Data? {
        guard UUID(uuidString: id) != nil else { return nil }
        return mediaDir.flatMap { try? Data(contentsOf: $0.appendingPathComponent("\(id.lowercased()).jpg")) }
    }

    private func storeFile(_ data: Data, for m: SquadMessage) {
        guard !closed, let url = fileURL(m) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        if let id = UUID(uuidString: m.id), !isMine(m) { offline?.mesh.media.cancel(id) }
    }

    /// The photo or voice note of a message: from this phone, or downloaded when online.
    func file(for m: SquadMessage) async -> Data? {
        if let data = fileData(m) { return data }
        guard pathOK, let path = m.mediaPath, let data = try? await service.download(path: path), data.count <= SquadPhoto.maxBytes else { return nil }
        storeFile(data, for: m)
        return data
    }

    func photo(for m: SquadMessage) async -> UIImage? { await file(for: m).flatMap { UIImage(data: $0) } }

    // MARK: - Signing out

    /// Takes this phone off my offline chat phones and removes the group chats kept here.
    func signOut() async {
        closed = true
        active = false
        control.setKeepOn(false)
        OfflineNotifier.shared.clear(groups: squads.map(\.id))
        mesh.stop()
        squads = []
        messages = [:]
        if let stateURL { try? FileManager.default.removeItem(at: stateURL) }
        if let mediaDir { try? FileManager.default.removeItem(at: mediaDir) }
        await offline?.signOut()
    }

    // MARK: - Saving

    private func restore() {
        guard let stateURL, let data = try? Data(contentsOf: stateURL),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        squads = saved.squads
        messages = saved.messages
        knownKeys = saved.knownKeys
        pinnedKeys = saved.pinnedKeys
        loaded = !squads.isEmpty
    }

    private func save() {
        guard let stateURL, !closed else { return }
        let saved = Saved(squads: squads, messages: messages, knownKeys: knownKeys, pinnedKeys: pinnedKeys)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to: stateURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
