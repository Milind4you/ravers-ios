import SwiftUI

/// Partner (direction 2b, one to one with Android PartnerViews.kt): logo header with the matches pill and
/// profile button, a Swipe / Community switch, then the swipe deck (or the Community hub).
struct PartnerView: View {
    var goToProfile: () -> Void = {}
    /// No internet, but this phone holds a pass: only Offline Groups opens (Android PartnerOfflineView).
    var offlineOnly = false
    @Environment(SquadStore.self) private var squads
    @Environment(MatchStore.self) private var store
    @Environment(ProfileViewModel.self) private var profile
    @Environment(NearbyPartnerService.self) private var nearby
    @Environment(VaultStore.self) private var vault
    @State private var openChat: RaverProfile?
    @State private var showSquads = false
    @State private var showMatches = false
    /// Your pick of Swipe (0) or Community (1); until you pick, it follows your passes.
    @SceneStorage("partner.section") private var pickedRaw = -1

    private static let sections = ["Swipe", "Community"]
    /// Community when you hold an active pass for a party that has not happened yet, otherwise Swipe.
    private var section: Binding<Int> {
        Binding(get: {
            if pickedRaw >= 0 { return pickedRaw }
            let today = Calendar.current.startOfDay(for: .now)
            return vault.tickets.contains { $0.isActive && $0.event.date >= today } ? 1 : 0
        }, set: { pickedRaw = $0 })
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TabHeader("Partner", logo: true) {
                    if !offlineOnly {
                        RvOutlinedPill(text: "\(store.matches.count)", symbol: "person.2.fill",
                                       accessibility: "View matches, \(store.matches.count)") { showMatches = true }
                    }
                    CircleIconButton("person", label: "Your profile", action: goToProfile)
                }
                if offlineOnly {
                    offline
                } else {
                    RvSegmented(options: Self.sections, selected: section)
                        .padding(.horizontal, RvSpace.gutter).padding(.bottom, RvSpace.s)
                    if section.wrappedValue == 0 { swipe } else { community }
                }
            }
            .frame(maxWidth: 520).frame(maxWidth: .infinity)
            .background(Rv.background.ignoresSafeArea())
            .foregroundStyle(Rv.text)
            .toolbar(.hidden, for: .navigationBar)
            .tabBarRoot()
            .navigationDestination(item: $openChat) { ChatView(raver: $0) }
            .navigationDestination(isPresented: $showSquads) { SquadsHomeView() }
            .navigationDestination(isPresented: $showMatches) { MatchesInboxView() }
            .fullScreenCover(item: Binding(get: { store.lastMatch }, set: { store.lastMatch = $0 })) { matched in
                MatchMomentView(raver: matched, me: profile.profile, unlock: store.chatUnlockDate(for: matched),
                                onMessage: { store.lastMatch = nil; openChat = matched },
                                onDismiss: { store.lastMatch = nil })
            }
            .onChange(of: profile.profile, initial: true) { _, me in if !offlineOnly { nearby.updateCard(from: me) } }
            .task(id: offlineOnly) {
                guard !offlineOnly else { return }
                nearby.updateCard(from: profile.profile)
                // Silent background refresh: no spinner, swipes stay enabled.
                while !Task.isCancelled {
                    await store.load()
                    do { try await Task.sleep(for: .seconds(8)) } catch { break }
                }
            }
        }
    }

    // MARK: - No internet

    private var offline: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: RvSpace.l) {
                VStack(alignment: .leading, spacing: RvSpace.m) {
                    Text("No Connection Right Now").rvStyle(RvType.displayM).foregroundStyle(Rv.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("Your groups still open with no signal. The rest of Partner comes back when you're online.")
                        .rvStyle(RvType.body).foregroundStyle(Rv.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SquadsEntryCard { showSquads = true }
                RvButton("Try again", variant: .secondary, loading: vault.isLoading) { Task { await vault.load() } }
            }
            .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.s).padding(.bottom, RvSpace.xxl)
        }
        // One try is not enough: a request from before the signal came back can still be waiting, and load() skips then.
        .task(id: squads.isOnline) {
            while squads.isOnline && !Task.isCancelled {
                await vault.load()
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
            }
        }
    }

    // MARK: - Swipe

    private var swipe: some View {
        GeometryReader { geo in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: RvSpace.s) { notes }
                        .padding(.horizontal, RvSpace.gutter)
                    deck(height: min(max(geo.size.height - RvSpace.m * 2, 440), 620))
                        .padding(.horizontal, RvSpace.gutter).padding(.vertical, RvSpace.m)
                    HStack(spacing: RvSpace.s) {
                        Image(systemName: "lock").font(.system(size: 14)).foregroundStyle(Rv.textDim)
                        Text("Chat opens only when you both swipe right.").rvStyle(RvType.caption).foregroundStyle(Rv.textMuted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, RvSpace.s).padding(.bottom, RvSpace.l)
                    .accessibilityElement(children: .combine)
                    // The same card as on Android.
                    NearbyPartnerSection(onChat: { openChat = $0 })
                        .padding(.horizontal, RvSpace.gutter).padding(.bottom, RvSpace.xl)
                }
            }
            .refreshable { await store.load(); await store.syncNearby() }
        }
    }

    @ViewBuilder private var notes: some View {
        if !profile.isLoading && (profile.ghostMode || profile.profile?.displayName.isEmpty != false) {
            ProfileNudge(message: profile.ghostMode
                            ? "Ghost mode is on, so other ravers can't find you. Turn it off in your profile."
                            : "Complete your profile so other members can swipe on you.",
                         symbol: profile.ghostMode ? "eye.slash" : "person",
                         actionTitle: "Open profile", onAction: goToProfile)
        }
        if let error = store.errorMessage {
            RvBanner(message: error, actionTitle: "Retry") { Task { await store.load() } }
        }
        if store.lastMatch == nil, let notice = store.notice {
            Text(notice).rvStyle(RvType.labelRegular).foregroundStyle(Rv.textMuted)
        }
        if store.showingSamples {
            HStack(alignment: .top, spacing: RvSpace.s) {
                Image(systemName: "info.circle").font(.system(size: 15)).foregroundStyle(Rv.textMuted).padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sample profiles").rvStyle(RvType.labelStrong).foregroundStyle(Rv.text)
                    Text("Try swiping with sample ravers. Real profiles appear here when other members are discoverable.")
                        .rvStyle(RvType.labelRegular).foregroundStyle(Rv.textMuted)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private func deck(height: CGFloat) -> some View {
        if let raver = store.topCandidate {
            SwipeRaverCard(raver: raver, next: store.candidates.dropFirst().first, isBusy: store.isBusy, height: height,
                           onPass: { Task { await store.pass(raver) } },
                           onLike: { Task { await store.like(raver) } })
                .id(raver.id)
        } else if !store.isLoading || !store.candidates.isEmpty {
            AllCaughtUp(scanning: store.isLoading,
                        onScan: { Task { await store.load() } },
                        onViewMatches: { showMatches = true })
        } else {
            RoundedRectangle(cornerRadius: RvRadius.card).fill(Rv.surface).frame(height: height)
                .accessibilityLabel("Loading profiles")
        }
    }

    // MARK: - Community

    private var community: some View {
        CommunityHubView(onOfflineGroups: { showSquads = true }, embedded: true)
    }
}

/// Profile nudge row: icon, message, trailing action with a chevron. Outlined 2b card, 64+ tall.
private struct ProfileNudge: View {
    let message: String
    let symbol: String
    let actionTitle: String
    let onAction: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RvRadius.card, style: .continuous)
        Button(action: onAction) {
            HStack(spacing: RvSpace.m) {
                Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(Rv.textMuted)
                Text(message).rvStyle(RvType.labelRegular).foregroundStyle(Rv.text)
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: RvSpace.xs) {
                    Text(actionTitle).rvStyle(RvType.labelStrong).foregroundStyle(Rv.text)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Rv.textMuted)
                }
            }
            .padding(.horizontal, RvSpace.cardInner).padding(.vertical, RvSpace.m)
            .frame(minHeight: 64)
            .background(shape.fill(Rv.background))
            .overlay(shape.strokeBorder(Rv.hairline12, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(RvPressStyle(scale: 0.985))
    }
}

/// Nobody left to swipe: centred title, a line and the two ways on.
private struct AllCaughtUp: View {
    let scanning: Bool
    let onScan: () -> Void
    let onViewMatches: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text("You're All Caught Up").rvStyle(RvType.displayM).foregroundStyle(Rv.text)
                .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            Text("Scan again for ravers who just joined, or explore your matches.")
                .rvStyle(RvType.labelRegular).foregroundStyle(Rv.textMuted).multilineTextAlignment(.center)
                .frame(maxWidth: 300)
                .padding(.top, RvSpace.m).padding(.bottom, RvSpace.xl)
            RvButton("Scan for nearby ravers", loading: scanning, loadingTitle: "Scanning…") { if !scanning { onScan() } }
            RvButton("View matches", variant: .ghost, action: onViewMatches).padding(.top, RvSpace.s)
        }
        .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.xxl).padding(.bottom, RvSpace.l)
        .overlay(RoundedRectangle(cornerRadius: RvRadius.card).strokeBorder(Rv.hairline12, lineWidth: 1))
    }
}

