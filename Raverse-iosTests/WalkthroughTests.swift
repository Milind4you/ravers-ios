import CoreGraphics
import Foundation
import Testing
@testable import Ravers_ios

/// The app tour: who gets it, what a press, Next, Back, Skip and Done do, and where the bunny goes.
/// The same rules as Android WalkthroughTest.
@MainActor struct WalkthroughTests {
    private final class Saved { var count = 0 }
    private func tour(seen: Bool = false, pass: Bool = true) -> (Walkthrough, Saved) {
        let saved = Saved()
        let t = Walkthrough(seen: seen) { saved.count += 1 }
        t.hasPass = pass
        return (t, saved)
    }
    private func at(_ spot: TourSpot, pass: Bool = true) -> Walkthrough {
        let t = tour(pass: pass).0
        t.start()
        while t.step?.spot != spot, !t.isLast { t.next() }
        return t
    }
    /// Presses the lit button and lets the tour go on, as on screen.
    private func press(_ t: Walkthrough) {
        let i = t.index!
        t.pressed(t.step!.spot)
        t.moveOn(from: i)
        t.settle()
    }

    @Test func startsByItselfOnlyOnce() {
        let (t, saved) = tour()
        #expect(t.due)
        t.start()
        #expect(!t.due)
        t.finish()
        #expect(!t.due && saved.count == 1)
        #expect(!tour(seen: true).0.due)
    }

