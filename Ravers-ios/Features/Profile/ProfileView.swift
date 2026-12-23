import SwiftUI
import CoreImage.CIFilterBuiltins

/// The screens the Profile tab can push.
enum ProfileRoute: Hashable {
    case editProfile, hostRave, djApply, helpSupport, accountSettings, organizer, wallet, till, findParty
    /// Super admins: the Host a Party review queue and every organizer with their takings.
    case partyRequests, organizers
    /// Everyone: tell the team something. Super admins: what people said.
    case feedback, feedbackInbox
}

/// Profile tab, matching Android features/profile/ProfileView.kt.
struct ProfileView: View {
    @Environment(\.jumpToTab) private var jumpToTab
    @Environment(VaultStore.self) private var vault
    @Environment(ProfileViewModel.self) private var model
    @Environment(AuthViewModel.self) private var auth
    @Environment(OrganizerStore.self) private var organizer
    @Environment(WalletStore.self) private var wallet
    @Environment(Walkthrough.self) private var tour: Walkthrough?
    @Environment(\.showVaultPasses) private var showVaultPasses
    @State private var path: [ProfileRoute] = []
    @State private var openTicket: Ticket?
    @State private var confirmSignOut = false
    /// Super admins: Host a Party requests waiting for review (nil until loaded).
    @State private var pendingRequests: Int?
    @State private var feedbackInbox = FeedbackInboxStore()
    private let dj = DjApplicationService.shared

