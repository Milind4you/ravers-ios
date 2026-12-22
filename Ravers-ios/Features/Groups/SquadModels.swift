//
//  SquadModels.swift
//  Offline Groups ("squads"): private group chats that keep working without internet.
//  Server side: supabase/migrations/202612150002_offline_groups.sql (community_groups kind 'squad').
//

import CoreLocation
import Foundation
import UIKit

/// A group I'm in, with its members (kept on the phone so it works offline).
nonisolated struct Squad: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var inviteCode: String?
    var partyName: String?
    var isOwner: Bool
    var members: [SquadMember]
    var lastMessageAt: Date?
    var lastMessage: String?
    /// The server's word: "squad" for a friends group, others are ride, ticket and crew chats. Nil in older saves.
    var kind: String? = nil

    var isFriends: Bool { kind == nil || kind == "squad" }
    func member(_ uid: String) -> SquadMember? { members.first { $0.id == uid } }
    func isMember(_ uid: String) -> Bool { members.contains { $0.id == uid } }
}

nonisolated struct SquadMember: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var avatarPath: String?
    var role: String
}

nonisolated enum SquadMessageKind: String, Codable, Hashable { case text, image, voice, sticker, location }

/// How a message got here (mine) or arrived (theirs).
nonisolated enum SquadDelivery: String, Codable, Hashable {
    /// On the server: everyone in the group gets it.
    case server
    /// Passed phone to phone; mine is also waiting to reach the server.
    case nearby
    /// Mine, not sent anywhere yet: waiting for internet or someone in range.
    case waiting
    /// Mine, and the server said no.
    case failed
}

/// How far a photo or voice note has come over Bluetooth. Same words as Android (Transfer in ChatLines.kt).
nonisolated struct SquadTransfer: Equatable {
    var percent: Int
    var stalled: Bool

    init(_ p: OfflineMediaProgress) { percent = 100 * p.done / max(1, p.total); stalled = p.stalled }

    func label(mine: Bool) -> String {
        if mine { return stalled ? "Sent \(percent)% · waiting for signal" : "Sending \(percent)%" }
        return stalled ? "Stopped at \(percent)% · tap to retry" : "Receiving \(percent)%"
    }
}

nonisolated struct SquadMessage: Codable, Identifiable, Hashable {
    let id: String
    let groupID: String
    let senderID: String
    var senderName: String
    let kind: SquadMessageKind
    var body: String
    /// Server storage path for photos ("<group>/<id>.jpg") and voice notes (".m4a"), once uploaded.
    var mediaPath: String?
    var sticker: String?
    var lat: Double?
    var lng: Double?
    let sentAt: Date
    var delivery: SquadDelivery
    /// The author's nearby public key and signature over `proofText`, so any phone can check a copy
    /// passed on offline (nil for messages written before Offline Groups).
    var pk: String? = nil
    var sig: String? = nil
    /// The file as named by a message over the mesh shared with Android (base64 SHA-256 and bytes).
    var sha: String? = nil
    var size: Int? = nil
    var durationMs: Int? = nil

    var hasFile: Bool { kind == .image || kind == .voice }

    /// What the author signs. Photos are covered by the hash of the exact JPEG bytes.
    func proofText(photo: Data?) -> String {
        NearbyProof.text(["squad-msg", groupID, id, senderID, kind.rawValue, body, sticker ?? "",
                          Self.coord(lat), Self.coord(lng), String(Int64(sentAt.timeIntervalSince1970.rounded(.down))),
                          NearbyProof.photoDigest(photo)])
    }

    static func coord(_ v: Double?) -> String { v.map { String(format: "%.6f", $0) } ?? "" }

    var coordinate: CLLocationCoordinate2D? {
        guard let lat, let lng else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }

    /// Text for list previews and accessibility.
    var preview: String {
        switch kind {
        case .text: body
        case .image: body.isEmpty ? "Photo" : "Photo · \(body)"
        case .voice: "Voice note"
        case .sticker: SquadSticker.find(sticker)?.spoken ?? "Sticker"
        case .location: body.isEmpty ? "Location" : "Location · \(body)"
        }
    }
}

