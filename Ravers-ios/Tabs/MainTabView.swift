//
//  MainTabView.swift
//  Raverse-ios
//


import SwiftUI

private struct ShowVaultPassesKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

/// Switches the tab bar from inside a tab (Android's app navigator): the Vault on a given tab, or Party.
enum TabJump: Equatable { case vault(VaultView.VaultTab), party, home, partner }

private struct TabJumpKey: EnvironmentKey {
    static let defaultValue: ((TabJump) -> Void)? = nil
}

extension EnvironmentValues {
    var jumpToTab: ((TabJump) -> Void)? {
        get { self[TabJumpKey.self] }
        set { self[TabJumpKey.self] = newValue }
    }

    var showVaultPasses: (() -> Void)? {
        get { self[ShowVaultPassesKey.self] }
        set { self[ShowVaultPassesKey.self] = newValue }
    }
}

struct MainTabView: View {
    @Environment(VaultStore.self) private var vault
    @Environment(\.guestGate) private var guestGate
    @Environment(AuthViewModel.self) private var auth: AuthViewModel?
    @Environment(Walkthrough.self) private var tour: Walkthrough?
    @State private var links = DeepLinks.shared
   
    // Shop is the launch tab, as on Android.
    @State private var selection = Tab.start
    @State private var requestedVaultTab: VaultView.VaultTab?
    @State private var barVisibility = TabBarVisibility()
    /// The bar shows only on a tab's first screen, as on Android.
    private var atRoot: Bool { barVisibility.rootsOnScreen.contains(selection.rawValue) }
    private var barShown: Bool { atRoot }
    private var touring: Bool { tour?.active == true }
    /// The tour starts by itself once after the first sign-in, when nothing else is open.
    private var tourDue: Bool {
        guestGate == nil && tour?.due == true && atRoot && auth?.showLoginSuccess != true
            && links.invite == nil && links.offlineGroup == nil && !PlannerStore.shared.isOpen
    }
    private var plannerTab: PlannerTab? {
        switch selection {
        case .party: .party
        case .home: .shop
        case .vault: .vault
        default: nil
        }
    }

    private typealias Tab = AppTab

    private var barItems: [RvTabItem] {
        [
            .init(id: Tab.partner.rawValue, label: "Partner", symbol: "person.2", selectedSymbol: "person.2.fill"),
            .init(id: Tab.party.rawValue, label: "Party", symbol: "waveform", selectedSymbol: "waveform"),
            .init(id: Tab.home.rawValue, label: "Shop", symbol: "bag", selectedSymbol: "bag.fill"),
            .init(id: Tab.vault.rawValue, label: "Vault", symbol: "lock", selectedSymbol: "lock.fill", badge: vault.count),
            .init(id: Tab.profile.rawValue, label: "Profile", symbol: "person.crop.circle", selectedSymbol: "person.crop.circle.fill"),
        ]
    }

    /// Debug builds only: launch with -rvOpenTabs to look at every tab as a guest (simulator checks).
    #if DEBUG
    static let debugOpenTabs = ProcessInfo.processInfo.arguments.contains("-rvOpenTabs")
    #else
    static let debugOpenTabs = false
    #endif

    private var barSelection: Binding<Int> {
        Binding(get: { selection.rawValue }, set: { raw in
            let tab = Tab(rawValue: raw) ?? .start
            // Signed out: only Party and Shop open; the rest asks for a sign-in.
            if let guestGate, tab != .party && tab != .home, !Self.debugOpenTabs { guestGate.ask(); return }
            selection = tab
            tour?.pressed(.tab(tab))
        })
    }

