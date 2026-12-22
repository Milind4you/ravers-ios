//
//  CommunityHubView.swift
//  Raverse-ios
//
//  Partner's Community tab, Android and iOS features combined: the party you're going to, Offline Groups,
//  the feature tiles (Live Connect, Extra Tickets, Buzz Feed, Carpools, Find My Crew, Travel Together,
//  Lost & Found, Leaderboard), your groups, the party's board, the share card and the sign-off.
//

import SwiftUI

enum CommunityRoute: Hashable {
    case tickets(party: String? = nil)
    case buzz
    case carpools(party: String? = nil)
    case travel(party: String? = nil)
    case crews(party: String? = nil)
    case lostFound
    case leaderboard
    case group(String)
}

struct CommunityHubView: View {
    /// Live Connect goes back to Partner's swipe deck (and its Nearby list).
    var onLiveConnect: (() -> Void)?
    /// Opens Offline Groups; the row shows only when this is set.
    var onOfflineGroups: (() -> Void)?
    /// Shown inside Partner's Community segment: no header of its own (Partner's sits above it).
    var embedded = false
    @Environment(\.dismiss) private var dismiss
    @Environment(VaultStore.self) private var vault
    @AppStorage("party.city") private var savedCity = ""
    @State private var showCityPicker = false
    @State private var groups = CommunityList<MyGroup>()
    @State private var posts = CommunityList<CommunityPost>()
    @State private var live = CommunityLive()
    @State private var pickedPartyID: String?
    @State private var choosingParty = false
    @State private var topic: PostCategory = .all
    @State private var composing = false
    @State private var moderation = PostModeration()
    /// The open feature. State-driven pushes only: mixing NavigationLink(value:) with a view pushed by
    /// NavigationLink { } made SwiftUI slide the new screen under the hub.
    @State private var route: CommunityRoute?
    private var parties: UpcomingParties { UpcomingParties.shared }

    private var city: String? { savedCity.isEmpty ? nil : savedCity }

