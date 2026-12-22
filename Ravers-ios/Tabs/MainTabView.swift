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
   
    // Party is the launch tab, as on Android.
    @State private var selection = Tab.party
    @State private var requestedVaultTab: VaultView.VaultTab?
    @State private var barVisibility = TabBarVisibility()
    /// The bar shows only on a tab's first screen, as on Android.
    private var barShown: Bool { barVisibility.rootsOnScreen.contains(selection.rawValue) }
    private var plannerTab: PlannerTab? {
        switch selection {
        case .party: .party
        case .home: .shop
        case .vault: .vault
        default: nil
        }
    }

    private enum Tab: Int, Hashable, CaseIterable { case partner, party, home, vault, profile }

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
            let tab = Tab(rawValue: raw) ?? .party
            // Signed out: only Party and Shop open; the rest asks for a sign-in.
            if let guestGate, tab != .party && tab != .home, !Self.debugOpenTabs { guestGate.ask(); return }
            selection = tab
        })
    }

    var body: some View {
        TabView(selection: $selection) {
            // Partner (Rave Sync) is gated behind a purchase or a booked pass;
          
            Group {
                let full = vault.hasPartnerAccess || ProcessInfo.processInfo.arguments.contains("-rvPartnerOpen") && Self.debugOpenTabs
                if full || vault.hasSavedPass {
                    // One view for both, so an open group chat stays open when the signal drops.
                    PartnerView(goToProfile: { selection = .profile }, offlineOnly: !full)
                } else {
                    PartnerLockedView(
                        goToStore: { selection = .home },
                        goToParties: { selection = .party },
                        goToProfile: { barSelection.wrappedValue = Tab.profile.rawValue }
                    )
                    .tabBarRoot()
                }
            }
            .livePayBarInset()
            .toolbar(.hidden, for: .tabBar)
            .safeAreaPadding(.bottom, barShown ? RvTabBar.inset : 0)
            .environment(\.tabBarTab, Tab.partner.rawValue)
            .tag(Tab.partner)

            NavigationStack {
                PartyView()
            }
            .livePayBarInset()
            .toolbar(.hidden, for: .tabBar)
            .safeAreaPadding(.bottom, barShown ? RvTabBar.inset : 0)
            .environment(\.tabBarTab, Tab.party.rawValue)
            .tag(Tab.party)

            HomeView()
                .livePayBarInset()
                .toolbar(.hidden, for: .tabBar)
            .safeAreaPadding(.bottom, barShown ? RvTabBar.inset : 0)
                .environment(\.tabBarTab, Tab.home.rawValue)
            .tag(Tab.home)

            NavigationStack {
                VaultView(requestedTab: $requestedVaultTab)
            }
            .livePayBarInset()
            .toolbar(.hidden, for: .tabBar)
            .safeAreaPadding(.bottom, barShown ? RvTabBar.inset : 0)
            .environment(\.tabBarTab, Tab.vault.rawValue)
            .tag(Tab.vault)

            ProfileView()
                .livePayBarInset()
                .toolbar(.hidden, for: .tabBar)
            .safeAreaPadding(.bottom, barShown ? RvTabBar.inset : 0)
                .environment(\.tabBarTab, Tab.profile.rawValue)
            .tag(Tab.profile)
        }
        .tint(.rvRed)
        .environment(\.tabBarVisibility, barVisibility)
        .overlay(alignment: .bottom) {
            // Slides down and fades on a pushed screen; back on the tab's first screen it returns.
            RvTabBar(items: barItems, selection: barSelection)
                .ignoresSafeArea(.keyboard)
                .offset(y: barShown ? 0 : RvTabBar.inset + 40)
                .opacity(barShown ? 1 : 0)
                .allowsHitTesting(barShown)
                .accessibilityHidden(!barShown)
                .animation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.25), value: barShown)
        }
        .overlay {
            // The AI planner: the Rave bunny at the top right of Party, Shop and Vault, and the panel it opens.
            PlannerHost(tab: plannerTab, onTabRoot: barShown)
        }
        // The LIVE pay bar's clock, the "Pay · <EVENT>" quick action and the Pay screen they open.
        .livePayHost()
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