    private var upcoming: [Ticket] {
        let now = Date()
        return vault.tickets.filter { $0.isActive && $0.event.date > now }.sorted { $0.event.date < $1.event.date }
    }
    private var parties: Int { Set(vault.tickets.filter(\.grantsEventChat).map(\.event.id)).count }
    private var crew: Int { model.profile?.crewCount ?? 0 }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    TabHeader("Profile") {
                        CircleIconButton("gearshape", label: "Accounts and settings") { path.append(.accountSettings) }
                            .offset(x: RvSpace.xs)
                    }
                    identitySection
                    makeTheNight
                    upcomingSection
                    toolsSection
                    VStack(alignment: .leading, spacing: 0) {
                        SectionHeader("Settings")
                        ProfileSettingsCard(model: model)
                    }
                    .padding(.horizontal, RvSpace.gutter)
                    .padding(.top, RvSpace.xl)
                    menuCard.padding(.top, RvSpace.m)
                }
                .frame(maxWidth: 560)
                .padding(.bottom, RvSpace.xxxl)
                .frame(maxWidth: .infinity)
            }
            // Like Android's statusBarsPadding: scrolled content stops below the status bar.
            .clipped()
            // The app tour: Send feedback is at the bottom, so the page goes there.
            .task(id: tour?.step?.spot == .feedback) {
                guard tour?.step?.spot == .feedback else { return }
                // Next opens this section and asks for the row at once, before the page has its size.
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.9)) { proxy.scrollTo("feedback", anchor: .center) }
            }
            }
            .background(Rv.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .tabBarRoot()
            .navigationDestination(for: ProfileRoute.self) { route in
                switch route {
                case .editProfile: EditProfileView(model: model)
                case .hostRave: HostPartyView()
                case .djApply: DjApplyView(model: model)
                case .helpSupport: HelpSupportView()
                case .accountSettings: AccountSettingsView(onEditProfile: { path.append(.editProfile) })
                case .organizer: OrganizerView()
                case .wallet: WalletView()
                case .till: TillView().hidesLivePayBar()
                case .findParty: PartyView()
                case .partyRequests: HostPartyRequestsView()
                case .organizers: OrganizersView()
                case .feedback: SendFeedbackView()
                case .feedbackInbox: FeedbackInboxView(store: feedbackInbox)
                }
            }
            .sheet(item: $openTicket) { ticket in
                ProfileTicketQRSheet(ticket: ticket).presentationDetents([.medium, .large])
            }
        }
        .task { await model.load(forceRefresh: true) }
        .task { _ = try? await dj.mine() }
        .task(id: organizer.role) { await loadPendingRequests() }
        .onChange(of: tour?.page) { _, page in
            if page == .feedback { if path != [.feedback] { path = [.feedback] } } else if tour?.active == true { path = [] }
        }
        .onChange(of: path) { _, now in if now.isEmpty { Task { await loadPendingRequests() } } }
        .refreshable {
            await wallet.refresh(); await organizer.refreshRole(); await model.load(forceRefresh: true)
            await loadPendingRequests()
        }
        .onChange(of: model.settings) { _, _ in model.scheduleSettingsSave() }
        .alert("Sign out?", isPresented: $confirmSignOut) {
            Button("Cancel", role: .cancel) {}
            Button("Sign out", role: .destructive) { dj.reset(); Task { await auth.signOut() } }
        } message: {
            Text("You'll need a new code from your email to sign back in. Your passes and profile stay saved to your account.")
        }
        .profileAlert("Settings not saved", message: Binding(get: { model.errorMessage }, set: { model.errorMessage = $0 }))
    }

    // MARK: - Identity

    @ViewBuilder
    private var identitySection: some View {
        if let profile = model.profile {
            if let error = model.loadError {
                RvBanner(message: "Couldn't refresh your profile. Showing what was last synced.", actionTitle: "Retry",
                         onAction: { Task { await model.load(forceRefresh: true) } })
                    .padding(.horizontal, RvSpace.gutter).padding(.vertical, RvSpace.s)
                    .accessibilityHint(error)
            }
            identityHeader(profile)
            // With passes already booked, "No parties yet" would contradict Upcoming below.
            if parties == 0 && vault.count == 0 && crew == 0 && upcoming.isEmpty { noPartiesLine }
            let email = profile.email.trimmingCharacters(in: .whitespacesAndNewlines)
            let phone = profile.phone.trimmingCharacters(in: .whitespacesAndNewlines)
            if email.isEmpty || phone.isEmpty { contactPrompt(email: email, phone: phone) }
        } else if let error = model.loadError, !model.isLoading {
            RvErrorState(message: error, onRetry: { Task { await model.load(forceRefresh: true) } })
        } else {
            headerSkeleton
        }
    }

    /// The membership card leads the tab (the one filled card here): wordmark, @handle, avatar, name as typed,
    /// city · member since, genres. Then the stats row and the Edit profile pill.
    private func identityHeader(_ profile: UserProfile) -> some View {
        let name = profile.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let handle = profile.handle.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        let hasName = !name.isEmpty
        let since = profile.memberSince.trimmingCharacters(in: .whitespaces)
        let subtitle = [
            profile.city.trimmingCharacters(in: .whitespaces).isEmpty ? nil : profile.city.trimmingCharacters(in: .whitespaces),
            since.isEmpty ? nil : (since == "New member" ? "new member" : "member since \(since)"),
        ].compactMap { $0 }.joined(separator: " · ")
        let card = RoundedRectangle(cornerRadius: RvRadius.card, style: .continuous)
        return VStack(alignment: .leading, spacing: RvSpace.m) {
            VStack(alignment: .leading, spacing: RvSpace.m) {
                HStack {
                    Text("RAVERS.IN").font(RvFontFace.display(15, weight: 800, width: 75)).foregroundStyle(Rv.text)
                        .accessibilityHidden(true)
                    Spacer()
                    if !handle.isEmpty { Text("@\(handle)").rvStyle(RvType.monoS).foregroundStyle(Rv.textMuted) }
                }
                HStack(spacing: 14) {
                    if profile.primaryPhoto != nil {
                        ProfileAvatar(name: name, photo: profile.primaryPhoto, size: 56)
                    } else {
                        RvMonogram(initials: profileMonogram(hasName ? name : handle).isEmpty ? "R" : profileMonogram(hasName ? name : handle), size: 56)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hasName ? name : "Raver").rvStyle(RvType.displayM).foregroundStyle(Rv.text).lineLimit(2)
                            .accessibilityAddTraits(.isHeader)
                        if !subtitle.isEmpty { Text(subtitle).rvStyle(RvType.label).foregroundStyle(Rv.textMuted) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !profile.genres.isEmpty {
                    ProfileFlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(Array(profile.genres.prefix(6)), id: \.self) { RvSmallChip(text: $0) }
                    }
                }
            }
            .padding(RvSpace.cardInner)
            .background(card.fill(Rv.surface1))
            .overlay(card.strokeBorder(Rv.hairline10, lineWidth: 1))

            if !(parties == 0 && vault.count == 0 && crew == 0) { statReadouts }
            if !hasName { TextAction("Add your name", color: Rv.text) { path.append(.editProfile) } }
            RvButton("Edit profile", variant: .outline, symbol: "pencil", size: .small) { path.append(.editProfile) }
                .fixedSize()
        }
        .padding(.horizontal, RvSpace.gutter).padding(.vertical, RvSpace.s)
    }

    private var headerSkeleton: some View {
        VStack(spacing: RvSpace.l) {
            HStack(spacing: RvSpace.l) {
                RvSkeleton(radius: 44).frame(width: 88, height: 88)
                VStack(alignment: .leading, spacing: RvSpace.s) {
                    RvSkeleton().frame(height: 26)
                    RvSkeleton().frame(width: 120, height: 14)
                    RvSkeleton().frame(width: 100, height: 14)
                }
            }
            RvSkeleton(radius: RvRadius.m).frame(height: 84)
        }
        .padding(.horizontal, RvSpace.gutter).padding(.vertical, RvSpace.l)
    }

    /// Shown instead of the stats row while every count is zero.
    private var noPartiesLine: some View {
        HStack(spacing: RvSpace.xs) {
            Text("No parties yet").rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
            Button { if let jumpToTab { jumpToTab(.party) } else { path.append(.findParty) } } label: {
                HStack(spacing: 4) {
                    Text("Find one").rvStyle(RvType.labelStrong)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(Rv.text)
                .frame(minHeight: RvSpace.touch).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Find a party")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, RvSpace.gutter)
    }

    /// Three equal cells on the page (no card): a big number over a small word, read as one item each.
    private var statReadouts: some View {
        HStack(spacing: RvSpace.s) {
            readout(parties, parties == 1 ? "party" : "parties")
            readout(vault.count, vault.count == 1 ? "item" : "items")
            readout(crew, "crew")
        }
        .padding(.vertical, RvSpace.s)
    }

    private func readout(_ value: Int, _ label: String) -> some View {
        VStack(spacing: RvSpace.xxs) {
            Text("\(value)").rvStyle(RvType.readoutL).monospacedDigit().foregroundStyle(Rv.text).lineLimit(1)
            Text(label).rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(label)")
    }

    /// Outlined card: eyebrow, the missing detail as a title, a muted reason and a chevron; opens Edit profile.
    private func contactPrompt(email: String, phone: String) -> some View {
        let missing = email.isEmpty && phone.isEmpty ? "Add your email and phone"
            : (email.isEmpty ? "Add your email address" : "Add your phone number")
        return RvCard(onClick: { path.append(.editProfile) }) {
            HStack(spacing: RvSpace.m) {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("Finish your profile")
                    Text(missing).rvStyle(RvType.title).foregroundStyle(Rv.text).padding(.top, RvSpace.m)
                    Text("We send pass confirmations and receipts here.").rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                        .padding(.top, RvSpace.xs)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold)).foregroundStyle(Rv.textDim)
            }
        }
        .accessibilityElement(children: .combine)
        .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.m)
    }

    // MARK: - Make the night

    /// What you can create on RAVERS.IN, under who you are and above Upcoming.
    private var makeTheNight: some View {
        let enabled = model.profile != nil
        let status = dj.current?.status
        return VStack(alignment: .leading, spacing: RvSpace.m) {
            SectionHeader("Make the night", subtitle: "Throw your own party or play at ours.")
            RvFeatureRow(
                symbol: "music.mic", title: "Host a rave",
                body: enabled ? "Send your party for review. RAVERS.IN sets it up, then you run it."
                    : "Available once your profile has loaded",
                onClick: enabled ? { path.append(.hostRave) } : nil
            )
            .opacity(enabled ? 1 : 0.5)
            RvFeatureRow(
                symbol: "headphones", title: status == nil ? "Apply as a DJ" : "Your DJ application",
                body: !enabled ? "Available once your profile has loaded"
                    : (status.map(djStatusLine) ?? "Send us a mix. Get showcased on RAVERS.IN and considered for sets at our parties."),
                tag: status.map { $0.prefix(1).uppercased() + $0.dropFirst() },
                onClick: enabled ? { path.append(.djApply) } : nil
            )
            .opacity(enabled ? 1 : 0.5)
        }
        .padding(.horizontal, RvSpace.gutter)
        .padding(.top, RvSpace.l)
    }

    // MARK: - Upcoming passes

    @ViewBuilder
    private var upcomingSection: some View {
        if !upcoming.isEmpty {
            SectionHeader("Upcoming", action: "All passes") { showVaultPasses?() }
                .padding(.horizontal, RvSpace.gutter)
                .padding(.top, RvSpace.xl)
            ForEach(upcoming) { ticket in
                upcomingRow(ticket).padding(.horizontal, RvSpace.gutter).padding(.bottom, RvSpace.m)
            }
        }
    }

    /// Outlined row: date block, name, "date · tier", venue, and a QR glyph. Opens the entry pass.
    private func upcomingRow(_ ticket: Ticket) -> some View {
        let shape = RoundedRectangle(cornerRadius: RvRadius.card, style: .continuous)
        return Button { openTicket = ticket } label: {
            HStack(spacing: RvSpace.m) {
                VStack(spacing: 0) {
                    Text(profileDatePattern(ticket.event.date, "d")).rvStyle(RvType.readoutM).foregroundStyle(Rv.text)
                    Text(profileDatePattern(ticket.event.date, "MMM")).rvStyle(RvType.caption).foregroundStyle(Rv.textMuted)
                }
                .frame(width: 56).padding(.vertical, RvSpace.s)
                .background(RoundedRectangle(cornerRadius: RvRadius.thumb).fill(Rv.surface))
                VStack(alignment: .leading, spacing: RvSpace.xxs) {
                    Text(Fmt.displayName(ticket.event.name)).rvStyle(RvType.bodyStrong).foregroundStyle(Rv.text).lineLimit(1)
                    Text("\(Fmt.partyDate(ticket.event.date)) · \(ticket.tier.name)\(ticket.quantity > 1 ? " · admits \(ticket.quantity)" : "")")
                        .rvStyle(RvType.label).foregroundStyle(Rv.textMuted).lineLimit(1)
                    Text(ticket.event.venue).rvStyle(RvType.caption).foregroundStyle(Rv.textDim).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "qrcode").font(.system(size: 22)).foregroundStyle(Rv.text).frame(width: RvSpace.touch, height: RvSpace.touch)
            }
            .padding(.horizontal, RvSpace.l).padding(.vertical, RvSpace.m)
            .background(shape.fill(Rv.background))
            .overlay(shape.strokeBorder(Rv.hairline12, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(RvPressStyle(scale: 0.98))
        .accessibilityHint("Show pass")
    }

    // MARK: - Tools (organizers, super admins, Rave Tokens)

    @ViewBuilder
    private var toolsSection: some View {
        let showWallet = wallet.isEnabled
        if organizer.role.isOrganizer || showWallet {
            VStack(spacing: RvSpace.m) {
                if organizer.role.isOrganizer {
                    RvFeatureRow(symbol: "person.text.rectangle", title: "Organizer tools",
                                 body: organizer.role == .superAdmin ? "Every party, its team and its payments"
                                     : "Take payments and see your team's totals") { path.append(.organizer) }
                }
                if organizer.role == .superAdmin {
                    RvFeatureRow(symbol: "tray.full", title: "Party requests",
                                 body: pendingRequests.map { $0 == 0 ? "Nothing waiting for review" : "\($0) waiting for review" }
                                     ?? "Approve or reject Host a Party requests") { path.append(.partyRequests) }
                    RvFeatureRow(symbol: "person.2", title: "Organizers",
                                 body: "Payment alerts, earnings, party passes and everyone who hosts") { path.append(.organizers) }
                    RvFeatureRow(symbol: "tray", title: "Feedback inbox",
                                 body: FeedbackInboxStore.rowLine(feedbackInbox.newCount)) { path.append(.feedbackInbox) }
                }
                if showWallet {
                    RvFeatureRow(symbol: "circle.hexagongrid", title: "Rave Tokens",
                                 body: "\(Fmt.number(wallet.balance)) tokens · Pay at the bar with your QR") { path.append(.wallet) }
                    if wallet.flags.staffCount > 0 {
                        RvFeatureRow(symbol: "creditcard.and.123", title: "Staff till", body: "Take Rave Tokens at your bar") { path.append(.till) }
                    }
                }
            }
            .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.xl)
        }
    }

    /// Super admins: how many Host a Party requests and new feedback messages wait, for their rows.
    private func loadPendingRequests() async {
        guard organizer.role == .superAdmin else { pendingRequests = nil; return }
        async let inbox: Void = feedbackInbox.refresh()
        if let n = try? await HostPartyService.list(status: .pending).count { pendingRequests = n }
        await inbox
    }

    // MARK: - Menu

    private var menuCard: some View {
        ProfileMenuCard {
            ProfileMenuRow(symbol: "questionmark.circle", title: "Help & support", subtitle: "FAQs and how to reach us") {
                path.append(.helpSupport)
            }
            ProfileMenuDivider()
            ProfileMenuRow(symbol: "sparkles", title: "App tour", subtitle: "Rave Bunny shows you around again") { tour?.start(again: true) }
            ProfileMenuDivider()
            ProfileMenuRow(symbol: "bubble.left.and.text.bubble.right", title: "Send feedback", subtitle: "Tell us what to fix or build") {
                path.append(.feedback)
                tour?.pressed(.feedback)
            }
            .tourSpot(.feedback).id("feedback")
            ProfileMenuDivider()
            ProfileMenuRow(symbol: "rectangle.portrait.and.arrow.right", title: auth.isLoading ? "Signing out…" : "Sign out",
                           trailing: nil, enabled: !auth.isLoading) { confirmSignOut = true }
        }
        .padding(.horizontal, RvSpace.gutter)
    }
}

/// "Pending" etc. for the DJ card and the application screen.
func djStatusLine(_ status: String) -> String {
    switch status {
    case "pending": "Application received. We'll review your mix and get back to you."
    case "reviewing": "We're listening to your mix now."
    case "approved": "You're in. We'll reach out about upcoming bookings."
    case "declined": "Not this time. Keep sharing your sound, and thanks for applying."
    default: "Application sent."
    }
}

// MARK: - Privacy & Notifications

private struct ProfileSettingsCard: View {
    @Bindable var model: ProfileViewModel
    @State private var privacyOpen = false
    @State private var notificationsOpen = false

    var body: some View {
        let ready = model.settingsReady
        ProfileMenuCard {
            ProfileDisclosure(symbol: "shield.lefthalf.filled", title: "Privacy", subtitle: "Ghost mode, visibility and attendance",
                              isOpen: $privacyOpen) {
                ProfileToggleRow(title: "Ghost mode", subtitle: "Hide your profile from Partner discovery", isOn: $model.ghostMode, enabled: ready)
                ProfileToggleRow(title: "Show my area", subtitle: "Partners see your neighbourhood, never your address",
                                 isOn: $model.showMyArea, enabled: ready)
                ProfileToggleRow(title: "Share attendance", subtitle: "Crew can see which parties you hold passes for",
                                 isOn: $model.shareAttendance, enabled: ready)
                if model.ghostMode {
                    HStack(spacing: RvSpace.s) {
                        Image(systemName: "info.circle").font(.system(size: 14)).foregroundStyle(Rv.textMuted)
                        Text("You are invisible on Partner right now").rvStyle(RvType.caption).foregroundStyle(Rv.textMuted)
                    }
                    .padding(.vertical, RvSpace.xs)
                }
            }
            ProfileMenuDivider(inset: false)
            ProfileDisclosure(symbol: "bell", title: "Notifications", subtitle: "Drops, party alerts and sync requests",
                              isOpen: $notificationsOpen) {
                ProfileToggleRow(title: "Drops", subtitle: "New hardware and apparel releases", isOn: $model.notifyDrops, enabled: ready)
                ProfileToggleRow(title: "Party alerts", subtitle: "New parties near you and lineup changes",
                                 isOn: $model.notifyPartyAlerts, enabled: ready)
                ProfileToggleRow(title: "Sync requests", subtitle: "When someone wants you in their crew",
                                 isOn: $model.notifySyncRequests, enabled: ready)
            }
            if !ready {
                Text("Settings unlock once your profile has loaded.").rvStyle(RvType.caption).foregroundStyle(Rv.textMuted)
                    .padding(.horizontal, RvSpace.l).padding(.bottom, RvSpace.m)
            }
        }
    }
}

// MARK: - Ticket QR sheet

/// The entry pass for an upcoming ticket: a scannable QR of the pass code, shown at the door.
private struct ProfileTicketQRSheet: View {
    let ticket: Ticket
    private var code: String { ticket.code ?? ticket.id }

    var body: some View {
        VStack(spacing: RvSpace.l) {
            VStack(spacing: RvSpace.xs) {
                Text(Fmt.displayName(ticket.event.name)).rvStyle(RvType.displayM).foregroundStyle(Rv.text)
                    .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                Text(Fmt.partyDate(ticket.event.date)).rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                Text(ticket.tier.name + (ticket.quantity > 1 ? " · admits \(ticket.quantity)" : ""))
                    .rvStyle(RvType.labelStrong).foregroundStyle(Rv.text)
            }
            qrImage.interpolation(.none).resizable().scaledToFit().frame(width: 220, height: 220)
                .padding(RvSpace.l)
                .background(RoundedRectangle(cornerRadius: RvRadius.m).fill(.white))
                .accessibilityLabel("Entry QR code for \(ticket.event.name)")
            Text(code).rvStyle(RvType.mono).tracking(2).foregroundStyle(Rv.text)
            Text("Show this at the door to be scanned.").rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, RvSpace.xl).padding(.top, RvSpace.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Rv.surface.ignoresSafeArea())
    }

    private var qrImage: Image {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(code.utf8)
        filter.correctionLevel = "M"
        if let output = filter.outputImage, let cg = CIContext().createCGImage(output, from: output.extent) {
            return Image(decorative: cg, scale: 1)
        }
        return Image(systemName: "qrcode")
    }
}