    /// The party this Community is about: your pick, else one you hold a pass for, else the first in your city.
    private var party: Event? {
        let list = parties.events
        if let id = pickedPartyID, let e = list.first(where: { $0.id == id }) { return e }
        if let held = list.first(where: { vault.ticket(for: $0.id)?.isActive == true }) { return held }
        if let city, let here = list.first(where: { CityCatalog.matches($0.city, city) }) { return here }
        return list.first
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: RvSpace.xl) {
                if !embedded {
                    CommunityHeader("Community", city: city ?? "All cities", onCity: { showCityPicker = true }, onBack: { dismiss() })
                }
                promise
                if let onOfflineGroups { SquadsEntryCard(action: onOfflineGroups) }
                features
                myGroups
                board
                RvShareCard()
                RvSignOff()
            }
            .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.s)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .background(Rv.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $route) { CommunityDestination(route: $0) }
        .fullScreenCover(isPresented: $showCityPicker) {
            CityPickerView(current: city, partyCounts: [:]) { picked in savedCity = picked ?? "" }
        }
        .sheet(isPresented: $choosingParty) {
            CommunityPartySheet(events: parties.events, selected: party?.id,
                                held: { vault.ticket(for: $0)?.isActive == true }) { pickedPartyID = $0.id }
        }
        .sheet(isPresented: $composing) {
            if let party {
                PostComposer(kind: .discussion, partyID: party.id, city: party.city,
                             categories: PostCategory.allCases.filter { $0 != .all }) {
                    Task { await loadBoard() }
                }
            }
        }
        .postModeration(moderation, party: party?.id) { PostActions.remove($0, from: posts) }
        .refreshable { await parties.load(); await loadBoard() }
        .task {
            await parties.load()
            await groups.load { try await CommunityService.myGroups() }
            live.start("hub", tables: [.init(name: "community_groups"), .init(name: "community_group_messages"),
                                       .init(name: "community_posts")]) {
                await groups.load { try await CommunityService.myGroups() }
                await loadBoard()
            }
        }
        .task(id: "\(party?.id ?? "-")|\(topic.rawValue)") { await loadBoard() }
        .onDisappear { live.stop() }
    }

    private func loadBoard() async {
        guard let id = party?.id else { return }
        await posts.load { try await CommunityService.feed(kind: "discussion", party: id, category: topic) }
    }

    // MARK: Party promise (Android CommunityPromise)

    private var promise: some View {
        RvCard(padding: RvSpace.cardHero) {
            Eyebrow("Your party's Community")
            Text("Meet your crew before the night.").rvStyle(RvType.title).foregroundStyle(Rv.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader).padding(.top, RvSpace.m)
            if let party {
                VStack(alignment: .leading, spacing: RvSpace.s) {
                    RvContextLine(line: ContextLine(text: "\(Fmt.titleCase(party.name)) · \(Fmt.partyDate(party.date))",
                                                    clickLabel: "Choose a party", onClick: { choosingParty = true }))
                    if vault.ticket(for: party.id)?.isActive == true { RvTag("Your pass", status: true) }
                }
                .padding(.top, RvSpace.m)
            } else {
                Text("No upcoming parties yet. Community opens for a party once it is listed.")
                    .rvStyle(RvType.labelRegular).foregroundStyle(Rv.textMuted).padding(.top, RvSpace.m)
            }
        }
    }

    // MARK: Feature tiles

    private var features: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: RvSpace.m), count: 3), spacing: RvSpace.m) {
            ForEach(CommunityFeature.all) { f in
                CommunityFeatureTile(feature: f, party: party?.id, onRoute: { route = $0 },
                                     onLiveConnect: { if let onLiveConnect { onLiveConnect() } else { dismiss() } })
            }
        }
    }

    // MARK: Groups

    @ViewBuilder private var myGroups: some View {
        if !groups.items.isEmpty {
            VStack(alignment: .leading, spacing: RvSpace.m) {
                SectionHeader("Your groups")
                let shape = RoundedRectangle(cornerRadius: RvRadius.card, style: .continuous)
                VStack(spacing: 0) {
                    ForEach(Array(groups.items.prefix(6).enumerated()), id: \.element.id) { i, g in
                        if i > 0 { Rectangle().fill(Rv.hairline8).frame(height: 1) }
                        Button { route = .group(g.id) } label: { GroupRow(group: g) }.buttonStyle(.plain)
                    }
                }
                .padding(.vertical, RvSpace.xs)
                .background(shape.fill(Rv.background))
                .overlay(shape.strokeBorder(Rv.hairline12, lineWidth: 1))
            }
        }
    }

    // MARK: The board (Android "The board")

    @ViewBuilder private var board: some View {
        if let party {
            VStack(alignment: .leading, spacing: RvSpace.m) {
                SectionHeader("The board", action: "Post") { composing = true }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: RvSpace.s) {
                        ForEach(PostCategory.allCases) { c in
                            RvSelectChip(text: c.label, selected: topic == c) { topic = c }
                        }
                    }
                }
                .scrollClipDisabled()
                if posts.items.isEmpty, posts.error == nil, posts.loaded {
                    RvEmptyState(symbol: "bubble.left.and.bubble.right", title: topic == .all ? "Start the chat for this party" : "Nothing in \(topic.label) yet",
                                 message: topic == .all
                                    ? "Ask about the venue, pricing or meeting up. Everyone going to \(Fmt.titleCase(party.name)) can see it."
                                    : "No posts in \(topic.label) yet. Ask the first question.",
                                 actionTitle: "Write a post") { composing = true }
                } else {
                    CommunityListState(loaded: posts.loaded, isEmpty: posts.items.isEmpty, error: posts.error,
                                       emptySymbol: "bubble.left.and.bubble.right", emptyTitle: "", emptyMessage: "",
                                       actionTitle: "Write a post", onAction: { composing = true },
                                       onRetry: { Task { await loadBoard() } })
                    ForEach(posts.items) { post in
                        PostCard(post: post, onLike: { PostActions.like(post, in: posts) },
                                 onDelete: { PostActions.delete(post, in: posts) },
                                 onReport: { PostActions.report(post.author, in: posts) },
                                 onReportPost: { moderation.reporting = post },
                                 onHide: moderation.isModerator ? { moderation.hide(post) { PostActions.remove(post, from: posts) } } : nil)
                    }
                }
            }
        }
    }
}

/// "Choose a party" sheet for the Community tab (Android PartyPickerSheet).
private struct CommunityPartySheet: View {
    let events: [Event]
    let selected: String?
    let held: (String) -> Bool
    let onPick: (Event) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    if events.isEmpty {
                        Text("No upcoming parties yet.").rvStyle(RvType.labelRegular).foregroundStyle(Rv.textMuted)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(RvSpace.gutter)
                    }
                    ForEach(events) { e in
                        Button { onPick(e); dismiss() } label: {
                            HStack(spacing: RvSpace.m) {
                                PartyPoster(imageName: e.imageName).frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: RvRadius.thumb))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Fmt.titleCase(e.name)).rvStyle(RvType.bodyStrong).foregroundStyle(Rv.text).lineLimit(1)
                                    Text("\(e.city) · \(Fmt.partyDate(e.date))").rvStyle(RvType.label)
                                        .foregroundStyle(Rv.textMuted).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                if held(e.id) { RvTag("Your pass", status: true) }
                                if e.id == selected {
                                    Image(systemName: "checkmark").font(.system(size: 16, weight: .semibold)).foregroundStyle(Rv.text)
                                }
                            }
                            .padding(.horizontal, RvSpace.gutter).padding(.vertical, RvSpace.m)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(e.id == selected ? .isSelected : [])
                    }
                }
            }
            .background(Rv.surface1.ignoresSafeArea())
            .navigationTitle("Choose a party")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Rv.surface1)
        .environment(\.colorScheme, .dark)
    }
}