/// The built-in sticker set. Ids travel between phones and to the server, so never rename one.
nonisolated struct SquadSticker: Identifiable, Hashable {
    let id: String
    let emoji: String
    let caption: String
    /// "Meet here", for lists and VoiceOver.
    var spoken: String { caption.prefix(1) + caption.dropFirst().lowercased() }

    static let all: [SquadSticker] = [
        .init(id: "drop_fire", emoji: "🔥", caption: "DROP!"),
        .init(id: "meet_here", emoji: "📍", caption: "MEET HERE"),
        .init(id: "hydrate", emoji: "💧", caption: "HYDRATE"),
        .init(id: "bass", emoji: "🔊", caption: "BASS"),
        .init(id: "hands_up", emoji: "🙌", caption: "HANDS UP"),
        .init(id: "lost", emoji: "🫠", caption: "I'M LOST"),
        .init(id: "dancing", emoji: "💃", caption: "DANCING"),
        .init(id: "love_you", emoji: "❤️", caption: "LOVE YOU"),
        .init(id: "heading_out", emoji: "🚪", caption: "HEADING OUT"),
        .init(id: "at_bar", emoji: "🍹", caption: "AT THE BAR"),
        .init(id: "front_left", emoji: "🎧", caption: "FRONT LEFT"),
        .init(id: "need_break", emoji: "😮‍💨", caption: "NEED A BREAK"),
        .init(id: "ok_hand", emoji: "👌", caption: "ALL GOOD"),
        .init(id: "wait_for_me", emoji: "⏳", caption: "WAIT FOR ME"),
        .init(id: "low_battery", emoji: "🪫", caption: "LOW BATTERY"),
        .init(id: "cab_here", emoji: "🚕", caption: "CAB'S HERE"),
    ]

    static func find(_ id: String?) -> SquadSticker? { all.first { $0.id == id } }
}

/// How the group chat is reaching people right now (shown at the top of the chat).
enum SquadLink: Equatable {
    case online(nearby: Int)
    case offlineNearby(Int)
    /// Phones on the Bluetooth mesh shared with Android. They may be members or just pass messages on.
    case offlineMesh(Int)
    case offlineAlone
    case noKey, notAllowed, bluetoothOff, removed

    var title: String { isOnline ? "Online" : "Offline mode" }

    var detail: String {
        switch self {
        case .online(let n): n > 0 ? "\(n) nearby too" : "Messages go through the internet"
        case .offlineNearby(let n): "\(n) \(n == 1 ? "member" : "members") in range · Wi-Fi / Bluetooth"
        case .offlineMesh(let n): "\(n) \(n == 1 ? "phone" : "phones") nearby · Bluetooth"
        case .offlineAlone: OfflineCopy.alone
        case .noKey: OfflineCopy.noKey
        case .notAllowed: OfflineCopy.allow
        case .bluetoothOff: OfflineCopy.turnOn
        case .removed: OfflineCopy.removed
        }
    }

    var isOnline: Bool { if case .online = self { true } else { false } }
}

/// Photos are shrunk once on this phone, so the same small file goes phone to phone and to the server.
enum SquadPhoto {
    static let maxBytes = 300_000

    static func prepare(_ data: Data, maxBytes: Int = maxBytes) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        for side in [1600.0, 1280, 1024, 800, 640] {
            let scale = min(1, side / max(image.size.width, image.size.height))
            let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
            let format = UIGraphicsImageRendererFormat.default()
            format.scale = 1
            let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            for quality in [0.72, 0.6, 0.5, 0.4] {
                if let jpeg = resized.jpegData(compressionQuality: quality), jpeg.count <= maxBytes { return jpeg }
            }
        }
        return nil
    }
}
