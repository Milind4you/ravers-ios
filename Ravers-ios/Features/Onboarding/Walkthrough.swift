//
//  Walkthrough.swift
//  The app tour (Android features/onboarding/Walkthrough.kt): the same steps and words. It runs over the real
//  app: the page behind is the section being explained, and the light falls on its tab or on the planner's bunny.
//

import SwiftUI

/// The bottom bar's sections, left to right.
enum AppTab: Int, Hashable, CaseIterable {
    case partner, party, home, vault, profile
    /// Where the app opens and where a sign-in lands: Shop.
    static let start = AppTab.home
}

/// One step of the tour: the section it opens, what it points at and its words.
struct TourStep: Equatable {
    enum Spot { case none, tab, planner }
    let tab: AppTab
    let spot: Spot
    let title: String
    let body: String

    static let all: [TourStep] = [
        .init(tab: .home, spot: .none, title: "Welcome to RAVERS.IN", body: "Take a quick look around. It takes about a minute, and you can skip it any time."),
        .init(tab: .home, spot: .tab, title: "Shop", body: "The app opens here. Browse the latest gear, save what you like and add it to your cart."),
        .init(tab: .party, spot: .tab, title: "Party", body: "Pick your city and search by party, artist or venue. Open a party to see the lineup and venue, then book your pass."),
        .init(tab: .party, spot: .planner, title: "Party planner", body: "Tap the bunny, then type or say what you feel like. It suggests parties, outfits and groups."),
        .init(tab: .partner, spot: .tab, title: "Partner", body: "Tap Swipe to meet people who are going out too. When you both like each other, you can chat."),
        .init(tab: .partner, spot: .tab, title: "Community", body: "Community is on the Partner page. It has extra tickets, carpools, and lost and found. Offline Groups let friends chat over Bluetooth with no internet."),
        .init(tab: .vault, spot: .tab, title: "Vault", body: "Your passes, cart and orders are here. At the door, open a pass and show its QR code."),
        .init(tab: .profile, spot: .tab, title: "Profile", body: "Edit your photos and details, ask to host a party or apply as a DJ. Tap App tour here to see this again."),
    ]
}

/// Where the tour is. Finishing or skipping it is remembered per account, so it never starts by itself again.
@MainActor @Observable
final class Walkthrough {
    /// The step on screen, or nil while the tour is closed.
    private(set) var index: Int?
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

    func start() { index = 0 }

    func next() {
        guard let i = index else { return }
        if i < TourStep.all.count - 1 { index = i + 1 } else { finish() }
    }

    func back() {
        guard let i = index, i > 0 else { return }
        index = i - 1
    }

    /// Skip and Finish.
    func finish() {
        guard index != nil else { return }
        index = nil
        seen = true
        remember()
    }
}

struct WalkthroughOverlay: View {
    let tour: Walkthrough
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            if let index = tour.index {
                let step = TourStep.all[index]
                let spot = spot(step, in: geo.size)
                ZStack {
                    scrim(spot)
                    TourCard(tour: tour, index: index)
                        .frame(maxWidth: 440)
                        .padding(.horizontal, RvSpace.gutter)
                        .padding(.top, step.spot == .planner ? RvSpace.s + RvSpace.touch + RvSpace.xl : RvSpace.l)
                        .padding(.bottom, step.spot == .tab ? RvTabBar.inset + RvSpace.l : RvSpace.l)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment(step.spot))
                }
                .transition(.opacity)
                .animation(reduceMotion ? nil : RvMotion.easeOut, value: index)
            }
        }
        .animation(reduceMotion ? nil : RvMotion.easeOut, value: tour.active)
        .sensoryFeedback(.selection, trigger: tour.index)
    }

    private func alignment(_ spot: TourStep.Spot) -> Alignment {
        switch spot {
        case .none: .center
        case .tab: .bottom
        case .planner: .top
        }
    }

    /// The lit area, from the same measurements as RvTabBar and PlannerHost.
    private func spot(_ step: TourStep, in size: CGSize) -> CGRect? {
        switch step.spot {
        case .none: return nil
        case .tab:
            let inner = RvSpace.gutter + RvSpace.s
            let slot = (size.width - inner * 2) / CGFloat(AppTab.allCases.count)
            return CGRect(x: inner + slot * CGFloat(step.tab.rawValue), y: size.height - RvTabBar.inset + RvSpace.s,
                          width: slot, height: RvTabBar.height - RvSpace.s * 2)
        case .planner:
            let side = RvSpace.touch + RvSpace.l
            return CGRect(x: size.width - RvSpace.gutter - RvSpace.touch / 2 - side / 2, y: RvSpace.s + RvSpace.touch / 2 - side / 2,
                          width: side, height: side)
        }
    }

    private func scrim(_ spot: CGRect?) -> some View {
        ZStack {
            Color.black.opacity(0.72)
                .ignoresSafeArea()
                .overlay {
                    if let spot {
                        Capsule().frame(width: spot.width, height: spot.height)
                            .position(x: spot.midX, y: spot.midY)
                            .blendMode(.destinationOut)
                    }
                }
                .compositingGroup()
                // Every touch stops here, so the page behind never moves.
                .contentShape(Rectangle())
                .onTapGesture { }
            if let spot {
                Capsule().strokeBorder(Rv.buttonRed, lineWidth: 2)
                    .contentShape(Capsule())
                    .onTapGesture { tour.next() }
                    .frame(width: spot.width, height: spot.height)
                    .position(x: spot.midX, y: spot.midY)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct TourCard: View {
    let tour: Walkthrough
    let index: Int
    @AccessibilityFocusState private var focused: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // Large text on a small phone: the card scrolls instead of being cut off.
        ViewThatFits(in: .vertical) {
            card
            ScrollView { card }
        }
        .background(Rv.surface, in: shape)
        .overlay(shape.strokeBorder(Rv.hairline12, lineWidth: 1))
        .clipShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .onChange(of: index, initial: true) { _, _ in focused = true }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: RvRadius.card, style: .continuous) }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("\(index + 1) of \(TourStep.all.count)").rvStyle(RvType.monoS).foregroundStyle(Rv.textMuted)
                    .accessibilityLabel("Step \(index + 1) of \(TourStep.all.count)")
                Spacer()
                if !tour.isLast {
                    TextAction("Skip", color: Rv.textMuted) { tour.finish() }.accessibilityLabel("Skip the tour")
                }
            }
            .frame(minHeight: RvSpace.touch)
            VStack(alignment: .leading, spacing: RvSpace.s) {
                Text(TourStep.all[index].title).rvStyle(RvType.displayM).foregroundStyle(Rv.text)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($focused)
                Text(TourStep.all[index].body).rvStyle(RvType.body).foregroundStyle(Rv.textMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                ForEach(TourStep.all.indices, id: \.self) { i in
                    Capsule().fill(i == index ? Rv.buttonRed : Rv.hairline14).frame(width: i == index ? 20 : 6, height: 6)
                }
            }
            .accessibilityHidden(true)
            .padding(.top, RvSpace.l)
            // Side by side, or one under the other when the text is very large.
            let buttons = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: RvSpace.s)) : AnyLayout(HStackLayout(spacing: RvSpace.m))
            buttons {
                if !tour.isFirst { RvButton("Back", variant: .outline) { tour.back() } }
                RvButton(tour.isLast ? "Finish" : "Next") { tour.next() }
            }
            .padding(.top, RvSpace.l)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RvSpace.cardInner)
    }
}
