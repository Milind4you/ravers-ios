//
//  Walkthrough.swift
//  The app tour (Android features/onboarding/Walkthrough.kt): the same steps and words. Rave Bunny walks people round
//  the real app and they press the real buttons. Nothing is booked or sent.
//

import SwiftUI

/// The bottom bar's sections, left to right.
enum AppTab: Int, Hashable, CaseIterable {
    case partner, party, home, vault, profile
    /// Where the app opens and where a sign-in lands: Shop.
    static let start = AppTab.home
}

/// What the tour lights up. `.tourSpot(_:)` tags the real buttons.
enum TourSpot: Hashable {
    case bunny, heart, party, pass, book, back, qr, closeQr, noPass, swipe, community, offline, feedback, button
    case tab(AppTab)

    /// The page may not have it (no parties, no internet), so the tour goes on without it.
    var mayBeMissing: Bool {
        switch self {
        case .heart, .party, .pass, .book, .back, .qr, .closeQr, .noPass, .community, .offline, .feedback: true
        default: false
        }
    }
    /// Lit to look at. A tap on it goes on, and the real button is left alone.
    var lookOnly: Bool { self == .book || self == .noPass }
}

/// The page a step happens on.
enum TourPage: Equatable { case root, event, qr, offline, feedback }

enum TourChapter: Int, CaseIterable { case shop, party, vault, partner, profile, finish }

/// One step: where it is, what to press and what the bunny says.
struct TourStep: Equatable {
    let chapter: TourChapter
    let tab: AppTab
    var page: TourPage = .root
    let spot: TourSpot
    let title: String
    let body: String
    /// What the bunny does first when it gets there. Then it points.
    var move: TourMove?
    /// Said after the press, for steps worth a moment.
    var praise: String?
    /// Only for people with a pass (true) or without one (false).
    var withPass: Bool?

    /// Pressing it opens another page.
    var opensPage: Bool { [.party, .qr, .offline, .feedback].contains(spot) }

    static let all: [TourStep] = [
        .init(chapter: .shop, tab: .home, spot: .bunny, title: "Hey, I'm Rave Bunny",
              body: "Tap me and I'll walk you round the app.", move: .wave),
        .init(chapter: .shop, tab: .home, spot: .heart, title: "See something you like?",
              body: "Tap the heart to save it.", praise: "Saved for later"),
        .init(chapter: .shop, tab: .home, spot: .tab(.party), title: "Weekend ka plan?", body: "Tap Party and let's look."),
        .init(chapter: .party, tab: .party, spot: .party, title: "Pick a night", body: "Tap this one to open it."),
        .init(chapter: .party, tab: .party, page: .event, spot: .pass, title: "Now pick a pass",
              body: "Tap one. It only shows you the price."),
        .init(chapter: .party, tab: .party, page: .event, spot: .book, title: "This button books it",
              body: "It's switched off for the tour. Tap it to go on."),
        .init(chapter: .party, tab: .party, page: .event, spot: .back, title: "Seen enough?", body: "Tap the arrow to go back."),
        .init(chapter: .party, tab: .party, spot: .tab(.vault), title: "Where do passes go?", body: "Into Vault. Tap it."),
        .init(chapter: .vault, tab: .vault, spot: .qr, title: "Here's your pass", body: "Tap it to see the QR code.", withPass: true),
        .init(chapter: .vault, tab: .vault, page: .qr, spot: .closeQr, title: "This gets you in",
              body: "They scan it at the door. Tap the X to close it.", move: .scan, withPass: true),
        .init(chapter: .vault, tab: .vault, spot: .noPass, title: "Your passes land here",
              body: "Book a night and its QR code shows up on this page. Tap to go on.", move: .scan, withPass: false),
        .init(chapter: .vault, tab: .vault, spot: .tab(.partner), title: "Going alone?",
              body: "Tap Partner to find someone to dance with.", move: .dance),
        .init(chapter: .partner, tab: .partner, spot: .swipe, title: "Like the vibe?",
              body: "Swipe this practice card to the right.", move: .swipe, praise: "You can chat when you both swipe right"),
        .init(chapter: .partner, tab: .partner, spot: .community, title: "There's more in here", body: "Tap Community."),
        .init(chapter: .partner, tab: .partner, spot: .offline, title: "No signal? No stress.",
              body: "Tap Offline Groups. It chats over Bluetooth.", move: .signal),
        .init(chapter: .partner, tab: .partner, page: .offline, spot: .back, title: "Make a group before you go",
              body: "Share its code with your friends. Tap the arrow to go back."),
        .init(chapter: .partner, tab: .partner, spot: .tab(.profile), title: "Now your corner", body: "Tap Profile."),
        .init(chapter: .profile, tab: .profile, spot: .feedback, title: "Got something to say?", body: "Tap Send feedback."),
        .init(chapter: .profile, tab: .profile, page: .feedback, spot: .back, title: "We read every message",
              body: "Write to us here any time. Tap the arrow to go back.", move: .thumbsup),
        .init(chapter: .profile, tab: .profile, spot: .tab(.home), title: "Last stop", body: "Tap Shop and watch me go."),
        .init(chapter: .finish, tab: .home, spot: .button, title: "That's the tour. Shoes ready?",
              body: "I live up here on Party, Shop and Vault. Tap me to chat.", move: .peace),
    ]
}

