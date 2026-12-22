import Foundation
import Testing
@testable import Ravers_ios

/// "Keep offline chat on": when Bluetooth runs, the 12 hours, and what the app says after it was closed.
@MainActor
struct OfflineChatControlTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func defaults() -> UserDefaults { UserDefaults(suiteName: "offline-\(UUID())")! }

    @Test func whenBluetoothRuns() {
        #expect(offlineMeshRuns(keepOn: false, appOpen: true, online: false, ready: true))
        #expect(!offlineMeshRuns(keepOn: true, appOpen: true, online: true, ready: true))
        #expect(!offlineMeshRuns(keepOn: false, appOpen: false, online: false, ready: true))
        // In the background it stays on even with internet: only Bluetooth can wake the app later.
        #expect(offlineMeshRuns(keepOn: true, appOpen: false, online: true, ready: true))
        #expect(!offlineMeshRuns(keepOn: true, appOpen: false, online: false, ready: false))
    }

    @Test func turnsOffAfterTwelveHours() {
        let c = OfflineChatControl(defaults: defaults(), now: t0)
        var changes = 0
        c.onChange = { changes += 1 }
        c.setKeepOn(true, user: UUID().uuidString, now: t0)
        c.tick(t0.addingTimeInterval(12 * 3600 - 1))
        #expect(c.keepOn && c.notice == nil)
        c.tick(t0.addingTimeInterval(12 * 3600))
        #expect(!c.keepOn && c.notice == OfflineCopy.timeUp && c.userID == nil && changes == 2)
    }

    @Test func saysWhenTheAppWasClosed() {
        let d = defaults(), user = UUID()
        let first = OfflineChatControl(defaults: d, now: t0)
        first.setKeepOn(true, user: user.uuidString, now: t0)
        first.meshRunning()

        let later = t0.addingTimeInterval(3600)
        let closed = OfflineChatControl(defaults: d, now: later)
        #expect(closed.keepOn && closed.userID == user)
        closed.opened(restored: false, now: later)
        #expect(closed.notice == OfflineCopy.stoppedWhileClosed && closed.keepOn)

        let restored = OfflineChatControl(defaults: d, now: later)
        restored.opened(restored: true, now: later)
        #expect(restored.notice == nil)

        let late = OfflineChatControl(defaults: d, now: t0.addingTimeInterval(13 * 3600))
        late.opened(restored: false, now: t0.addingTimeInterval(13 * 3600))
        #expect(late.notice == OfflineCopy.timeUp && !late.keepOn)
    }
}