// MARK: - Light streak

/// A curved red light streak: a bright core with soft glow passes, from → bend → to (fractions of the box).
struct LightStreak: View {
    let from: UnitPoint
    let bend: UnitPoint
    let to: UnitPoint
    var strength: Double = 1

    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            p.move(to: CGPoint(x: size.width * from.x, y: size.height * from.y))
            p.addQuadCurve(to: CGPoint(x: size.width * to.x, y: size.height * to.y),
                           control: CGPoint(x: size.width * bend.x, y: size.height * bend.y))
            let shading = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [.clear, Color.rvRed.opacity(0.9 * strength),
                                  Color(red: 1, green: 0.42, blue: 0.47).opacity(strength),
                                  Color.rvRed.opacity(0.6 * strength), .clear]),
                startPoint: CGPoint(x: size.width * from.x, y: size.height * from.y),
                endPoint: CGPoint(x: size.width * to.x, y: size.height * to.y))
            for (w, a) in [(28.0, 0.06), (14.0, 0.12), (6.0, 0.25)] {
                var layer = ctx
                layer.opacity = a
                layer.stroke(p, with: shading, lineWidth: w)
            }
            ctx.stroke(p, with: shading, lineWidth: 1.6)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Card

/// The swipe deck: two outlined card edges under the stack, the next raver peeking, the top card you drag,
/// LIKE / PASS stamps, then the pass and like buttons.
private struct SwipeRaverCard: View {
    let raver: RaverProfile
    var next: RaverProfile?
    let isBusy: Bool
    var height: CGFloat = 560
    let onPass: () -> Void
    let onLike: () -> Void
    @State private var dragX: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let threshold: CGFloat = 96