/// Where the tour is. Finishing or skipping it is remembered per account, so it never starts by itself again.
@MainActor @Observable
final class Walkthrough {
    /// The step on screen, or nil while the tour is closed.
    private(set) var index: Int?
    /// The lit button was pressed.
    private(set) var done = false
    /// The bunny has jumped into its button at the end.
    private(set) var landed = false
    /// The tour just went on by itself. A tap on Next at that moment was meant for the step before.
    private(set) var settling = false
    /// Goes up when the tour is started again from Profile, so every section opens on its first page.
    private(set) var runs = 0
    /// Where the lit button is on the screen.
    private(set) var places: [TourSpot: CGRect] = [:]
    /// A pass is in Vault, so the tour can open it.
    var hasPass = false
    private var seen: Bool
    private let remember: () -> Void

    init(seen: Bool, remember: @escaping () -> Void) {
        self.seen = seen
        self.remember = remember
    }

    convenience init(userID: UUID, defaults: UserDefaults = .standard) {
        let key = "tour.seen.v1.\(userID.uuidString.lowercased())"
        self.init(seen: defaults.bool(forKey: key)) { defaults.set(true, forKey: key) }
    }

    var active: Bool { index != nil }
    var step: TourStep? { index.map { TourStep.all[$0] } }
    var isFirst: Bool { index == 0 }
    var isLast: Bool { index == TourStep.all.count - 1 }
    /// True until this account has finished or skipped the tour on this phone.
    var due: Bool { !seen && !active }
    /// The section and the page behind the tour, or nil while the tour is closed.
    var section: AppTab? { step?.tab }
    var page: TourPage? { step?.page }
    /// Partner's Swipe (0) or Community (1) while the tour is there.
    var partnerSection: Int? {
        guard let step, step.tab == .partner else { return nil }
        return step.spot == .swipe || (step.spot == .community && !done) ? 0 : 1
    }
    /// One bunny at a time: the Rave Bunny button is away until the bunny has landed in it.
    var buttonShown: Bool { !active || landed }

    func start(again: Bool = false) {
        if again { runs += 1 }
        go(0)
    }

    func next() {
        guard let i = index, !settling else { return }
        if let to = after(i) { go(to) } else { finish() }
    }

    /// To the step before that is on a section's first page. Opened pages close by themselves.
    func back() {
        guard let i = index, let to = (0..<i).last(where: { applies($0) && TourStep.all[$0].page == .root }) else { return }
        go(to)
    }

    /// Skip and Done.
    func finish() {
        guard index != nil else { return }
        go(nil)
        seen = true
        remember()
    }

    /// A real button was pressed. Only the lit one counts.
    func pressed(_ spot: TourSpot) {
        guard step?.spot == spot, !done else { return }
        if spot == .button { finish() } else { done = true }
    }

    /// Goes on after a press, unless somebody already moved.
    func moveOn(from i: Int) { if index == i, done { next(); settling = active } }

    /// The bunny has arrived, so Next means this step.
    func settle() { settling = false }

    /// The lit button is not on this page: on to the next step that can be reached without it.
    func skipMissing(from i: Int) {
        guard index == i, let page, let to = ((i + 1)..<TourStep.all.count).first(where: {
            applies($0) && [.root, page].contains(TourStep.all[$0].page)
        }) else { return }
        go(to)
    }

    func land() { if isLast { landed = true } }

    func place(_ spot: TourSpot, _ frame: CGRect) { if places[spot] != frame { places[spot] = frame } }

    private func applies(_ i: Int) -> Bool { TourStep.all[i].withPass.map { $0 == hasPass } ?? true }
    private func after(_ i: Int) -> Int? { ((i + 1)..<TourStep.all.count).first(where: applies) }
    private func go(_ i: Int?) { index = i; done = false; landed = false; settling = false; places = [:] }
}

// MARK: - Tagging the real buttons

extension View {
    /// Tells the tour where this button is, while the tour is about it.
    func tourSpot(_ spot: TourSpot?) -> some View { modifier(TourSpotTag(spot: spot)) }
}

private struct TourSpotTag: ViewModifier {
    let spot: TourSpot?
    @Environment(Walkthrough.self) private var tour: Walkthrough?

    func body(content: Content) -> some View {
        content.background {
            // New for every step, so it always reports its place. No onDisappear: iOS also calls that while a section opens.
            if let spot, let tour, tour.step?.spot == spot {
                Color.clear
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { tour.place(spot, $0) }
            }
        }
    }
}
