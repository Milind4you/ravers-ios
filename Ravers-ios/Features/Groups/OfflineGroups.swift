//
//  OfflineGroups.swift
//  Group keys for the Bluetooth mesh shared with Android: fetched while online, kept in the Keychain, used to
//  seal and open messages with no internet. SquadStore owns one and shows what it opens in the group chat.
//

import CryptoKit
import Foundation
import Supabase
import UIKit

@MainActor
protocol OfflineKeyServicing {
    /// Registers this phone's Ed25519 public key (base64).
    func setDeviceKey(_ publicKey: String, name: String) async throws
    func groupKeys(_ groupID: String) async throws -> OfflineGroupKeys
    func myDevices() async throws -> [OfflineDevice]
    /// `lost`: every group gets a new key and that phone is shut out. Otherwise (signing out) it just leaves the list.
    func removeDevice(_ publicKey: String, lost: Bool) async throws
}

/// One phone of mine that uses offline chat.
nonisolated struct OfflineDevice: Decodable, Identifiable, Equatable {
    var id: String
    var name: String?
    var lastSeen: Date?

    init(id: String, name: String? = nil, lastSeen: Date? = nil) { self.id = id; self.name = name; self.lastSeen = lastSeen }

    private enum Keys: String, CodingKey { case public_key, name, last_seen_at }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decode(String.self, forKey: .public_key)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        lastSeen = try c.decodeIfPresent(String.self, forKey: .last_seen_at).flatMap { CommunityService.parseDate($0) }
    }
}

/// This phone was marked as lost: it may not have group keys until its owner signs in again.
nonisolated struct OfflinePhoneRemoved: Error {}

/// `community_set_device_key`, `community_group_key`, `community_my_devices` and `community_remove_device`
/// (Android migration 202612220037_offline_chat_v2.sql).
@MainActor
final class OfflineKeyService: OfflineKeyServicing {
    private struct Refused: Error {}
    private struct Reply: Decodable { let ok: Bool; let code: String?; let devices: [OfflineDevice]? }

    private func call(_ name: String, _ params: [String: AnyJSON] = [:]) async throws -> Data {
        do {
            return try await SupabaseManager.shared.makeClient().rpc(name, params: params).execute().data
        } catch let error as PostgrestError where error.hint == "DEVICE_REMOVED" {
            throw OfflinePhoneRemoved()
        }
    }

    private func reply(_ data: Data) throws -> Reply {
        let r = try JSONDecoder().decode(Reply.self, from: data)
        if r.code == "DEVICE_REMOVED" { throw OfflinePhoneRemoved() }
        guard r.ok || r.code == "NOT_FOUND" else { throw Refused() }
        return r
    }

    func setDeviceKey(_ publicKey: String, name: String) async throws {
        _ = try reply(await call("community_set_device_key", ["p_key": .string(publicKey), "p_name": .string(name)]))
    }

    func groupKeys(_ groupID: String) async throws -> OfflineGroupKeys {
        guard let keys = Self.decode(try await call("community_group_key", ["p_group": .string(groupID)])) else { throw Refused() }
        return keys
    }

    func myDevices() async throws -> [OfflineDevice] { try reply(await call("community_my_devices")).devices ?? [] }

    func removeDevice(_ publicKey: String, lost: Bool) async throws {
        _ = try reply(await call("community_remove_device", ["p_key": .string(publicKey), "p_lost": .bool(lost)]))
    }

    nonisolated static func decode(_ data: Data) -> OfflineGroupKeys? {
        struct Reply: Decodable {
            struct Old: Decodable { let epoch: UInt32; let key: String; let retired_at: String? }
            struct Member: Decodable { let user_id: String; let public_key: String?; let public_keys: [String]? }
            let ok: Bool; let epoch: UInt32?; let key: String?; let previous: [Old]?; let members: [Member]?
        }
        guard let r = try? JSONDecoder().decode(Reply.self, from: data), r.ok, let epoch = r.epoch,
              let key = r.key.flatMap({ Data(base64Encoded: $0) }), key.count == 32 else { return nil }
        let old = (r.previous ?? []).compactMap { o -> OfflineGroupKeys.Epoch? in
            guard let k = Data(base64Encoded: o.key), k.count == 32 else { return nil }
            return .init(epoch: o.epoch, key: k, retiredAt: o.retired_at.flatMap { CommunityService.parseDate($0) } ?? .now)
        }
        return OfflineGroupKeys(
            epochs: [.init(epoch: epoch, key: key, retiredAt: nil)] + old,
            members: (r.members ?? []).map { m in
                .init(id: m.user_id.lowercased(),
                      publicKeys: (m.public_keys ?? m.public_key.map { [$0] } ?? []).compactMap { Data(base64Encoded: $0) })
            })
    }
}

