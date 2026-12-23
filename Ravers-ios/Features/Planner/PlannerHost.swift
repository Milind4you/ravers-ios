//
//  PlannerHost.swift
//  The AI planner button and the panel it grows into (Android PlannerHost.kt). One Rave bunny is drawn
//  for both: it jumps out of the button, spins around once and lands at the top of the panel, while the
//  panel opens as a circle from the button. Sits above the tabs so it stays put while a page scrolls.
//

import SwiftUI

private enum PlannerRoute: Hashable {
    case event(Event)
    case product(Product)
    case crews(String)
}

struct PlannerHost: View {
    /// The tab on screen, when it is one that shows the planner.
    let tab: PlannerTab?
    /// True while that tab's first screen is showing.
    let onTabRoot: Bool

    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scenePhase
    @Environment(Walkthrough.self) private var tour: Walkthrough?
    @State private var voice = PlannerVoice()
    @State private var motion = BunnyMotion()
    /// The open/close move: where it started and when.
    @State private var fromProgress: Double = 0
    @State private var movedAt: Date = .distantPast
    @State private var lastTab: PlannerTab = .party
    @State private var path: [PlannerRoute] = []
    private var store: PlannerStore { PlannerStore.shared }

    private static let rest: CGFloat = 48
    private static let hero: CGFloat = 168
    private static let chat: CGFloat = 72
    private static let openSeconds = 0.62
    private static let closeSeconds = 0.38

    private var visible: Bool { tab != nil && onTabRoot && store.buttonHidden[tab!] != true }

    private func progress(at date: Date) -> Double { progress(at: date, open: store.isOpen) }

    private func progress(at date: Date, open: Bool) -> Double {
        let target: Double = open ? 1 : 0
        if reduced { return target }
        let span = open ? Self.openSeconds : Self.closeSeconds
        let t = min(max(date.timeIntervalSince(movedAt) / span, 0), 1)
        // Ease out with a little settle, like Android's spring at 0.9 damping.
        let e = 1 - pow(1 - t, 3)
        return fromProgress + (target - fromProgress) * e
    }

    var body: some View {
        GeometryReader { geo in
            let running = visible || store.isOpen || progress(at: .now) > 0.001
            TimelineView(.animation(minimumInterval: store.isOpen ? nil : 1.0 / 40, paused: !running)) { ctx in
                let p = progress(at: ctx.date)
                frame(geo: geo, p: p, date: ctx.date)
            }
        }
        .ignoresSafeArea(.keyboard)
        .onChange(of: store.isOpen) { _, open in
            // Start the new move from wherever the old one had got to.
            fromProgress = progress(at: .now, open: !open)
            movedAt = .now
            if !open { voice.cancel(); voice.hush(); path = [] }
        }
        .onChange(of: tab) { _, t in if let t { lastTab = t } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { voice.cancel(); voice.hush() } }
        .onChange(of: store.lines.count) { _, _ in
            if store.isOpen, !reduced, store.lines.last?.reply != nil { motion.cheer() }
        }
        .onAppear { if let tab { lastTab = tab }; store.prepare() }
    }

