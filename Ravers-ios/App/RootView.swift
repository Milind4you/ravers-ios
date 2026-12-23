

import SwiftUI

struct RootView: View {
    @State private var auth = AuthViewModel()
    @State private var showJailbreakWarning = false
    /// First launch shows the two welcome pages before sign-up; once seen (or skipped) never again.
    @AppStorage("onboarding.seen") private var onboardingSeen = false
    @State private var guest = GuestGate()

    var body: some View {
        Group {
            switch auth.step {
            case .launching:
                LoadingScreen()

            case .email, .code:
                if onboardingSeen {
                    // Signed out: the same tabs as a guest; the sign-in screen comes up when needed.
                    AuthenticatedAppView(userID: guestUserID, guest: guest)
                        .id(guestUserID)
                        .fullScreenCover(isPresented: Binding(get: { guest.asked && auth.step != .signedIn },
                                                              set: { if !$0 { guest.dismiss() } })) {
                            EmailLoginView()
                                .environment(auth)
                                .overlay(alignment: .topTrailing) {
                                    Button { guest.dismiss() } label: {
                                        Image(systemName: "xmark").font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(Rv.bone)
                                            .frame(width: 44, height: 44)
                                            .overlay(Circle().strokeBorder(Rv.hairline14, lineWidth: 1))
                                    }
                                    .accessibilityLabel("Close")
                                    .padding(RvSpace.gutter)
                                }
                        }
                        .task { if auth.errorMessage != nil { guest.ask() } }
                        .transition(.opacity)
                } else {
                    OnboardingView {
                        withAnimation(.easeInOut(duration: 0.35)) { onboardingSeen = true }
                    }
                    .transition(.opacity)
                }

            case .signedIn:
                if let userID = auth.userID {
                    AuthenticatedAppView(userID: userID)
                        .id(userID)
                }
            }
        }
        .overlay { IntroVideoGate() }
        .environment(auth)
        .onOpenURL { DeepLinks.shared.open($0) }
        .task { await auth.start() }
        .task {
            #if !DEBUG
            if JailbreakDetector.isJailbroken { showJailbreakWarning = true }
            #endif
        }
        .alert("You're signed in", isPresented: $auth.showLoginSuccess) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Your email is verified and your profile has been saved.")
        }
        .alert("Security Warning", isPresented: $showJailbreakWarning) {
            Button("Continue Anyway", role: .cancel) { }
        } message: {
            Text("This device appears to be jailbroken. Keychain and payment security may be weaker than expected. Proceed with caution.")
        }
    }
}

private struct AuthenticatedAppView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var links = DeepLinks.shared
    @State private var vault: VaultStore

    @State private var wishlist = WishlistStore()
    @State private var matches: MatchStore
    @State private var nearby: NearbyPartnerService
    @State private var squads: SquadStore
    @State private var payments: PaymentMethodStore
    @State private var profile = ProfileViewModel()
    @State private var organizer = OrganizerStore()
    @State private var wallet: WalletStore
    @State private var ageGate: AgeGateStore
    @State private var tour: Walkthrough
    @Environment(AuthViewModel.self) private var auth

    private let guest: GuestGate?

    init(userID: UUID, guest: GuestGate? = nil) {
        self.guest = guest
        _ageGate = State(initialValue: AgeGateStore(userID: userID))
        _tour = State(initialValue: Walkthrough(userID: userID))
        _wallet = State(initialValue: WalletStore(userID: userID))
        PartyBookmarks.shared.use(userID: userID)
        if guest == nil { PendingPayments.shared.use(userID: userID) }
        _vault = State(initialValue: VaultStore(userID: userID))
        _matches = State(initialValue: MatchStore(userID: userID))
        let nearby = NearbyPartnerService(userID: userID)
        _nearby = State(initialValue: nearby)
        // Offline Groups prove the same identity as Nearby Partner (one key per account on this phone).
        _squads = State(initialValue: guest == nil ? SquadStore.live(userID: userID) { nearby.signer }
                                                    : SquadStore(userID: userID, identity: nearby.signer))
        _payments = State(initialValue: PaymentMethodStore(userID: userID))
    }

    var body: some View {
        // 18+ gate before anything else (the server also enforces it for Partner). Guests skip it:
        // they can only look around Party and Shop.
        if guest == nil && ageGate.state != .adult {
            AgeGateView(store: ageGate, onSignOut: { Task { await auth.signOut() } })
                .task { guard guest == nil else { return }; await ageGate.refresh() }
        } else {
            app.task { guard guest == nil else { return }; await ageGate.refresh() }
        }
    }

    private var app: some View {
        MainTabView()
            .environment(\.guestGate, guest)
            .environment(vault)
            .environment(wishlist)
            .environment(matches)
            .environment(nearby)
            .environment(squads)
            .environment(profile)
            .environment(payments)
            .environment(organizer)
            .environment(wallet)
            .environment(tour)
            .task { guard guest == nil else { return }; await wallet.refresh() }
            .task { guard guest == nil else { return }; await organizer.refreshRole() }
            .task { guard guest == nil else { return }; await profile.load() }
            .task { guard guest == nil else { return }; await vault.load(); await recheckPayments() }
            .task { guard guest == nil else { return }; matches.attach(nearby); if let mesh = squads.offline?.mesh { nearby.attach(mesh) }; await matches.load(); await matches.syncNearby() }
            .task { if guest == nil { auth.beforeSignOut = { [squads, nearby] in nearby.stop(); await squads.signOut() } } }
            .task { guard guest == nil else { return }; squads.setActive(scenePhase == .active); await squads.run() }
            .onChange(of: scenePhase) { _, phase in
                guard guest == nil else { return }
                nearby.setActive(phase == .active)
                squads.setActive(phase == .active)
                if phase == .active {
                    Task { await vault.load(); await recheckPayments() }
                    Task { _ = try? await PartyRepository.fetch() }
                    Task { await matches.load(); await matches.syncNearby() }
                    Task { await wallet.refresh() }
                }
            }
            // raverse://payment-return?order_id=<uuid>: Cashfree redirect after checkout
            .onChange(of: links.paymentReturns) { _, _ in
                guard guest == nil else { return }
                Task { await wallet.refresh(); await recheckPayments() }
            }
            // raverse://group/<code>: the join screen, once signed in
            .onChange(of: links.invite, initial: true) { _, invite in
                if invite != nil { guest?.ask() }
            }
            .fullScreenCover(item: Binding(get: { guest == nil && links.invite == nil ? links.offlineGroup : nil },
                                           set: { links.offlineGroup = $0 })) { group in
                NavigationStack { SquadChatView(groupID: group.id) }.environment(squads)
            }
            .fullScreenCover(item: Binding(get: { guest == nil ? links.invite : nil }, set: { links.invite = $0 })) { invite in
                JoinInviteView(code: invite.code).environment(squads)
            }
    }

    /// Asks the server about payments whose result this phone never saw, and reloads if one was settled.
    private func recheckPayments() async {
        guard await GatewayCheckout.confirmPending() else { return }
        await vault.load()
        await wallet.refresh()
    }
}

#Preview {
    RootView()
}