    var body: some View {
        let progress = min(abs(dragX) / threshold, 1)
        VStack(spacing: RvSpace.l) {
            ZStack {
                edge.padding(.horizontal, RvSpace.xl).offset(y: RvSpace.l)
                edge.padding(.horizontal, RvSpace.m).offset(y: RvSpace.s)
                if let next {
                    RaverCardFace(raver: next)
                        .scaleEffect(0.95 + 0.05 * progress)
                        .offset(y: (1 - progress) * 14)
                        .opacity(progress)
                        .accessibilityHidden(true)
                }
                RaverCardFace(raver: raver)
                    .overlay(alignment: .topLeading) { stamp("Like", color: Rv.text, angle: -12).opacity(Double(max(dragX, 0) / threshold)) }
                    .overlay(alignment: .topTrailing) { stamp("Pass", color: Rv.textMuted, angle: 12).opacity(Double(max(-dragX, 0) / threshold)) }
                    .offset(x: reduceMotion ? 0 : dragX)
                    .rotationEffect(.degrees(reduceMotion ? 0 : Double(dragX / 24)))
                    .gesture(DragGesture(minimumDistance: 20)
                        .onChanged { value in
                            if !isBusy, abs(value.translation.width) > abs(value.translation.height) { dragX = value.translation.width }
                        }
                        .onEnded { value in
                            guard !isBusy, abs(value.translation.width) > abs(value.translation.height) else {
                                withAnimation(.easeOut(duration: 0.2)) { dragX = 0 }
                                return
                            }
                            if value.translation.width > threshold { fling(liked: true) }
                            else if value.translation.width < -threshold { fling(liked: false) }
                            else { withAnimation(.spring(response: 0.3, dampingFraction: 1)) { dragX = 0 } }
                        })
                    .accessibilityAction(named: "Like") { onLike() }
                    .accessibilityAction(named: "Pass") { onPass() }
            }
            .frame(height: height - 72 - RvSpace.l - RvSpace.m)

            HStack(spacing: RvSpace.xxl) {
                DeckButton(symbol: "xmark", label: "Pass on \(raver.name)", size: 64, primary: false, enabled: !isBusy) { fling(liked: false) }
                DeckButton(symbol: "heart.fill", label: "Like \(raver.name)", size: 72, primary: true, enabled: !isBusy) { fling(liked: true) }
            }
            .padding(.top, RvSpace.m)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: abs(dragX) > threshold)
    }

    private func fling(liked: Bool) {
        guard !isBusy else { return }
        if reduceMotion { liked ? onLike() : onPass(); return }
        withAnimation(.easeIn(duration: 0.22)) { dragX = (liked ? 1 : -1) * 600 } completion: {
            liked ? onLike() : onPass()
        }
    }

    private var edge: some View {
        RoundedRectangle(cornerRadius: RvRadius.card).fill(Rv.background)
            .overlay(RoundedRectangle(cornerRadius: RvRadius.card).strokeBorder(Rv.hairline12, lineWidth: 1))
    }