    @ViewBuilder
    private func frame(geo: GeometryProxy, p: Double, date: Date) -> some View {
        let w = geo.size.width
        // The reader already starts below the status bar.
        let top: CGFloat = 0
        let inChat = store.lines.isEmpty ? 0.0 : 1.0
        let heroSide = Self.hero + (Self.chat - Self.hero) * inChat
        let side = Self.rest + (heroSide - Self.rest) * p
        let from = CGPoint(x: w - RvSpace.gutter - Self.rest / 2, y: top + RvSpace.s + Self.rest / 2)
        let toY = (top + Self.rest + RvSpace.l + heroSide / 2) * (1 - inChat) + (top + RvSpace.s + heroSide / 2) * inChat
        let center = CGPoint(x: from.x + (w / 2 - from.x) * p, y: from.y + (toY - from.y) * p)
        let shown = (visible || store.isOpen) ? 1.0 : 0.0
        let _ = step(date: date)

        ZStack(alignment: .topLeading) {
            if p > 0.001 {
                panel
                    .mask {
                        // A circle that opens from the button until it covers the farthest corner.
                        let r = hypot(w, geo.size.height + top) * p
                        Circle().frame(width: r * 2, height: r * 2)
                            .position(x: w - 40, y: top + 32)
                    }
                    .opacity(1)
            }
            if !store.isOpen && p < 0.999 {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    store.isOpen = true
                    tour?.pressed(.button)
                } label: { Color.clear.frame(width: Self.rest, height: Self.rest).contentShape(Circle()) }
                .buttonStyle(RvPressStyle(scale: 0.94))
                .tourSpot(.button)
                .position(from)
                .opacity(shown * (1 - p))
                .disabled(!visible)
                .accessibilityLabel("Rave Bunny")
                .accessibilityHidden(!visible)
            }
            if path.isEmpty && (shown > 0 || p > 0.001) {
                RaveBunnyCanvas(pose: pose(p))
                    .frame(width: side * BunnyPose.room, height: side * BunnyPose.room)
                    .position(center)
                    .opacity(max(shown, p))
                    .offset(y: reduced ? 0 : (max(shown, p) - 1) * Self.rest)
                    .animation(.easeOut(duration: 0.15), value: shown)
            }
        }
        .frame(width: w, height: geo.size.height, alignment: .topLeading)
    }

    private func step(date: Date) {
        if reduced { motion.reset(); return }
        motion.advance(to: date, listening: store.isOpen && voice.listening, level: voice.level,
                       thinking: store.isOpen && store.sending, speaking: store.isOpen && voice.speaking)
    }

    private func pose(_ p: Double) -> BunnyPose {
        var b = motion.pose
        let f = Float(min(max(p, 0), 1))
        let arc: Float = reduced ? 0 : sin(f * .pi)
        // On the way it spins around once and jumps.
        b.yaw += reduced ? 0 : f * 2 * .pi
        b.hop += arc * 0.2
        b.perk = max(b.perk, arc)
        b.glow *= f
        return b
    }

    // MARK: Panel

    private var panel: some View {
        PlannerPanel(tab: tab ?? lastTab, voice: voice, path: $path) { store.isOpen = false }
    }
}

private struct PlannerPanel: View {
    let tab: PlannerTab
    let voice: PlannerVoice
    @Binding var path: [PlannerRoute]
    let onClose: () -> Void

    @Environment(ProfileViewModel.self) private var profile
    @Environment(VaultStore.self) private var vault
    @State private var draft = ""
    private var store: PlannerStore { PlannerStore.shared }

    private var city: String { profile.profile?.city ?? "" }
    private var genres: [String] { profile.profile?.genres ?? [] }

