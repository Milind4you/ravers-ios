//
//  PartyView.swift
//  Raverse-ios
//
//  The Party feed, matching Android's redesign: hero with city picker, sticky genre chips, DJ circles,
//  Today / Tomorrow / This weekend tiles and full-width party cards. iOS keeps its Liquid Glass surfaces.
//
import SwiftUI
import UIKit

struct PartyView: View {
    @State private var model = PartyViewModel()
    private var bookmarks: PartyBookmarks { PartyBookmarks.shared }
    /// The picked city, kept between launches ("" = every city).
    @AppStorage("party.city") private var savedCity = ""
    @State private var showCityPicker = false
    @State private var showMap = false
    @State private var when: PartyWhen?
    @State private var openDj: Dj?
    @State private var showAllArtists = false
    @State private var openEvent: Event?
    @State private var searchText = ""
    @State private var openRides = false
    @State private var pastHeader = false
    /// Going / discussion counts on the cards, kept live while the list is on screen.
    @State private var cardSocial: [String: PartyCardSocial] = [:]
    @State private var cardLive = CommunityLive()
    @FocusState private var searchFocused: Bool
    private var searching: Bool { searchFocused || !searchText.trimmingCharacters(in: .whitespaces).isEmpty }
    /// Search looks at every party (any genre, city or date), plus a hosted rave.
    private var searchPool: [Event] { model.events }
    private var searchHints: [String] {
        var hints = ["techno", city.map(CityCatalog.canonical) ?? "Bengaluru"]
        hints += Dj.from(model.events).prefix(2).map(\.name)
        hints += model.events.prefix(2).map(\.venue)
        hints += ["house", "this weekend's parties"]
        return hints
    }

    private var savedIDs: Set<String> { bookmarks.ids }
    private var city: String? {
        get { savedCity.isEmpty ? nil : savedCity }
        nonmutating set { savedCity = newValue ?? "" }
    }
    /// Upcoming parties per city, for the picker's counts.
    private var partyCounts: [String: Int] {
        Dictionary(grouping: model.events, by: { CityCatalog.canonical($0.city) }).mapValues(\.count)
    }
    /// Parties for the genre and city (DJs follow this, not the date filter).
    private var inCity: [Event] { publishedEvents.filter { e in city.map { CityCatalog.matches(e.city, $0) } ?? true } }
    private var shown: [Event] { inCity.filter { e in when.map { $0.contains(e.date) } ?? true } }
    /// The map shows parties in every city for the genre and date picked; it opens on the picked city.
    private var mapEvents: [Event] { publishedEvents.filter { e in when.map { $0.contains(e.date) } ?? true } }
    private var djs: [Dj] { Dj.from(inCity.filter { !$0.id.hasPrefix("hosted-rave-") }) }
    /// The flagged artist of the week when they play here, else the top headliner.
    private var artistOfWeek: Dj? { djs.first { ArtistCatalog.info(for: $0).featured } ?? djs.first }

    @Environment(VaultStore.self) private var vault
    @Environment(WalletStore.self) private var wallet
    @Environment(\.jumpToTab) private var jumpToTab
    @Environment(\.showVaultPasses) private var showVaultPasses
    @State private var showSearch = false
    @State private var payAtBar = false
    @Environment(Walkthrough.self) private var tour: Walkthrough?
    /// The party the app tour opens: one with more than one kind of pass to pick, when there is one.
    private var tourParty: Event? {
        shown.prefix(8).first { e in vault.ticket(for: e.id) == nil && e.date > .now && e.passes.filter { ($0.remaining ?? 1) > 0 }.count > 1 } ?? shown.first
    }