    private func stamp(_ text: String, color: Color, angle: Double) -> some View {
        Text(text).rvStyle(RvType.displayM).foregroundStyle(color)
            .padding(.horizontal, RvSpace.m).padding(.vertical, RvSpace.xs)
            .background(RoundedRectangle(cornerRadius: RvRadius.thumb).fill(Rv.background.opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: RvRadius.thumb).strokeBorder(color, lineWidth: 2))
            .rotationEffect(.degrees(angle))
            .padding(RvSpace.xl)
            .accessibilityHidden(true)
    }
}

/// Pass is Surface 2 with a bone glyph; like is the screen's one red element with an ink glyph.
private struct DeckButton: View {
    let symbol: String
    let label: String
    let size: CGFloat
    let primary: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 26, weight: .semibold))
                .foregroundStyle(primary ? Rv.onRed : Rv.text)
                .frame(width: size, height: size)
                .background(Circle().fill(primary ? Rv.buttonRed : Rv.surface))
                .overlay(Circle().strokeBorder(primary ? .clear : Rv.hairline12, lineWidth: 1))
        }
        .buttonStyle(RvPressStyle(scale: 0.94))
        .opacity(enabled ? 1 : 0.4)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

/// The profile card face: photo (or initials on Surface 2), a dark fade, distance and sample tags on top,
/// then name, genres, anthem or city, artists and bio.
private struct RaverCardFace: View {
    let raver: RaverProfile

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RvRadius.card, style: .continuous)
        ZStack(alignment: .bottomLeading) {
            Color.clear.overlay { portrait }.clipped()
            LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: Rv.background.opacity(0.55), location: 0.65),
                                   .init(color: Rv.background.opacity(0.85), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: RvSpace.s) {
                    if raver.distanceKm > 0 { PhotoTag(text: String(format: "%.1f km away", raver.distanceKm), symbol: "mappin") }
                    if raver.isDemo { PhotoTag(text: "Sample") }
                }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: RvSpace.m) {
                    Text(raver.name + (raver.age > 0 ? ", \(raver.age)" : ""))
                        .rvStyle(RvType.displayM).foregroundStyle(Rv.text).lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    if !raver.genres.isEmpty {
                        HStack(spacing: RvSpace.s) { ForEach(raver.genres.prefix(2), id: \.self) { RvSmallChip(text: $0) } }
                    }
                    VStack(alignment: .leading, spacing: RvSpace.xs) {
                        if !raver.anthem.isEmpty {
                            Label { Text(raver.anthem).rvStyle(RvType.body).lineLimit(1) } icon: {
                                Image(systemName: "waveform").font(.system(size: 14))
                            }
                            .foregroundStyle(Rv.text)
                        } else if let city = raver.city, !city.isEmpty {
                            Label { Text(city).rvStyle(RvType.label) } icon: { Image(systemName: "mappin.and.ellipse").font(.system(size: 14)) }
                                .foregroundStyle(Rv.textMuted)
                        }
                        if !raver.artists.isEmpty {
                            Text(raver.artists.joined(separator: "  ·  ")).rvStyle(RvType.label).foregroundStyle(Rv.textMuted).lineLimit(1)
                        }
                    }
                    if !raver.bio.isEmpty {
                        Text(raver.bio).rvStyle(RvType.body).foregroundStyle(Rv.text).lineLimit(3)
                    }
                }
            }
            .padding(RvSpace.l)
        }
        .background(Rv.surface)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Rv.hairline12, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    /// A real photo when there is one; otherwise Surface 2 with the raver's initials.
    @ViewBuilder private var portrait: some View {
        if raver.imageName.hasPrefix("https") || (!raver.imageName.isEmpty && UIImage(named: raver.imageName) != nil) {
            RaverPortrait(raver: raver)
        } else {
            let words = raver.name.split(separator: " ")
            let initials = (words.count >= 2 ? "\(words[0].prefix(1))\(words[1].prefix(1))" : String(raver.name.prefix(2))).uppercased()
            Text(initials).font(RvFontFace.display(96, weight: 800, width: 75)).foregroundStyle(Rv.textDim)
                .frame(maxWidth: .infinity, maxHeight: .infinity).offset(y: -60)
                .background(Rv.surface)
                .accessibilityHidden(true)
        }
    }
}

/// Small pill over the photo (distance, sample): black 60%, Caption, sentence case.
private struct PhotoTag: View {
    let text: String
    var symbol: String? = nil
    var body: some View {
        HStack(spacing: RvSpace.xs) {
            if let symbol { Image(systemName: symbol).font(.system(size: 12)) }
            Text(text).rvStyle(RvType.caption).lineLimit(1)
        }
        .foregroundStyle(Rv.text)
        .padding(.horizontal, RvSpace.m).frame(height: 28)
        .background(Capsule().fill(Rv.background.opacity(0.6)))
    }
}

#Preview { PartnerView().environment(MatchStore()).environment(ProfileViewModel()) }