    /// Only a question that was spoken is answered out loud.
    private func send(_ text: String, spoken: Bool = false) {
        voice.hush()
        voice.clearError()
        let sent = store.send(text, city: city, genres: genres) { reply in
            if spoken && store.isOpen { voice.speak(reply) }
        }
        if sent { draft = "" }
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    CircleIconButton("xmark", label: "Close Rave Bunny", action: onClose)
                }
                .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.s)
                if store.lines.isEmpty {
                    welcome
                } else {
                    PlannerChat(onSend: { send($0) }, onRoute: { path.append($0) })
                }
                if let e = voice.error {
                    Text(e).rvStyle(RvType.caption).foregroundStyle(Rv.textMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, RvSpace.gutter)
                }
                PlannerComposer(draft: $draft, voice: voice, busy: store.sending,
                                onTalk: {
                                    voice.listen { heard in
                                        // Keep the words if they could not be sent, so nothing said is lost.
                                        draft = heard
                                        send(heard, spoken: true)
                                    }
                                },
                                onSend: { send(draft) })
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Rv.background.ignoresSafeArea())
            .contentShape(Rectangle())
            .onTapGesture { voice.hush() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: PlannerRoute.self) { route in
                switch route {
                case .event(let e): EventDetailView(event: e)
                case .product(let p): ProductDetailView(product: p, related: store.shop.filter { $0.id != p.id })
                case .crews(let id): CrewsView(partyID: id)
                }
            }
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityLabel("Rave Bunny")
    }

    private var welcome: some View {
        let today = Calendar.current.startOfDay(for: .now)
        let next = vault.tickets.filter { $0.isActive && $0.event.date >= today }.min { $0.event.date < $1.event.date }?.event.name
        return ScrollView {
            VStack(spacing: RvSpace.m) {
                Spacer().frame(height: 168 + RvSpace.l)
                Text("Hi, I’m Rave Bunny").rvStyle(RvType.displayL).foregroundStyle(Rv.text)
                    .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                Text("I can plan your night. Ask for a party, an outfit or people to go with.").rvStyle(RvType.body).foregroundStyle(Rv.textMuted)
                    .multilineTextAlignment(.center)
                Spacer().frame(height: RvSpace.s)
                ForEach(PlannerStore.starters(tab, city: city, nextParty: next.map(Fmt.titleCase)), id: \.self) { s in
                    RvSelectChip(text: s, selected: false) { send(s) }
                }
            }
            .padding(.horizontal, RvSpace.gutter)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

// MARK: - Chat

private struct PlannerChat: View {
    let onSend: (String) -> Void
    let onRoute: (PlannerRoute) -> Void
    private var store: PlannerStore { PlannerStore.shared }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: RvSpace.l) {
                    ForEach(store.lines) { line in
                        if let reply = line.reply {
                            PlannerReplyView(reply: reply, latest: line.id == store.lines.last?.id, onSend: onSend, onRoute: onRoute)
                                .id(line.id)
                        } else {
                            HStack {
                                Spacer(minLength: 48)
                                Text(line.text).rvStyle(RvType.body).foregroundStyle(Rv.text)
                                    .padding(.horizontal, RvSpace.l).padding(.vertical, RvSpace.m)
                                    .background(RoundedRectangle(cornerRadius: RvRadius.card, style: .continuous).fill(Rv.surface2))
                            }
                            .id(line.id)
                        }
                    }
                    Group {
                        if store.sending {
                            Text("Looking at what's on…").rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                        } else if let error = store.error {
                            RvBanner(message: error, actionTitle: "Retry") { store.retry() }
                        }
                    }
                    .id("state")
                }
                .padding(.horizontal, RvSpace.gutter).padding(.vertical, RvSpace.m)
            }
            .padding(.top, 72 + RvSpace.s)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: store.lines.count, initial: true) { _, _ in
                // A new answer starts at its first line; anything else follows the end of the chat.
                withAnimation(.easeOut(duration: 0.3)) {
                    if let last = store.lines.last, last.reply != nil { proxy.scrollTo(last.id, anchor: .top) }
                    else { proxy.scrollTo("state", anchor: .bottom) }
                }
            }
        }
    }
}

private struct PlannerReplyView: View {
    let reply: PlannerReply
    let latest: Bool
    let onSend: (String) -> Void
    let onRoute: (PlannerRoute) -> Void
    private var store: PlannerStore { PlannerStore.shared }

    var body: some View {
        let parties = reply.partyIds.compactMap { id in UpcomingParties.shared.events.first { $0.id == id } }
        let products = reply.productIds.compactMap { id in store.shop.first { $0.id == id } }
        VStack(alignment: .leading, spacing: RvSpace.m) {
            Text(reply.reply).rvStyle(RvType.body).foregroundStyle(Rv.text).fixedSize(horizontal: false, vertical: true)
            ForEach(parties) { e in partyCard(e) }
            if !products.isEmpty {
                Text("What to wear").rvStyle(RvType.labelStrong).foregroundStyle(Rv.textMuted)
                ForEach(products) { p in
                    PlannerSuggestionRow(image: p.imageName, title: p.name, subtitle: Fmt.rupees(p.price)) { onRoute(.product(p)) }
                }
            }
            if !reply.crews.isEmpty {
                Text("Crews to join").rvStyle(RvType.labelStrong).foregroundStyle(Rv.textMuted)
                ForEach(reply.crews, id: \.id) { c in
                    let party = UpcomingParties.shared.events.first { $0.id == c.partyId }?.name
                    PlannerSuggestionRow(image: nil, title: c.name,
                                         subtitle: ([party, "\(c.members) of \(c.maxMembers) in"].compactMap { $0 }).joined(separator: " · ")) {
                        onRoute(.crews(c.partyId))
                    }
                }
            }
            if latest && !reply.suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: RvSpace.s) {
                        ForEach(reply.suggestions, id: \.self) { s in RvSelectChip(text: s, selected: false) { onSend(s) } }
                    }
                }
                .scrollClipDisabled()
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func partyCard(_ e: Event) -> some View {
        let shape = RoundedRectangle(cornerRadius: RvRadius.card, style: .continuous)
        var place = [e.venue]
        if !place.contains(e.city) { place.append(e.city) }
        return VStack(alignment: .leading, spacing: RvSpace.s) {
            PlannerSuggestionRow(image: e.imageName, title: Fmt.titleCase(e.name),
                                 subtitle: "\(Fmt.partyDate(e.date)) · \(place.joined(separator: ", "))") { onRoute(.event(e)) }
            HStack(spacing: RvSpace.s) {
                RvButton("See passes", variant: .secondary, size: .small) { onRoute(.event(e)) }.fixedSize()
                RvButton("Crews", variant: .ghost, size: .small) { onRoute(.crews(e.id)) }.fixedSize()
            }
        }
        .padding(RvSpace.m)
        .overlay(shape.strokeBorder(Rv.hairline12, lineWidth: 1))
    }
}