    /// Party you go to next (else the soonest one) for the carpools card.
    private var rideTo: Event? {
        let today = Calendar.current.startOfDay(for: .now)
        return vault.tickets.filter { $0.isActive && $0.event.date >= today }.min { $0.event.date < $1.event.date }?.event
            ?? model.events.first
    }
    private var deck: [DeckCard] { DeckCard.deck(tickets: vault.tickets, rideTo: rideTo) }
    /// Rave Tokens left, shown on the pass card when the wallet is on and there is something to spend.
    private var tokensLeft: Int? { wallet.flags.walletEnabled && wallet.balance > 0 ? wallet.balance : nil }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                TabHeader("Parties",
                          contextLine: ContextLine(text: city.map(CityCatalog.canonical) ?? "All cities", clickLabel: "Change city",
                                                   onClick: { showCityPicker = true }),
                          logo: true, plannerSlot: true) {
                    CircleIconButton("map", label: "Show parties on a map") { showMap = true }
                    CircleIconButton("magnifyingglass", label: "Search parties") { showSearch = true }
                }
                .background(alignment: .topLeading) {
                    // Red bloom, top left; it scrolls away with the header (2b RedBloomBackground).
                    RadialGradient(colors: [Rv.red.opacity(0.30), Rv.red.opacity(0.08), .clear], center: .topLeading,
                                   startRadius: 0, endRadius: 430)
                        .frame(width: 540, height: 430)
                        .offset(y: -120)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                PartyDeckView(cards: deck) { card in
                    switch card {
                    case .pass(let event, let admits, let isNext):
                        TonightCard(eyebrow: isNext ? "Your next pass" : "Upcoming pass", event: event, admits: admits,
                                    tokensLeft: tokensLeft,
                                    onOpen: { openEvent = event },
                                    onShowPass: { showVaultPasses?() ?? jumpToTab?(.vault(.passes)) },
                                    onPay: tokensLeft == nil ? nil : { payAtBar = true })
                    case .feature(let feature, let line):
                        FeatureCard(feature: feature, line: line) {
                            switch feature {
                            case .groupPass: withAnimation { proxy.scrollTo("genres", anchor: .top) }
                            case .rides: openRides = true
                            case .partner: jumpToTab?(.partner)
                            }
                        }
                    }
                }
                .padding(.top, RvSpace.xs)
                WhenTabs(selected: $when)
                    .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.l)

