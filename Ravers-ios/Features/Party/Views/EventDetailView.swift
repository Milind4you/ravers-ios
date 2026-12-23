//
//  EventDetailView.swift
//  Raverse-ios
//
//  The party page, one to one with Android `EventDetailView.kt`: a 460pt parallax poster that sinks into the
//  canvas, date / time / venue facts, the held pass as a ticket stub, lineup, about, the VENUE MAP with its 3D
//  stage view, ticket tiers, the event group, and a frosted CTA bar.
//

import SwiftUI

private let heroHeight: CGFloat = 250
private let contentMaxWidth: CGFloat = 560
/// Room left under the content for the frosted CTA bar.
private let barClearance: CGFloat = 104

struct EventDetailView: View {
    let event: Event

    @Environment(\.dismiss) private var dismiss
    @Environment(VaultStore.self) private var vault
    @Environment(WalletStore.self) private var wallet
    @Environment(\.showVaultPasses) private var showVaultPasses
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(Walkthrough.self) private var tour: Walkthrough?
    private var isSaved: Bool { PartyBookmarks.shared.isSaved(event.id) }
    @State private var showBooking = false
    @State private var bookingTierID: String?
    @State private var bookingWasSaved = false
    @State private var showPasses = false
    @State private var showQr = false
    @State private var showChat = false
    @State private var scroll: CGFloat = 0
    /// The saved room, nil when the party has none.
    @State private var plan: VenuePlan?
    @State private var selectedZoneID: String?
    /// Rave Tokens (wallet flag only): Pay and Load from this party.
    @State private var showPayKicks = false
    @State private var showLoadKicks = false
    /// Interested / Going counts and the community block (live).
    @State private var social: EventSocialStore
    @State private var communityRoute: CommunityRoute?

    init(event: Event) {
        self.event = event
        _plan = State(initialValue: VenuePlanLoader.cached(event.id))
        _social = State(initialValue: EventSocialStore(partyID: event.id))
    }

    private var ticket: Ticket? { vault.ticket(for: event.id) }
    /// Nil unless the wallet is visible and this party is an open wallet event.
    private var kicks: EventKicks? { wallet.kicks(for: event.id) }
    private var payLive: Bool { canPayLive(kicks, fallbackStart: event.date) }
    private var bookings: [Ticket] { vault.tickets(for: event.id) }
    private var canBuy: Bool { !isHosted && !salesClosed && !availableTiers.isEmpty }
    /// A rave published from Profile > Host a rave: a listing only, with no passes on the server to sell.
    private var isHosted: Bool { event.id.hasPrefix("hosted-rave-") }
    private var salesClosed: Bool { event.date <= .now }
    private var availableTiers: [Pass] {
        if event.passes.isEmpty && event.fromPrice > 0 {
            return [Pass(id: "general", name: "General admission", detail: "Entry", price: event.fromPrice)]
        }
        return event.passes.filter { ($0.remaining ?? 1) > 0 }.sorted { $0.price < $1.price }
    }
    private var heldZoneID: String? { ticket.flatMap { t in plan?.zoneFor(t.tier).id } }
    private var collapseRange: CGFloat { heroHeight - 100 }
    private var collapse: CGFloat { min(max(scroll / collapseRange, 0), 1) }

    private enum PageTab: String, CaseIterable { case night = "Night", venue = "Venue", passes = "Passes", community = "Community"
        var symbol: String {
            switch self { case .night: "clock"; case .venue: "mappin.and.ellipse"; case .passes: "ticket"; case .community: "person.2" }
        }
    }
    @State private var tab: PageTab = .night
    @State private var pickedTierID: String?
    @State private var showRides = false
    @Namespace private var tabLine

    private var tabs: [PageTab] { isHosted ? [.night, .venue] : PageTab.allCases }
    /// Every tier for the pass picker, sold-out ones included (shown disabled), cheapest first.
    private var sheetTiers: [Pass] { event.passes.isEmpty ? availableTiers : event.passes.sorted { $0.price < $1.price } }
    /// The tier the picker books: the one picked, else the cheapest open one.
    private var pickedTier: Pass? { availableTiers.first { $0.id == pickedTierID } ?? availableTiers.first }
    /// On Passes, and on Venue once a zone is open, the tab itself offers Buy, so the bottom picker steps aside.
    private var chooserInTab: Bool { tab == .passes || (tab == .venue && plan?.zone(selectedZoneID ?? heldZoneID) != nil) }
    private var sheetHidden: Bool { canBuy && chooserInTab && ticket?.isActive != true }

