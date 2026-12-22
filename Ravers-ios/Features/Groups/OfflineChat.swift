//
//  OfflineChat.swift
//  "Keep offline chat on": the switch, when Bluetooth runs, the words both apps share, and notifications for
//  messages that arrive over Bluetooth. Twin of Android OfflineChatControl.kt.
//

import Foundation
import Observation
import UserNotifications

/// When the mesh runs. iPhone needs it on in the background even with internet: iOS pauses the app there, and only
/// Bluetooth can wake it once the signal is gone.
nonisolated func offlineMeshRuns(keepOn: Bool, appOpen: Bool, online: Bool, ready: Bool) -> Bool {
    ready && (appOpen ? !online : keepOn)
}

/// The switch as saved: it lasts 12 hours and remembers that it was running, so the app can tell when it was closed.
nonisolated struct OfflineKeepOn: Codable, Equatable {
    static let lasts: TimeInterval = 12 * 3600
    enum Stop { case none, timeUp, closed }

    var until: Date?
    var running = false

    func active(_ now: Date) -> Bool { until.map { $0 > now } ?? false }

    /// What the app finds when it opens. `restored`: iOS had kept Bluetooth going for it.
    func reopened(_ now: Date, restored: Bool) -> Stop {
        guard until != nil else { return .none }
        if !active(now) { return .timeUp }
        return running && !restored ? .closed : .none
    }
}

/// Words shared with the Android app (OfflineCopy in OfflineChatControl.kt). Change both together.
nonisolated enum OfflineCopy {
    static let stoppedWhileClosed = "Offline chat stopped while RAVERS was closed. It's on again."
    static let timeUp = "Offline chat turned off after 12 hours to save battery."
    static let keepOn = "Keep offline chat on"
    static let noKey = "Open this chat once with internet to use it over Bluetooth."
    static let allow = "Allow Bluetooth to keep chatting with friends nearby."
    static let turnOn = "Turn on Bluetooth to keep chatting with friends nearby."
    static let removed = "This phone was removed from offline chat. Sign out and in again to use it."
    static let alone = "Messages send when a member is in range or internet is back"
    static let limits = "Messages up to 2,000 characters. Offline photos are shrunk to 150 KB. Voice notes up to 60 seconds."
    static let removeTitle = "Remove this phone?"
    static let removeBody = "It stops using offline chat until you sign in on it again. Your groups get a new key."
    // iPhone only.
    static let paused = "Paused. Open RAVERS to finish."
    static let locked = "Messages can take longer while your phone is locked."
    static let dontSwipe = "Don't swipe RAVERS away in the app switcher. iPhone stops offline chat for apps closed that way, until you open RAVERS again."
}

@MainActor
@Observable
final class OfflineChatControl {
    static let shared = OfflineChatControl()

    private(set) var keepOn: Bool
    /// One line for the user after offline chat stopped by itself.
    var notice: String?
    /// The group chat on screen: it gets no notification.
    @ObservationIgnored var openChat: String?
    /// The store follows the switch.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var saved: OfflineKeepOn { didSet { store() } }
    @ObservationIgnored private let defaults: UserDefaults
    /// What the last run of the app left behind, looked at once.
    @ObservationIgnored private var lastRun: OfflineKeepOn?

    private static let key = "offline_chat"
    private static let userKey = "offline_chat_user"

    init(defaults: UserDefaults = .standard, now: Date = .now) {
        self.defaults = defaults
        let s = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(OfflineKeepOn.self, from: $0) } ?? OfflineKeepOn()
        saved = s
        lastRun = s
        keepOn = s.active(now)
    }

    /// Whose chats to keep going when iOS starts the app in the background, before any screen.
    var userID: UUID? { keepOn ? defaults.string(forKey: Self.userKey).flatMap(UUID.init) : nil }

    func setKeepOn(_ on: Bool, user: String? = nil, now: Date = .now) {
        saved = on ? OfflineKeepOn(until: now.addingTimeInterval(OfflineKeepOn.lasts)) : OfflineKeepOn()
        if on { defaults.set(user, forKey: Self.userKey) } else { defaults.removeObject(forKey: Self.userKey) }
        lastRun = nil
        keepOn = on
        notice = nil
        onChange?()
    }

    func meshRunning() { if keepOn, !saved.running { saved.running = true } }

    /// Called whenever something wakes the app: turns the switch off after 12 hours.
    func tick(_ now: Date = .now) {
        guard saved.until != nil, !saved.active(now) else { return }
        lastRun = nil
        setKeepOn(false)
        notice = OfflineCopy.timeUp
    }

    /// The app is open and Bluetooth has had a moment to say whether iOS kept it going.
    func opened(restored: Bool, now: Date = .now) {
        guard let last = lastRun else { return tick(now) }
        lastRun = nil
        switch last.reopened(now, restored: restored) {
        case .timeUp: tick(now)
        case .closed: notice = OfflineCopy.stoppedWhileClosed
        case .none: break
        }
    }

    private func store() { if let data = try? JSONEncoder().encode(saved) { defaults.set(data, forKey: Self.key) } }
}

/// "Asha: Meet at the bar", for messages that arrive over Bluetooth while their chat isn't on screen.
@MainActor
final class OfflineNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = OfflineNotifier()
    private static let groupKey = "offline_group"

    /// Before the first screen, so a tap that starts the app is heard.
    func listen() { UNUserNotificationCenter.current().delegate = self }

    func ask() async { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) }

    /// One per group: the newest message replaces the last. Does nothing without permission.
    func show(group: String, name: String, sender: String, preview: String) {
        let c = UNMutableNotificationContent()
        c.title = name
        c.body = "\(sender): \(preview)"
        c.sound = .default
        c.threadIdentifier = group
        c.userInfo = [Self.groupKey: group]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "offline.\(group)", content: c, trigger: nil))
    }

    /// A photo or voice note that stops coming in while the phone is locked: said a minute after the last piece.
    func pausedSoon() {
        let c = UNMutableNotificationContent()
        c.title = "Photo or voice note"
        c.body = OfflineCopy.paused
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "offline.paused", content: c,
                                                                     trigger: UNTimeIntervalNotificationTrigger(timeInterval: 60, repeats: false)))
    }

    func clearPaused() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["offline.paused"])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["offline.paused"])
    }

    func clear(group: String) { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["offline.\(group)"]) }

    func clear(groups: [String]) { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: groups.map { "offline.\($0)" }) }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let group = response.notification.request.content.userInfo["offline_group"] as? String else { return }
        await MainActor.run { DeepLinks.shared.offlineGroup = .init(id: group) }
    }
}