/// Small secrets by name. Throws when they can't be read right now, which is different from "none saved".
@MainActor
protocol OfflineVault: AnyObject {
    func read(_ name: String) throws -> Data?
    func write(_ name: String, _ data: Data)
    func delete(_ name: String)
}

/// In the Keychain, on this device only.
@MainActor
final class OfflineKeychain: OfflineVault {
    private struct Unreadable: Error {}

    private func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "in.ravers.offline-groups",
         kSecAttrAccount as String: name]
    }

    func read(_ name: String) throws -> Data? {
        var out: CFTypeRef?
        let status = SecItemCopyMatching(query(name).merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = out as? Data else { throw Unreadable() }
        return data
    }

    func write(_ name: String, _ data: Data) {
        let status = SecItemUpdate(query(name) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard status == errSecItemNotFound else { return }
        SecItemAdd(query(name).merging([kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil)
    }

    func delete(_ name: String) { SecItemDelete(query(name) as CFDictionary) }
}

@MainActor
final class OfflineGroups {
    /// A checked message for one of my groups.
    var onMessage: ((String, OfflineGroupProtocol.Message) -> Void)?
    let mesh: OfflineMesh

    private struct Fetched { var at: Date; var members: Set<String> }

    private let userID: UUID
    private let service: OfflineKeyServicing
    private let vault: OfflineVault
    private var groups: [String: OfflineGroupKeys] = [:]
    private var fetched: [String: Fetched] = [:]
    private var receiver = OfflineGroupReceiver()
    private var registered = false
    private var signer: Curve25519.Signing.PrivateKey?
    /// Set while signing out, so a refresh still running can't bring keys back.
    private var closed = false
    /// True when the owner marked this phone as lost: it holds no keys until they sign in again.
    private(set) var removed = false

    init(userID: UUID, service: OfflineKeyServicing, vault: OfflineVault, radio: OfflineMeshRadio?) {
        self.userID = userID
        self.service = service
        self.vault = vault
        mesh = OfflineMesh(radio: radio)
        if let data = try? vault.read(groupsName), let saved = try? JSONDecoder().decode([String: OfflineGroupKeys].self, from: data) {
            groups = saved
        }
        mesh.onPayload = { [weak self] in self?.received($0, packetMs: $1, ttl: $2) }
        mesh.media.seal = { [weak self] group, id, index, total, plain in
            guard let epoch = self?.groups[group.uuidString.lowercased()]?.newest else { return nil }
            return try? OfflineGroupProtocol.sealChunk(group: group, epoch: epoch.epoch, key: Array(epoch.key), id: id, index: index, total: total, plain: plain)
        }
        mesh.media.open = { [weak self] c in
            guard let key = self?.groups[c.group.uuidString.lowercased()]?.epochs.first(where: { $0.epoch == c.epoch })?.key else { return nil }
            return OfflineGroupProtocol.openChunk(c, key: Array(key))
        }
    }

    private var groupsName: String { "groups.\(userID.uuidString.lowercased())" }
    private var nowMs: Int64 { Int64(mesh.now().timeIntervalSince1970 * 1000) }

    /// True once this phone holds a key for some group, so the mesh is worth running.
    var ready: Bool { !groups.isEmpty }
    func canChat(_ group: String) -> Bool { groups[group]?.newest != nil }

    private var seedName: String { "seed.\(userID.uuidString.lowercased())" }
    var myPublicKey: String? { signingKey()?.publicKey.rawRepresentation.base64EncodedString() }

    /// This phone's signing key for this account, made once for each sign-in. Nil when the Keychain can't be read right now.
    private func signingKey() -> Curve25519.Signing.PrivateKey? {
        if let signer { return signer }
        guard !closed else { return nil }
        let name = seedName
        do {
            if let saved = try vault.read(name), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: saved) {
                signer = key
            } else {
                let made = Curve25519.Signing.PrivateKey()
                vault.write(name, made.rawRepresentation)
                signer = made
            }
        } catch { return nil }
        return signer
    }

    /// Online: registers this phone's key and fetches group keys. Again when a group's members change (the key changes when
    /// someone leaves), every 5 minutes, or every minute while a member has no key yet. Failures wait for the next round.
    func refresh(_ squads: [Squad]) async {
        guard !closed else { return }
        let ids = Set(squads.map(\.id))
        if groups.keys.contains(where: { !ids.contains($0) }) {
            groups = groups.filter { ids.contains($0.key) }
            save()
        }
        do {
            if !registered {
                guard let key = myPublicKey else { return }
                try await service.setDeviceKey(key, name: UIDevice.current.model)
                registered = true
                removed = false
            }
            for s in squads {
                let members = Set(s.members.map(\.id))
                if let last = fetched[s.id], last.members == members {
                    let missing = groups[s.id]?.members.contains { $0.publicKeys.isEmpty } ?? true
                    if mesh.now().timeIntervalSince(last.at) < (missing ? 60 : 300) { continue }
                }
                let keys: OfflineGroupKeys
                do { keys = try await service.groupKeys(s.id) } catch let error as OfflinePhoneRemoved { throw error } catch { continue }
                guard !closed else { return }
                fetched[s.id] = Fetched(at: mesh.now(), members: members)
                if groups[s.id] != keys { groups[s.id] = keys; save() }
            }
        } catch is OfflinePhoneRemoved {
            clear()
            removed = true
        } catch {}
    }

    // MARK: My phones

    func devices() async -> [OfflineDevice]? { try? await service.myDevices() }

    /// Marks another phone of mine as lost. Every group gets a new key, which the next refresh fetches.
    func removeDevice(_ publicKey: String) async -> Bool {
        guard (try? await service.removeDevice(publicKey, lost: true)) != nil else { return false }
        fetched = [:]
        return true
    }

    /// Before signing out: forgets everything here, then takes this phone off the list if the server can be reached.
    func signOut() async {
        let key = groups.isEmpty && !registered ? nil : myPublicKey
        closed = true
        mesh.stop()
        clear()
        if let key { try? await service.removeDevice(key, lost: false) }
    }

    private func clear() {
        groups = [:]
        fetched = [:]
        registered = false
        signer = nil
        vault.delete(seedName)
        vault.delete(groupsName)
        mesh.forgetAll()
    }

    func forget(_ group: String) {
        fetched[group] = nil
        if groups.removeValue(forKey: group) != nil { save() }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(groups) { vault.write(groupsName, data) }
    }

    /// Seals my message and hands it to the mesh. False when there's no key for the group.
    func send(id: UUID, body: String, sentAt: Date, group: String, content: OfflineGroupProtocol.Content = .text) -> Bool {
        guard let gid = UUID(uuidString: group), let epoch = groups[group]?.newest, let key = signingKey(),
              body.utf8.count <= OfflineGroupProtocol.maxBodyBytes else { return false }
        let m = OfflineGroupProtocol.Message(id: id, sender: userID, sentAtMs: Int64(sentAt.timeIntervalSince1970 * 1000),
                                             publicKey: [], body: body, content: content)
        guard let signed = try? OfflineGroupProtocol.sign(m, group: gid, epoch: epoch.epoch, with: key),
              let envelope = try? OfflineGroupProtocol.seal(signed, group: gid, epoch: epoch.epoch, key: Array(epoch.key)) else { return false }
        receiver.markSeen(id, nowMs: nowMs)
        mesh.send(envelope)
        return true
    }

    private func received(_ payload: [UInt8], packetMs: Int64, ttl: UInt8) {
        let result = receiver.accept(payload, packetMs: packetMs, ttl: ttl, nowMs: nowMs) { groups[$0.uuidString.lowercased()] }
        if case .success(let ok) = result { onMessage?(ok.group.uuidString.lowercased(), ok.message) }
    }
}