    @Test func pressingEveryLitButtonWalksTheWholeTour() {
        for pass in [true, false] {
            let (t, saved) = tour(pass: pass)
            t.start()
            var seen: [TourSpot] = []
            while t.active { seen.append(t.step!.spot); #expect(seen.count < 40); press(t) }
            #expect(saved.count == 1)
            #expect(seen.contains(.qr) == pass && seen.contains(.closeQr) == pass && seen.contains(.noPass) == !pass)
            #expect(seen.last == .button)
        }
    }

    @Test func onlyTheLitButtonCounts() {
        let t = at(.heart)
        t.pressed(.tab(.party)); t.pressed(.back)
        #expect(!t.done)
        t.pressed(.heart)
        #expect(t.done)
    }

    @Test func nextDoesTheSameWithoutPressing() {
        let t = at(.party)
        #expect(t.section == .party && t.page == .root)
        t.next()
        #expect(t.step?.spot == .pass && t.page == .event)
    }

    /// Back leaves an opened page for the step that opened it.
    @Test func backClosesAnOpenedPage() {
        let t = at(.book)
        t.back()
        #expect(t.step?.spot == .party && t.page == .root)
        t.back()
        #expect(t.step?.spot == .tab(.party) && t.section == .home)
        let first = tour().0
        first.start(); first.back()
        #expect(first.index == 0)
        // Without a pass, Back from Partner's tab goes to the empty Vault.
        let none = at(.tab(.partner), pass: false)
        none.back()
        #expect(none.step?.spot == .noPass)
    }

    @Test func aMissingButtonIsSkipped() {
        // No parties: everything on the party's page goes too.
        var t = at(.party)
        t.skipMissing(from: t.index!)
        #expect(t.step?.spot == .tab(.vault) && t.page == .root)
        // One kind of pass only: the page stays open.
        t = at(.pass)
        t.skipMissing(from: t.index!)
        #expect(t.step?.spot == .book)
        t.skipMissing(from: t.index!)
        #expect(t.step?.spot == .back && t.page == .event)
        // Too late: somebody already went on.
        let i = t.index!
        t.next()
        t.skipMissing(from: i)
        #expect(t.step?.spot == .tab(.vault))
    }

    /// Every step finds its button anew, so two steps in a row never light the same one.
    @Test func placesAreForgottenWithTheStep() {
        let t = at(.heart)
        t.place(.heart, CGRect(x: 1, y: 2, width: 48, height: 48))
        #expect(t.places[.heart] != nil)
        t.next()
        #expect(t.places.isEmpty)
        for (a, b) in zip(TourStep.all, TourStep.all.dropFirst()) { #expect(a.spot != b.spot) }
    }

    @Test func movingOnByItselfOnlyLeavesTheStepItBelongsTo() {
        let t = at(.heart)
        t.pressed(.heart)
        let i = t.index!
        t.next()
        t.moveOn(from: i)
        #expect(t.step?.spot == .tab(.party))
        t.moveOn(from: t.index!)
        #expect(t.step?.spot == .tab(.party), "nothing was pressed here yet")
    }

    /// Next, tapped just as the tour goes on by itself, must not skip the new step.
    @Test func aTapDuringTheAutomaticMoveSkipsNothing() {
        let t = at(.heart)
        t.pressed(.heart)
        t.moveOn(from: t.index!)
        t.next()
        #expect(t.step?.spot == .tab(.party))
        t.settle()
        t.next()
        #expect(t.step?.spot == .party)
    }

    @Test func skipClosesAndCanBeReplayed() {
        let (t, saved) = tour()
        t.start(); t.next(); t.finish()
        #expect(t.index == nil && t.section == nil && t.page == nil && saved.count == 1)
        #expect(t.runs == 0)
        t.start(again: true)
        #expect(t.index == 0 && t.runs == 1)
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

    /// One bunny at a time: the button is away during the tour, until the bunny has landed in it. Pressing it ends the tour.
    @Test func theButtonComesBackWhenTheBunnyLands() {
        let t = tour().0
        #expect(t.buttonShown)
        t.start()
        t.land()
        #expect(!t.buttonShown)
        while !t.isLast { t.next() }
        #expect(!t.buttonShown)
        t.land()
        #expect(t.buttonShown)
        t.pressed(.button)
        #expect(!t.active && t.buttonShown)
    }

    @Test func partnerShowsTheRightHalf() {
        #expect(at(.heart).partnerSection == nil)
        #expect(at(.swipe).partnerSection == 0)
        let t = at(.community)
        #expect(t.partnerSection == 0)
        t.pressed(.community)
        #expect(t.partnerSection == 1)
        #expect(at(.offline).partnerSection == 1)
    }

    /// Every opened page is closed again before the tour leaves the section, and every section is visited.
    @Test func theRouteHoldsTogether() {
        #expect(Set(TourStep.all.map(\.tab)) == Set(AppTab.allCases))
        #expect(TourStep.all.map(\.chapter.rawValue) == TourStep.all.map(\.chapter.rawValue).sorted())
        #expect(TourStep.all.first?.spot == .bunny && TourStep.all.last?.spot == .button)
        for (a, b) in zip(TourStep.all, TourStep.all.dropFirst()) {
            if a.tab != b.tab { #expect(a.page == .root && b.page == .root) }
            if a.page == .root, b.page != .root { #expect(a.opensPage) }
            if a.page != .root, b.page == .root { #expect(a.spot == .back || a.spot == .closeQr) }
        }
    }

    @Test func theTextsArePlainAndShort() {
        for s in TourStep.all {
            for w in [s.title, s.body, s.praise].compactMap({ $0 }) {
                #expect(!w.contains { $0 == "\u{2013}" || $0 == "\u{2014}" })
                #expect(w.split(separator: " ").count <= 16, "\(w)")
            }
        }
    }

    /// Every picture of every move is in the app.
    @Test func everyMoveHasItsPictures() {
        for m in TourMove.allCases { #expect(m.files.allSatisfy { $0 != nil }, "\(m.rawValue)") }
    }

    // MARK: The way

    private func stance(_ x: CGFloat, _ feet: CGFloat) -> TourStance { .init(x: x, feet: feet, height: 130) }

    @Test func itWalksAlongAndThenClimbs() {
        #expect(TourPath.legs(from: stance(60, 700), to: stance(300, 300)).map(\.kind) == [.walk, .climb])
        #expect(TourPath.legs(from: stance(300, 300), to: stance(60, 700)).map(\.kind) == [.drop, .walk])
        #expect(TourPath.legs(from: stance(60, 700), to: stance(300, 710)).map(\.kind) == [.walk])
        #expect(TourPath.legs(from: stance(60, 700), to: stance(64, 300)).map(\.kind) == [.climb])
        #expect(TourPath.legs(from: stance(60, 700), to: stance(60, 700)).isEmpty)
        for legs in [TourPath.legs(from: stance(20, 780), to: stance(380, 190)), TourPath.legs(from: stance(380, 190), to: stance(20, 780))] {
            #expect(legs.first!.from != legs.last!.to && legs[0].to == legs[1].from)
            #expect(TourPath.seconds(legs) <= 2.6)
        }
    }

    @Test func theWayStartsAtTheStartAndEnds() {
        let legs = TourPath.legs(from: stance(60, 700), to: stance(300, 300))
        #expect(TourPath.at(0, legs)?.leg.kind == .walk && TourPath.at(0, legs)?.part == 0)
        #expect(TourPath.at(legs[0].seconds + 0.01, legs)?.leg.kind == .climb)
        #expect(TourPath.at(TourPath.seconds(legs) + 0.01, legs) == nil)
    }

    @Test func aHopLeavesTheGroundInTheMiddle() {
        #expect(tourHopRise(0) == 0 && tourHopRise(1) == 0 && tourHopRise(0.5) == 1)
        #expect(tourHopTravel(0.1) == 0 && tourHopTravel(0.9) == 1)
    }

    /// Whatever is lit: the bunny and its bubble are on the screen, apart from each other, and off a small button.
    @Test func theBubbleIsNeverOnTheButtonOrTheBunny() {
        for screen in [CGSize(width: 320, height: 548), CGSize(width: 375, height: 647), CGSize(width: 402, height: 778), CGSize(width: 440, height: 860)] {
            let height = TourBunny.height(screen)
            let bubble = CGSize(width: TourPlan.bubbleWidth(screen, height), height: 150)
            let w = screen.width, h = screen.height
            let small = [CGRect(x: 12, y: 4, width: 48, height: 48), CGRect(x: w - 64, y: 8, width: 48, height: 48),
                         CGRect(x: 120, y: h * 0.25, width: 48, height: 48), CGRect(x: 16, y: h * 0.4, width: w - 32, height: 72)]
                + (0..<5).map { CGRect(x: 24 + CGFloat($0) * (w - 48) / 5, y: h - 80, width: (w - 48) / 5, height: 64) }
            let big = [CGRect(x: 16, y: h * 0.2, width: w - 32, height: h * 0.4), CGRect(x: 16, y: h * 0.1, width: w - 32, height: h * 0.8)]
            for (target, beside) in (small + big).map({ ($0, false) }) + [(small[0], true)] {
                let p = TourPlan.make(target: target, screen: screen, height: height, bubble: bubble, beside: beside)
                let half = TourPlan.half(height)
                let bunny = CGRect(x: p.stand.x - half, y: p.stand.feet - height, width: half * 2, height: height)
                let all = CGRect(origin: .zero, size: screen)
                #expect(all.contains(p.bubble), "\(screen) \(target)")
                #expect(all.contains(bunny), "\(screen) \(target)")
                #expect(!p.bubble.intersects(bunny), "\(screen) \(target)")
                if small.contains(target) {
                    #expect(!p.bubble.intersects(target) && !bunny.intersects(target), "\(screen) \(target)")
                }
            }
        }
    }

    @Test func itPointsAtWhatItExplains() {
        let screen = CGSize(width: 402, height: 778), bubble = CGSize(width: 270, height: 150)
        func plan(_ r: CGRect?) -> TourPlan { .make(target: r, screen: screen, height: 130, bubble: bubble) }
        #expect(plan(CGRect(x: 170, y: 700, width: 70, height: 64)).points == .down)
        #expect(plan(CGRect(x: 12, y: 4, width: 48, height: 48)).points == .up)
        #expect(plan(nil).points == .nowhere)
    }

    /// First its own move, then pointing, and a tapping foot when nothing happens.
    @Test func itGetsImpatient() {
        #expect(tourIdleMove(.dance, .down, 1) == .dance)
        #expect(tourIdleMove(.dance, .down, 4) == .down)
        #expect(tourIdleMove(nil, .up, 0.5) == .up)
        #expect(tourIdleMove(nil, .up, 9) == .tap)
        #expect(tourIdleMove(nil, .up, 12) == .up)
        #expect(tourIdleMove(.wave, .nowhere, 30) == .wave)
    }

    @Test func aSwipeNeedsToGoFarEnough() {
        #expect(TourSwipe.of(120) == .like && TourSwipe.of(-120) == .pass)
        #expect(TourSwipe.of(30) == nil && TourSwipe.of(-30) == nil)
    }
}