    var body: some View {
        ZStack(alignment: .top) {
            Rv.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    hero
                    VStack(alignment: .leading, spacing: 0) {
                        titleBlock.padding(.top, -18)
                        if !isHosted { featureTags.padding(.top, RvSpace.m) }
                        pageTabs.padding(.top, RvSpace.m).padding(.horizontal, -RvSpace.gutter)
                        statusBlock
                        tabContent
                        Color.clear.frame(height: barClearance)
                    }
                    .frame(maxWidth: contentMaxWidth)
                    .padding(.horizontal, RvSpace.gutter)
                }
                .frame(maxWidth: .infinity)
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in scroll = y }
            .ignoresSafeArea(edges: .top)

            topBar
        }
        .overlay(alignment: .bottom) { if !sheetHidden { ctaBar } }
        .toolbar(.hidden, for: .navigationBar)
        .task(id: event.id) { plan = await VenuePlanLoader.load(event.id) }
        .task { await social.start() }
        .onDisappear { social.stop() }
        .navigationDestination(item: $communityRoute) { CommunityDestination(route: $0) }
        .navigationDestination(isPresented: $showRides) { RidesView(kind: .carpool, partyID: event.id) }
        .fullScreenCover(isPresented: $showBooking, onDismiss: {
            if bookingWasSaved {
                bookingWasSaved = false
                openPasses()
            }
        }) {
            TicketCheckoutFlowView(event: event, tiers: availableTiers, initialTierID: bookingTierID,
                onFinish: { showBooking = false },
                onCompleted: { bookingWasSaved = true; showBooking = false })
        }
        .sheet(isPresented: Binding(get: { showQr && ticket?.isActive == true }, set: { showQr = $0 })) {
            if let ticket { PassQrSheet(event: event, ticket: ticket) { showQr = false } }
        }
        .navigationDestination(isPresented: $showPasses) { VaultView(initialTab: .passes) }
        .navigationDestination(isPresented: $showChat) { EventChatView(event: event) }
    }

    private func openPasses() {
        if let showVaultPasses { showVaultPasses() } else { showPasses = true }
    }

    private func buy(_ pass: Pass) {
        pickedTierID = pass.id
        bookingTierID = pass.id
        showBooking = true
    }

    // MARK: - Top bar

    private var topBar: some View {
        RvTopBar(collapse >= 1 ? Fmt.displayName(event.name) : nil, overImage: true, onBack: { dismiss() }) {
            ShareLink(item: "\(Fmt.displayName(event.name)) · \(event.venue), \(event.city) · \(Fmt.partyDate(event.date)) on RAVERS.IN") {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(Rv.text)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Rv.background.opacity(0.6)))
                    .frame(width: RvSpace.touch, height: RvSpace.touch)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Share \(event.name)")
            CircleIconButton(isSaved ? "bookmark.fill" : "bookmark",
                             label: isSaved ? "Remove \(event.name) from saved" : "Save \(event.name)",
                             tint: Rv.text, background: Rv.background.opacity(0.6)) {
                UISelectionFeedbackGenerator().selectionChanged()
                PartyBookmarks.shared.toggle(event.id)
            }
        }
        .background(alignment: .top) {
            Rv.background.opacity(collapse)
                .overlay(alignment: .bottom) { if collapse >= 1 { Rectangle().fill(Rv.hairline8).frame(height: 1) } }
                .ignoresSafeArea(edges: .top)
        }
    }

    // MARK: - Hero and title

    private var hero: some View {
        let parallax = !reduced
        return ZStack {
            Color.clear
                .overlay {
                    PartyPoster(imageName: event.imageName)
                        .scaleEffect(parallax ? 1 + 0.06 * collapse : 1)
                        .offset(y: parallax ? max(scroll, 0) * 0.5 : 0)
                }
                .clipped()
                .accessibilityHidden(true)
            LinearGradient(stops: [
                .init(color: .black.opacity(0.5), location: 0), .init(color: .clear, location: 0.3),
                .init(color: .clear, location: 0.55), .init(color: Rv.background, location: 1),
            ], startPoint: .top, endPoint: .bottom)
            Rv.background.opacity(0.7 * collapse)
        }
        .frame(maxWidth: .infinity)
        .frame(height: heroHeight)
        .clipped()
    }

    /// "Sat 28 Nov · 9 PM to 4 AM · Warehouse 7, Peenya"
    private var metaLine: String {
        let day = { let f = DateFormatter(); f.dateFormat = "EEE d MMM"; return f.string(from: event.date) }()
        let when: String
        if let start = event.startTimeText, let end = event.endTimeText { when = "\(day) · \(start) to \(end)" }
        else if let start = event.startTimeText { when = "\(day) · \(start)" }
        else { when = Fmt.partyDate(event.date) }
        return event.placeLine.isEmpty ? when : "\(when) · \(event.placeLine)"
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: RvSpace.s) {
            Text(Fmt.displayName(event.name)).rvStyle(RvType.displayXL).foregroundStyle(Rv.text)
                .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(metaLine).rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
            if !event.genres.isEmpty {
                Text(event.genres.prefix(3).joined(separator: " · ")).rvStyle(RvType.label).foregroundStyle(Rv.textDim)
            }
            if isHosted { Text("Hosted by you").rvStyle(RvType.labelStrong).foregroundStyle(Rv.text) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Community and Rides, said once here as links.
    private var featureTags: some View {
        HStack(spacing: RvSpace.s) {
            RvOutlinedPill(text: "Community", symbol: "bubble.left.and.bubble.right", accessibility: "Community") {
                withAnimation(.easeOut(duration: 0.2)) { tab = .community }
            }
            RvOutlinedPill(text: "Rides", symbol: "location", accessibility: "Rides to this party") { showRides = true }
        }
    }

    // MARK: - Tabs

    /// Icon over label, 56 tall. The open one is bone with a bone bar that slides between tabs; never red.
    private var pageTabs: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { t in
                let on = t == tab
                Button {
                    if !on { UISelectionFeedbackGenerator().selectionChanged() }
                    withAnimation(.easeOut(duration: 0.2)) { tab = t }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: t.symbol).font(.system(size: 18)).frame(height: 22)
                        Text(t.rawValue).rvStyle(on ? RvType.labelStrong : RvType.label).lineLimit(1)
                    }
                    .foregroundStyle(on ? Rv.text : Rv.textMuted)
                    .frame(maxWidth: .infinity).frame(height: 56)
                    .overlay(alignment: .bottom) {
                        if on {
                            Capsule().fill(Rv.bone).frame(height: 2).padding(.horizontal, 18)
                                .matchedGeometryEffect(id: "line", in: tabLine)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(RvPressStyle(scale: 0.97))
                .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Rv.hairline8).frame(height: 1) }
    }

    // MARK: - Your pass (every tab)

    @ViewBuilder
    private var statusBlock: some View {
        if let ticket {
            VStack(alignment: .leading, spacing: RvSpace.m) {
                HeldPassCard(ticket: ticket, date: event.date, onShowQr: { showQr = true }, onOpenVault: openPasses)
                if bookings.count > 1 {
                    let people = bookings.filter(\.isActive).reduce(0) { $0 + $1.quantity }
                    Text("You have \(bookings.count) bookings for this party" + (people > 0 ? " · \(people) \(people == 1 ? "entry" : "entries") paid." : "."))
                        .rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                    TextAction("See all in Vault", action: openPasses)
                }
                if canBuy {
                    RvButton("Buy more passes", variant: .outline, enabled: !vault.isBusy, symbol: "plus") {
                        bookingTierID = nil
                        showBooking = true
                    }
                }
            }
            .padding(.top, RvSpace.l)
        }
    }

    // MARK: - Tab content

    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case .night: nightTab
        case .venue: venueTab
        case .passes: passesTab
        case .community: communityTab
        }
    }

    @ViewBuilder
    private var nightTab: some View {
        if !event.lineup.isEmpty {
            SectionHeader("Lineup").padding(.top, RvSpace.xl).padding(.bottom, RvSpace.m)
            lineup
        }
        if let about = event.about {
            SectionHeader(event.aboutTitle).padding(.top, RvSpace.xl).padding(.bottom, RvSpace.m)
            Text(about).rvStyle(RvType.body).foregroundStyle(Rv.textMuted).fixedSize(horizontal: false, vertical: true)
        }
        if event.lineup.isEmpty && event.about == nil {
            Text("No lineup listed yet.").rvStyle(RvType.label).foregroundStyle(Rv.textMuted).padding(.top, RvSpace.xl)
        }
    }

    private var venueTab: some View {
        VStack(alignment: .leading, spacing: RvSpace.xl) {
            venueFacts
            if let plan {
                VenueSection(plan: plan, passes: event.passes, heldZoneID: heldZoneID,
                             selectedZoneID: selectedZoneID ?? heldZoneID,
                             theme: VenueSceneData.theme(id: event.id, name: event.name, artists: event.lineup.map(\.artist)),
                             onSelect: { id in
                                 UISelectionFeedbackGenerator().selectionChanged()
                                 selectedZoneID = id
                             },
                             chooser: { passChooser($0) })
            }
        }
        .padding(.top, RvSpace.xl)
    }

    @ViewBuilder
    private var passesTab: some View {
        let listed: [Pass] = event.passes.isEmpty ? availableTiers : event.passes.sorted { $0.price < $1.price }
        if listed.isEmpty {
            Text("No passes listed for this party.").rvStyle(RvType.label).foregroundStyle(Rv.textMuted).padding(.top, RvSpace.xl)
        } else {
            passChooser(listed).padding(.top, RvSpace.xl)
        }
    }

    private var communityTab: some View {
        VStack(alignment: .leading, spacing: RvSpace.xl) {
            eventGroup
            if social.isAvailable {
                EventInterestRow(store: social, event: event)
                EventCommunitySection(store: social, event: event) { communityRoute = $0 }
            }
        }
        .padding(.top, RvSpace.xl)
    }

    /// Time column, then the artist in Display M (support acts muted), split by 12% hairlines.
    private var lineup: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Rv.hairline12).frame(height: 1)
            ForEach(Array(event.lineup.enumerated()), id: \.offset) { _, slot in
                HStack(alignment: .center, spacing: 0) {
                    Text(slot.time).rvStyle(RvType.mono).foregroundStyle(Rv.textMuted).frame(width: 68, alignment: .leading)
                    VStack(alignment: .leading, spacing: RvSpace.xxs) {
                        Text(slot.artist).rvStyle(RvType.displayM).foregroundStyle(slot.isHeadline ? Rv.text : Rv.textMuted).lineLimit(2)
                        if slot.isHeadline { Text("Headline set").rvStyle(RvType.label).foregroundStyle(Rv.textMuted) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, RvSpace.m)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(slot.time), \(slot.artist)" + (slot.isHeadline ? ", headline set" : ""))
                Rectangle().fill(Rv.hairline12).frame(height: 1)
            }
            if let end = event.endTimeText {
                Text("\(end) · lights up").rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, RvSpace.xs)
            }
        }
    }

    private var venueFacts: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Rv.hairline12).frame(height: 1)
            factRow("calendar", { let f = DateFormatter(); f.dateFormat = "EEEE d MMMM"; return f.string(from: event.date) }(),
                    Fmt.relativeDay(event.date), subColor: Rv.lime)
            if let start = event.startTimeText {
                factRow("clock", event.endTimeText.map { "\(start) to \($0)" } ?? start, "Doors")
            }
            HStack(alignment: .center, spacing: RvSpace.l) {
                Image(systemName: "mappin.and.ellipse").font(.system(size: 18)).foregroundStyle(Rv.textMuted).frame(width: 20)
                VStack(alignment: .leading, spacing: RvSpace.xxs) {
                    Text(event.venue).rvStyle(RvType.bodyStrong).foregroundStyle(Rv.text)
                    if !event.city.isEmpty { Text(event.city).rvStyle(RvType.label).foregroundStyle(Rv.textMuted) }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: RvSpace.s)
                DirectionsButton(event: event)
            }
            .padding(.vertical, RvSpace.m)
            Rectangle().fill(Rv.hairline12).frame(height: 1)
        }
    }

    private func factRow(_ symbol: String, _ title: String, _ sub: String?, subColor: Color = Rv.textMuted) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: RvSpace.l) {
                Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(Rv.textMuted).frame(width: 20)
                VStack(alignment: .leading, spacing: RvSpace.xxs) {
                    Text(title).rvStyle(RvType.bodyStrong).foregroundStyle(Rv.text)
                    if let sub { Text(sub).rvStyle(RvType.label).foregroundStyle(subColor) }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, RvSpace.m)
            .accessibilityElement(children: .combine)
            Rectangle().fill(Rv.hairline12).frame(height: 1)
        }
    }

    /// Passes tab: pick a tier (bone ring when picked, never red), then the one red Buy button.
    private func passChooser(_ listed: [Pass]) -> some View {
        // In one zone's list the pick is one of that zone's passes.
        let openHere = listed.filter { pass in availableTiers.contains { $0.id == pass.id } }
        let chosen = openHere.first { $0.id == pickedTierID } ?? openHere.first
        return VStack(alignment: .leading, spacing: RvSpace.m) {
            ForEach(listed) { pass in
                let open = openHere.contains { $0.id == pass.id }
                let on = chosen?.id == pass.id
                let shape = RoundedRectangle(cornerRadius: RvRadius.card, style: .continuous)
                Button { UISelectionFeedbackGenerator().selectionChanged(); pickedTierID = pass.id } label: {
                    HStack(spacing: RvSpace.m) {
                        if let plan { Circle().fill(plan.zoneFor(pass).color).frame(width: 10, height: 10) }
                        VStack(alignment: .leading, spacing: RvSpace.xxs) {
                            Text(pass.name).rvStyle(RvType.bodyStrong).foregroundStyle(Rv.text)
                            if let detail = pass.detail { Text(detail).rvStyle(RvType.label).foregroundStyle(Rv.textMuted) }
                        }
                        Spacer(minLength: RvSpace.s)
                        VStack(alignment: .trailing, spacing: RvSpace.xxs) {
                            Text(Fmt.rupees(PassGst.withGst(pass.price))).rvStyle(RvType.labelStrong).foregroundStyle(Rv.text)
                            if !open { Text("Sold out").rvStyle(RvType.caption).foregroundStyle(Rv.textDim) }
                            else if let r = pass.remaining { Text("\(r) left").rvStyle(RvType.caption).foregroundStyle(Rv.textMuted) }
                        }
                    }
                    .padding(RvSpace.l)
                    .background(shape.fill(on ? Rv.surface1 : Rv.background))
                    .overlay(shape.strokeBorder(on ? Rv.bone : Rv.hairline12, lineWidth: on ? 1.5 : 1))
                    .contentShape(shape)
                }
                .buttonStyle(RvPressStyle(scale: 0.985))
                .disabled(!open)
                .opacity(open ? 1 : 0.45)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Text(PassGst.note).rvStyle(RvType.caption).foregroundStyle(Rv.textMuted)
            if canBuy, let picked = chosen {
                RvButton("Get \(picked.name) · \(Fmt.rupees(PassGst.withGst(picked.price)))", enabled: !vault.isBusy) { buy(picked) }
            }
        }
    }

    // MARK: - Bottom bar

    /// Replaces Sold out on a hosted rave: it was never ticketed.
    private struct HostedRaveNotice: View {
        var body: some View {
            VStack(alignment: .leading, spacing: RvSpace.xxs) {
                Text("Hosted by you").rvStyle(RvType.labelStrong).foregroundStyle(Rv.text)
                Text("This is a free listing, so passes can't be booked here. Ticketed parties are published from Organizer.")
                    .rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    /// Sticky sheet: the pass picker, or what you can do with the pass you hold.
    private var ctaBar: some View {
        VStack(spacing: 0) {
            Group {
                if isHosted {
                    HostedRaveNotice()
                } else if let ticket, ticket.isActive {
                    RvButton("View pass", variant: .secondary, symbol: "qrcode") { showQr = true }
                } else if ticket != nil, canBuy {
                    passPicker
                } else if ticket != nil {
                    RvButton("View in Vault", variant: .secondary, symbol: "ticket") { openPasses() }
                } else if salesClosed {
                    RvButton("Sales closed", variant: .secondary, enabled: false) {}
                } else if !availableTiers.isEmpty {
                    passPicker
                } else if event.passes.isEmpty {
                    RvButton("Tickets coming soon", variant: .secondary, enabled: false) {}
                } else {
                    RvButton("Sold out", variant: .secondary, enabled: false) {}
                }
            }
            .frame(maxWidth: contentMaxWidth)
            .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.l).padding(.bottom, RvSpace.s)
        }
        .frame(maxWidth: .infinity)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: RvRadius.card, topTrailingRadius: RvRadius.card, style: .continuous)
                .fill(Rv.surface1).ignoresSafeArea(edges: .bottom)
        )
        .overlay {
            UnevenRoundedRectangle(topLeadingRadius: RvRadius.card, topTrailingRadius: RvRadius.card, style: .continuous)
                .stroke(Rv.hairline10, lineWidth: 1).ignoresSafeArea(edges: .bottom)
        }
    }

    /// Group pass header, tier tiles (when more than one), then "Get <tier> · ₹price".
    private var passPicker: some View {
        let single = sheetTiers.count == 1 ? sheetTiers.first : nil
        let note = [single?.remaining.map { "\($0) left" }, sheetTiers.contains { $0.price > 0 } ? PassGst.note : nil]
            .compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: RvSpace.m) {
            HStack(spacing: RvSpace.s) {
                Image(systemName: "person.3.fill").font(.system(size: 14)).foregroundStyle(Rv.text)
                Text("Group pass").rvStyle(RvType.labelStrong).foregroundStyle(Rv.text)
                Text(note.isEmpty ? "Your crew walks in on one pass" : note).rvStyle(RvType.caption).foregroundStyle(Rv.textMuted).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            if single == nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: RvSpace.s) {
                        ForEach(sheetTiers) { tier in
                            let open = availableTiers.contains { $0.id == tier.id }
                            let on = open && pickedTier?.id == tier.id
                            Button { UISelectionFeedbackGenerator().selectionChanged(); pickedTierID = tier.id; tour?.pressed(.pass) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tier.name).rvStyle(RvType.labelStrong).lineLimit(1)
                                    Text(Fmt.rupees(PassGst.withGst(tier.price))).rvStyle(RvType.label)
                                    if !open { Text("Sold out").rvStyle(RvType.caption) }
                                    else if let r = tier.remaining { Text("\(r) left").rvStyle(RvType.caption) }
                                }
                                .foregroundStyle(on ? Rv.ink : Rv.text)
                                .padding(.horizontal, RvSpace.m).padding(.vertical, RvSpace.s)
                                .frame(minWidth: 96, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: RvRadius.control).fill(on ? Rv.bone : Color.clear))
                                .overlay(RoundedRectangle(cornerRadius: RvRadius.control).strokeBorder(on ? Color.clear : Rv.hairline14))
                            }
                            .buttonStyle(RvPressStyle(scale: 0.97))
                            .disabled(!open).opacity(open ? 1 : 0.45)
                            // The app tour asks for another pass than the one already picked, so the price changes.
                            .tourSpot(tier.id == (availableTiers.dropFirst().first ?? availableTiers.first)?.id ? .pass : nil)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
            }
            RvButton(pickedTier.map { "Get \($0.name) · \(Fmt.rupees(PassGst.withGst($0.price)))" } ?? "Get a pass",
                     enabled: pickedTier != nil && !vault.isBusy) {
                if let picked = pickedTier { buy(picked) }
            }
            .tourSpot(.book)
        }
    }

    // MARK: - Community tab

    private var eventGroup: some View {
        let enabled = ticket?.grantsEventChat == true
        let message: String = {
            if enabled { return "Talk to the other pass holders heading to this one." }
            if ticket != nil { return "The chat is open to confirmed pass holders only." }
            return "Book a pass to join this party's chat. Access opens once payment is confirmed."
        }()
        return RvCard {
            HStack(alignment: .top, spacing: RvSpace.m) {
                Image(systemName: enabled ? "bubble.left.and.bubble.right.fill" : "lock")
                    .font(.system(size: 18)).foregroundStyle(Rv.textMuted).padding(.top, RvSpace.xxs)
                VStack(alignment: .leading, spacing: RvSpace.xs) {
                    Text("Pass holders chat").rvStyle(RvType.bodyStrong).foregroundStyle(Rv.text)
                    Text("Pass holders only").rvStyle(RvType.label).foregroundStyle(Rv.textDim)
                    Text(message).rvStyle(RvType.label).foregroundStyle(Rv.textMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer().frame(height: RvSpace.l)
            RvButton("Open chat", variant: .outline, enabled: enabled, symbol: "person.3.fill") { showChat = true }
            Spacer().frame(height: RvSpace.s)
            RvButton("Find a ride", variant: .ghost, symbol: "location") { showRides = true }
                .accessibilityLabel("Find a ride to this party")
        }
    }
}

// MARK: - Your pass

private func entries(_ n: Int) -> String { n == 1 ? "1 entry" : "\(n) entries" }

/// Your pass on this party: outlined card with the tier, entries and code, a tilted bone stamp, and Show QR.
private struct HeldPassCard: View {
    let ticket: Ticket
    let date: Date
    let onShowQr: () -> Void
    let onOpenVault: () -> Void

    var body: some View {
        RvCard {
            HStack(alignment: .center, spacing: RvSpace.m) {
                VStack(alignment: .leading, spacing: RvSpace.xs) {
                    Eyebrow("Your pass")
                    Text(ticket.tier.name).rvStyle(RvType.displayM).foregroundStyle(Rv.text).lineLimit(2)
                    Text("\(entries(ticket.quantity)), \(ticket.statusLabel.lowercased())").rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                    Text(ticket.code.map { "Code \($0)" } ?? "Booking \(String(ticket.id.prefix(8)).uppercased())")
                        .rvStyle(RvType.monoS).foregroundStyle(Rv.textDim).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                stamp
            }
            Spacer().frame(height: RvSpace.l)
            if ticket.isActive {
                RvButton("Show QR", variant: .secondary, symbol: "qrcode", action: onShowQr)
                    .accessibilityLabel("Show QR for your \(ticket.tier.name) pass")
            } else {
                TextAction("View in Vault", action: onOpenVault)
            }
        }
    }

    private var stamp: some View {
        let day = { let f = DateFormatter(); f.dateFormat = "d MMM"; return f.string(from: date) }()
        return VStack(spacing: 0) {
            Text(entries(ticket.quantity)).rvStyle(RvType.captionStrong).foregroundStyle(Rv.text).lineLimit(1)
            Text(day).rvStyle(RvType.title).foregroundStyle(Rv.text).lineLimit(1)
        }
        .frame(width: 96, height: 96)
        .overlay(Circle().strokeBorder(Rv.bone, lineWidth: 2))
        .overlay(Circle().strokeBorder(Rv.bone.opacity(0.5), lineWidth: 1).padding(6))
        .rotationEffect(.degrees(-10))
        .accessibilityHidden(true)
    }
}

private struct PassQrSheet: View {
    let event: Event
    let ticket: Ticket
    let onDone: () -> Void

    var body: some View {
        let content = ticket.code ?? ticket.id
        ScrollView {
            VStack(spacing: RvSpace.m) {
                Text(Fmt.displayName(event.name)).rvStyle(RvType.title).foregroundStyle(Rv.text).multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(ticket.tier.name).rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                RvDoorTicket(title: Fmt.displayName(event.name), meta: "Admits \(ticket.quantity) · \(ticket.tier.name)",
                             qrContent: content, cells: [], qrLabel: "Entry QR code for \(event.name)")
                    .frame(maxWidth: 360).padding(.vertical, RvSpace.xs)
                Text("Show this at the door. One scan lets \(ticket.quantity == 1 ? "you" : "all \(ticket.quantity) of you") in.")
                    .rvStyle(RvType.label).foregroundStyle(Rv.textMuted).multilineTextAlignment(.center)
                RvButton("Done", variant: .ghost, action: onDone).padding(.top, RvSpace.xs)
            }
            .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.xl).padding(.bottom, RvSpace.l)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Rv.surface1)
    }
}

#Preview {
    NavigationStack {
        EventDetailView(event: Event(
            id: "x", name: "VOID FREQUENCY", venue: "Warehouse 7, Peenya Industrial Area", city: "Bengaluru",
            distanceKm: 14.2, date: .now.addingTimeInterval(86400 * 5), genres: ["Techno", "Industrial"],
            fromPrice: 799, imageName: "party-1",
            passes: [Pass(id: "p1", name: "Phase 1", detail: "Entry", price: 799, remaining: 12),
                     Pass(id: "pit", name: "Front pit", detail: "Barrier access", price: 1499, remaining: 40),
                     Pass(id: "deck", name: "VIP deck", detail: "Private bar", price: 2999, remaining: nil)],
            startTimeText: "21:00", endTimeText: "04:00",
            lineup: [LineupSlot(time: "21:00", artist: "NULLPOINT"),
                     LineupSlot(time: "03:00", artist: "ARKA b2b NULLPOINT", isHeadline: true)],
            about: "Raw industrial techno inside a working warehouse."))
        .environment(VaultStore())
        .environment(PaymentMethodStore())
    }
}
