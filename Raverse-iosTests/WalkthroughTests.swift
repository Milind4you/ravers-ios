import Foundation
import Testing
@testable import Ravers_ios

/// The app tour: who gets it, and what Next, Back, Skip and Finish do. The same rules as Android WalkthroughTest.
@MainActor struct WalkthroughTests {
    private final class Saved { var count = 0 }
    private func tour(seen: Bool = false) -> (Walkthrough, Saved) {
        let saved = Saved()
        return (Walkthrough(seen: seen) { saved.count += 1 }, saved)
    }

    @Test func startsByItselfOnlyOnce() {
        let (t, saved) = tour()
        #expect(t.due)
        t.start()
        #expect(!t.due)
        t.finish()
        #expect(!t.due)
        #expect(saved.count == 1)
        #expect(!tour(seen: true).0.due)
    }

    @Test func nextAndBackMoveOneStep() {
        let (t, _) = tour()
        t.start()
        #expect(t.isFirst)
        t.back()
        #expect(t.index == 0)
        t.next(); t.next(); t.back()
        #expect(t.index == 1)
    }

    @Test func finishIsOnTheLastStepAndCloses() {
        let (t, saved) = tour()
        t.start()
        for _ in 1..<TourStep.all.count { t.next() }
        #expect(t.isLast)
        #expect(saved.count == 0)
        t.next()
        #expect(t.index == nil)
        #expect(saved.count == 1)
    }

    @Test func skipClosesAndCanBeReplayed() {
        let (t, saved) = tour()
        t.start(); t.next(); t.finish()
        #expect(t.index == nil && !t.due && saved.count == 1)
        t.start()
        #expect(t.index == 0)
    }

    @Test func isRememberedPerAccount() throws {
        let name = "walkthrough-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let a = UUID(), b = UUID()
        let t = Walkthrough(userID: a, defaults: defaults)
        t.start(); t.finish()
        #expect(!Walkthrough(userID: a, defaults: defaults).due)
        #expect(Walkthrough(userID: b, defaults: defaults).due)
    }

    @Test func coversEveryTabAndThePlanner() {
        #expect(Set(TourStep.all.map(\.tab)) == Set(AppTab.allCases))
        #expect(TourStep.all.contains { $0.spot == .planner })
        #expect(TourStep.all.first?.tab == .home)
        #expect(AppTab.start == .home)
    }

    @Test func theTextsArePlain() {
        for s in TourStep.all { #expect(!(s.title + s.body).contains { $0 == "\u{2013}" || $0 == "\u{2014}" }) }
    }
}