/// One Community feature (shared by the hub and Partner's Community grid).
struct CommunityFeature: Identifiable {
    let id: String; let title: String; let symbol: String; let route: CommunityRoute?

    static let all: [CommunityFeature] = [
        CommunityFeature(id: "live", title: "Live Connect", symbol: "person.fill.badge.plus", route: nil),
        CommunityFeature(id: "tickets", title: "Extra Tickets", symbol: "ticket.fill", route: .tickets()),
        CommunityFeature(id: "buzz", title: "Buzz Feed", symbol: "bolt.square.fill", route: .buzz),
        CommunityFeature(id: "carpools", title: "Carpools", symbol: "car.fill", route: .carpools()),
        CommunityFeature(id: "crew", title: "Find My Crew", symbol: "person.3.fill", route: .crews()),
        CommunityFeature(id: "travel", title: "Travel Together", symbol: "airplane.departure", route: .travel()),
        CommunityFeature(id: "lost", title: "Lost & Found", symbol: "magnifyingglass.circle.fill", route: .lostFound),
        CommunityFeature(id: "board", title: "Leaderboard", symbol: "trophy.fill", route: .leaderboard),
    ]
}

/// A square feature tile: icon over title.
struct CommunityTileLabel: View {
    let title: String
    let symbol: String
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(spacing: RvSpace.s) {
            Image(systemName: symbol).font(.system(size: 30, weight: .semibold)).foregroundStyle(Rv.red)
                .frame(height: 44)
            Text(title).rvStyle(RvType.labelStrong).foregroundStyle(Rv.text).multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, minHeight: 112)
        .padding(RvSpace.s)
        .background(shape.fill(Rv.surface1))
        .overlay(shape.strokeBorder(Rv.hairline10, lineWidth: 1))
        .contentShape(shape)
    }
}

struct CommunityFeatureTile: View {
    let feature: CommunityFeature
    var party: String? = nil
    let onRoute: (CommunityRoute) -> Void
    let onLiveConnect: () -> Void

    /// Party-scoped features open on the party chosen above.
    private var target: CommunityRoute? {
        switch feature.route {
        case .tickets?: .tickets(party: party)
        case .carpools?: .carpools(party: party)
        case .travel?: .travel(party: party)
        case .crews?: .crews(party: party)
        default: feature.route
        }
    }

    var body: some View {
        let label = CommunityTileLabel(title: feature.title, symbol: feature.symbol)
        if let target {
            Button { onRoute(target) } label: { label }
                .buttonStyle(RvPressStyle(scale: 0.96))
                .accessibilityLabel("Open \(feature.title)")
        } else {
            Button(action: onLiveConnect) { label }
                .buttonStyle(RvPressStyle(scale: 0.96))
                .accessibilityLabel(feature.title)
                .accessibilityHint("Opens Swipe and the ravers nearby")
        }
    }
}

struct GroupRow: View {
    let group: MyGroup
    var body: some View {
        HStack(spacing: RvSpace.m) {
            Image(systemName: group.symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(Rv.text)
                .frame(width: 40, height: 40).background(Circle().fill(Rv.surface3))
            VStack(alignment: .leading, spacing: 2) {
                Text(group.name).rvStyle(RvType.bodyStrong).foregroundStyle(Rv.text).lineLimit(1)
                Text(group.lastMessage ?? group.partyName ?? "\(group.members) members")
                    .rvStyle(RvType.label).foregroundStyle(Rv.textMuted).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let at = group.lastMessageAt {
                Text(CommunityTime.ago(at)).rvStyle(RvType.caption).foregroundStyle(Rv.textDim)
            }
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Rv.textDim)
        }
        .padding(.horizontal, RvSpace.l).padding(.vertical, RvSpace.m)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Where each route goes (shared by the hub and the event page).
struct CommunityDestination: View {
    let route: CommunityRoute
    var body: some View {
        switch route {
        case .tickets(let party): ExtraTicketsView(partyID: party)
        case .buzz: PostFeedView(mode: .buzz)
        case .lostFound: PostFeedView(mode: .lostFound)
        case .carpools(let party): RidesView(kind: .carpool, partyID: party)
        case .travel(let party): RidesView(kind: .travel, partyID: party)
        case .crews(let party): CrewsView(partyID: party)
        case .leaderboard: LeaderboardView()
        case .group(let id): GroupChatView(groupID: id)
        }
    }
}