private struct PlannerSuggestionRow: View {
    let image: String?
    let title: String
    let subtitle: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: RvSpace.m) {
                ZStack {
                    RoundedRectangle(cornerRadius: RvRadius.thumb).fill(Rv.surface2)
                    if let image {
                        PartyPoster(imageName: image)
                    } else {
                        Image(systemName: "person.3").font(.system(size: 20)).foregroundStyle(Rv.textMuted)
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: RvRadius.thumb))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).rvStyle(RvType.bodyStrong).foregroundStyle(Rv.text).lineLimit(1)
                    Text(subtitle).rvStyle(RvType.labelRegular).foregroundStyle(Rv.textMuted).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: RvSpace.touch)
            .contentShape(Rectangle())
        }
        .buttonStyle(RvPressStyle())
    }
}

// MARK: - Composer

private struct PlannerComposer: View {
    @Binding var draft: String
    let voice: PlannerVoice
    let busy: Bool
    let onTalk: () -> Void
    let onSend: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        let listening = voice.listening
        let canSend = !draft.trimmingCharacters(in: .whitespaces).isEmpty && !busy
        // One button: talk when the box is empty, send when it is not, stop while listening.
        let talk = draft.trimmingCharacters(in: .whitespaces).isEmpty
        let enabled = listening || !busy
        VStack(alignment: .leading, spacing: RvSpace.xs) {
            HStack(alignment: .bottom, spacing: RvSpace.s) {
                Group {
                    if listening {
                        Text(voice.heard.isEmpty ? "Listening…" : voice.heard).rvStyle(RvType.body)
                            .foregroundStyle(voice.heard.isEmpty ? Rv.textMuted : Rv.text).lineLimit(4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        TextField("", text: Binding(get: { draft }, set: { draft = String($0.prefix(plannerMessageMax)); voice.clearError() }),
                                  prompt: Text("Ask Rave Bunny").foregroundStyle(Rv.textDim), axis: .vertical)
                            .font(RvFontFace.body(17, .regular)).foregroundStyle(Rv.text).tint(Rv.text)
                            .lineLimit(1...4)
                            .submitLabel(.send)
                            .focused($focused)
                            .onSubmit { if canSend { onSend() } }
                            .accessibilityLabel("Message to Rave Bunny")
                    }
                }
                .padding(RvSpace.m)
                .frame(minHeight: RvSpace.touch)
                .background(RoundedRectangle(cornerRadius: RvRadius.control).fill(Rv.surface1))
                .overlay(RoundedRectangle(cornerRadius: RvRadius.control).strokeBorder(Rv.border, lineWidth: 1))

                Button {
                    if listening { voice.cancel() } else if talk { focused = false; onTalk() } else { onSend() }
                } label: {
                    Image(systemName: listening ? "stop.fill" : (talk ? "mic" : "paperplane.fill"))
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(enabled ? Rv.text : Rv.textDim)
                        .frame(width: RvSpace.touch, height: RvSpace.touch)
                        .background(Circle().fill(enabled ? Rv.buttonRed : Rv.surface2))
                }
                .buttonStyle(RvPressStyle(scale: 0.94))
                .disabled(!enabled)
                .accessibilityLabel(listening ? "Stop listening" : (talk ? "Speak to Rave Bunny" : "Send message"))
            }
            Text("Rave Bunny is an AI on your phone. It can get things wrong.").rvStyle(RvType.caption).foregroundStyle(Rv.textDim)
        }
        .padding(.horizontal, RvSpace.gutter).padding(.vertical, RvSpace.s)
    }
}