    var body: some View {
        TabView(selection: $selection) {
            // Partner: open to everyone signed in, with or without internet.
            PartnerView(goToProfile: { selection = .profile })
            .livePayBarInset()
            .toolbar(.hidden, for: .tabBar)
            .safeAreaPadding(.bottom, barShown ? RvTabBar.inset : 0)
            .environment(\.tabBarTab, Tab.partner.rawValue)
            .id("partner\(tour?.runs ?? 0)")
            .tag(Tab.partner)

            NavigationStack {
                PartyView()
            }
            .livePayBarInset()
            .toolbar(.hidden, for: .tabBar)
            .safeAreaPadding(.bottom, barShown ? RvTabBar.inset : 0)
            .environment(\.tabBarTab, Tab.party.rawValue)
            .id("party\(tour?.runs ?? 0)")
            .tag(Tab.party)

            HomeView()
                .livePayBarInset()
                .toolbar(.hidden, for: .tabBar)
            .safeAreaPadding(.bottom, barShown ? RvTabBar.inset : 0)
                .environment(\.tabBarTab, Tab.home.rawValue)
                .id("home\(tour?.runs ?? 0)")
            .tag(Tab.home)

            NavigationStack {
                VaultView(requestedTab: $requestedVaultTab)
            }
            .livePayBarInset()
            .toolbar(.hidden, for: .tabBar)
            .safeAreaPadding(.bottom, barShown ? RvTabBar.inset : 0)
            .environment(\.tabBarTab, Tab.vault.rawValue)
            .id("vault\(tour?.runs ?? 0)")
            .tag(Tab.vault)

            ProfileView()
                .livePayBarInset()
                .toolbar(.hidden, for: .tabBar)
            .safeAreaPadding(.bottom, barShown ? RvTabBar.inset : 0)
                .environment(\.tabBarTab, Tab.profile.rawValue)
            .tag(Tab.profile)
        }
        .tint(.rvRed)
        // The lit button must stay where the bunny points. The tour itself can still scroll.
        .scrollDisabled(touring)
        .accessibilityHidden(touring)
        .environment(\.tabBarVisibility, barVisibility)
        .overlay(alignment: .bottom) {
            // Slides down and fades on a pushed screen; back on the tab's first screen it returns.
            RvTabBar(items: barItems, selection: barSelection)
                .ignoresSafeArea(.keyboard)
                .offset(y: barShown ? 0 : RvTabBar.inset + 40)
                .opacity(barShown ? 1 : 0)
                .allowsHitTesting(barShown)
                .accessibilityHidden(!barShown || touring)
                .animation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.25), value: barShown)
        }
        .overlay {
            // The AI planner: the Rave bunny at the top right of Party, Shop and Vault, and the panel it opens.
            // During the tour the button waits until the tour's bunny has jumped into it.
            PlannerHost(tab: plannerTab, onTabRoot: barShown && tour?.buttonShown != false)
                .accessibilityHidden(touring)
        }
        // The LIVE pay bar's clock, the "Pay · <EVENT>" quick action and the Pay screen they open.
        .livePayHost()
        .overlay { if let tour { WalkthroughOverlay(tour: tour) } }
        .task(id: tourDue) {
            guard tourDue else { return }
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { tour?.start() }
        }
        .onChange(of: vault.tickets.isEmpty, initial: true) { _, none in tour?.hasPass = !none }
        .onChange(of: tour?.section) { old, now in
            // Each step opens its own section; Skip and Finish land on Shop.
            if let now {
                PlannerStore.shared.buttonHidden = [:]
                if now == .vault { requestedVaultTab = .passes }
                selection = now
            } else if old != nil {
                selection = .start
            }
        }
        .environment(\.jumpToTab, { jump in
            switch jump {
            case .vault(let tab): requestedVaultTab = tab; selection = .vault
            case .party: selection = .party
            case .home: selection = .home
            case .partner: barSelection.wrappedValue = Tab.partner.rawValue
            }
        })
        .environment(\.showVaultPasses, {
            requestedVaultTab = .passes
            selection = .vault
        })
    }
}

#Preview {
    let userID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    MainTabView()
        .environment(VaultStore())
        .environment(WishlistStore())
        .environment(MatchStore())
        .environment(ProfileViewModel())
        .environment(PaymentMethodStore())
        .environment(OrganizerStore())
        .environment(WalletStore(userID: userID))
}