                Section {
                    if !djs.isEmpty {
                        DjRow(djs: djs) { openDj = $0 }
                            .padding(.top, RvSpace.s).padding(.bottom, RvSpace.l)
                    }
                    Color.clear.frame(height: 1).id("parties")
                    content
                    if model.loaded || !model.events.isEmpty {
                        RvSignOff().padding(.horizontal, RvSpace.gutter)
                    }
                } header: {
                    genreChips.id("genres")
                }
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .plannerScrollHide(.party)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 240 } action: { _, past in
            pastHeader = past
        }
        .task(id: "\(tour?.step?.spot == .party)\(tourParty?.id ?? "")") {
            guard tour?.step?.spot == .party, let party = tourParty else { return }
            withAnimation(RvMotion.easeOut) { proxy.scrollTo("parties", anchor: UnitPoint(x: 0.5, y: 0.12)) }
            guard party.id != shown.first?.id else { return }
            try? await Task.sleep(for: .milliseconds(200))
            withAnimation(RvMotion.easeOut) { proxy.scrollTo(party.id, anchor: UnitPoint(x: 0.5, y: 0.22)) }
        }
        }
        // Once the header has scrolled away, the status bar area turns black so cards never slide under the clock.
        .overlay(alignment: .top) {
            GeometryReader { g in
                Rv.background
                    .frame(height: g.safeAreaInsets.top)
                    .offset(y: -g.safeAreaInsets.top)
            }
            .frame(height: 0)
            .opacity(pastHeader ? 1 : 0)
            .animation(.easeOut(duration: 0.15), value: pastHeader)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .background(Rv.background.ignoresSafeArea())
        .refreshable { await model.load() }
        .task {
            await model.load()
            await ArtistFollows.shared.refresh(Dj.from(model.events))
        }
        .toolbar(.hidden, for: .navigationBar)
        .tabBarRoot()
        .onChange(of: tour?.page) { _, page in
            if page == .event { if openEvent == nil { openEvent = tourParty } } else { openEvent = nil }
        }
        .navigationDestination(item: $openEvent) { EventDetailView(event: $0) }
        .navigationDestination(item: $openDj) { ArtistProfileView(dj: $0) }
        .navigationDestination(isPresented: $showAllArtists) { AllArtistsView(djs: djs) }
        .navigationDestination(isPresented: $openRides) { RidesView(kind: .carpool, partyID: rideTo?.id) }
        .fullScreenCover(isPresented: $showSearch) { searchCover }
        .fullScreenCover(isPresented: $payAtBar) { PayFlowView() }
        .fullScreenCover(isPresented: $showMap) {
            PartyMapView(events: mapEvents, focusCity: city, savedIDs: savedIDs, onSave: toggleSave) { event in
                showMap = false
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    openEvent = event
                }
            }
        }
        .fullScreenCover(isPresented: $showCityPicker) {
            CityPickerView(current: city, partyCounts: partyCounts) { picked in
                withAnimation(.snappy) { city = picked }
            }
        }
    }

    /// Full-screen search, as on Android (PartySearchView).
    private var searchCover: some View {
        VStack(spacing: 0) {
            HStack(spacing: RvSpace.s) {
                PartySearchBar(text: $searchText, focused: $searchFocused, hints: searchHints)
                Button("Cancel") { searchText = ""; searchFocused = false; showSearch = false }
                    .rvStyle(RvType.bodyStrong).foregroundStyle(Rv.text).frame(minHeight: 44)
            }
            .padding(.horizontal, RvSpace.gutter).padding(.vertical, RvSpace.s)
            ScrollView {
                PartySearchResults(query: searchText, events: searchPool, djs: Dj.from(model.events), city: city,
                                   savedIDs: savedIDs, genres: model.genres,
                                   onPick: { searchText = $0 },
                                   onOpen: { e in showSearch = false; openEvent = e },
                                   onOpenDj: { d in showSearch = false; openDj = d },
                                   onSave: toggleSave)
                    .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .background(Rv.background.ignoresSafeArea())
        .onAppear { searchFocused = true }
    }

    // MARK: - Pieces

    private var cityPicker: some View {
        Button { showCityPicker = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "mappin").foregroundStyle(Color.rvRed)
                Text(city.map(CityCatalog.canonical) ?? "All cities").foregroundStyle(Color.rvText).lineLimit(1)
                Image(systemName: "chevron.down").font(.brand(.caption)).foregroundStyle(Color.rvTextMuted)
            }
            .font(.brand(size: 14, weight: .semibold))
            .padding(.horizontal, 14).frame(minHeight: 44)
            .rvFlatGlass(.regular.interactive(), in: Capsule())
        }
        .accessibilityLabel("City, \(city ?? "All cities"). Change city")
    }

    /// Opens every party on a map, starting on the picked city.
    private var mapButton: some View {
        Button { showMap = true } label: {
            Image(systemName: "map.fill")
                .font(.brand(size: 16, weight: .semibold))
                .foregroundStyle(Color.rvRed)
                .frame(width: 44, height: 44)
                .rvFlatGlass(.regular.interactive(), in: Circle())
        }
        .accessibilityLabel("Show parties on a map")
    }

    private var genreChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RvSpace.s) {
                ForEach(model.genres, id: \.self) { genre in
                    GenreChip(genre: genre, selected: model.selectedGenre == genre) {
                        withAnimation(.snappy) { model.selectedGenre = genre }
                    }
                }
            }
            .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.m).padding(.bottom, RvSpace.s)
        }
        .background(Rv.background)
    }

    @ViewBuilder private var content: some View {
        if let error = model.errorMessage, model.events.isEmpty {
            RvErrorState(message: error) { Task { await model.load() } }
                .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.xl)
        } else if !model.loaded && model.isLoading && shown.isEmpty {
            VStack(spacing: RvSpace.xl) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: RvRadius.card).fill(Rv.surface).frame(height: 320)
                }
            }
            .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.xl)
            .accessibilityLabel("Loading parties")
        } else if shown.isEmpty {
            RvEmptyState(
                symbol: "waveform",
                title: when.map { "No parties \($0.label.lowercased())" }
                    ?? (city != nil && model.selectedGenre == "All" ? "No nights in \(city!) yet" : "No \(model.selectedGenre) nights yet"),
                message: when != nil ? "Nothing on for that date yet. Browse every upcoming party instead."
                    : "Nothing on the calendar for this sound right now. Check back soon or browse every party.",
                actionTitle: "Show all"
            ) {
                withAnimation { model.selectedGenre = "All"; city = nil; when = nil }
            }
            .padding(.top, RvSpace.xl)
        } else {
            LazyVStack(spacing: RvSpace.xl) {
                ForEach(shown) { event in
                    Button { openEvent = event; tour?.pressed(.party) } label: {
                        PartyRowCard(event: event, isSaved: savedIDs.contains(event.id), showCity: city == nil) { toggleSave(event) }
                    }
                    .buttonStyle(RvPressStyle(scale: 0.985))
                    .tourSpot(tour?.active == true && event.id == tourParty?.id ? .party : nil)
                    .accessibilityHint("Opens the party")
                }
            }
            .padding(.horizontal, RvSpace.gutter)
        }
    }

    private func emptyState(title: String, message: String, action: String, perform: @escaping () -> Void) -> some View {
        RvEmptyState(symbol: "waveform", title: title, message: message, actionTitle: action, onAction: perform)
    }

    /// Keeps the last good counts when the server can't be reached (or Community isn't switched on yet).
    private func loadCardSocial() async {
        guard let fresh = try? await CommunityService.socialList(shown.map(\.id)) else { return }
        cardSocial.merge(fresh) { _, new in new }
    }

    private func toggleSave(_ event: Event) {
        UISelectionFeedbackGenerator().selectionChanged()
        bookmarks.toggle(event.id)
    }


    /// The feed. (The old profile-only "Host a rave" listing is gone: hosting is now a request that RAVERS.IN
    /// reviews and publishes as a real party, so it arrives through `model` like every other party.)
    private var publishedEvents: [Event] { model.filteredEvents }
}

#Preview {
    NavigationStack {
        PartyView()
    }
    .environment(ProfileViewModel())
}
