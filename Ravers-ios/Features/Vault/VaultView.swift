import SwiftUI

/// Vault tab root (Android features/vault/VaultView.kt): HOLDING / PASSES / ORDERS, plus TOKENS when the
/// Rave Tokens wallet is on. Pushed from other screens it shows a back bar instead of the tab header.
struct VaultView: View {
    @Environment(Walkthrough.self) private var tour: Walkthrough?
    @Environment(VaultStore.self) private var vault
    @Environment(WalletStore.self) private var wallet
    @Environment(\.dismiss) private var dismiss
    @Environment(\.jumpToTab) private var jumpToTab
    @State private var selectedTab: VaultTab = .passes
    @State private var checkout: VaultCheckout?
    @State private var errorMessage: String?
    @State private var pendingRemoval: VaultItem?
    @State private var qrTicketID: String?
    @State private var showPayKicks = false
    @State private var showLoadKicks = false
    @Binding private var requestedTab: VaultTab?
    private let pushed: Bool

    /// The Vault tab root.
    init(requestedTab: Binding<VaultTab?>) {
        _requestedTab = requestedTab
        pushed = false
    }

    /// Pushed from another screen (back bar).
    init(initialTab: VaultTab = .passes) {
        _selectedTab = State(initialValue: initialTab)
        _requestedTab = .constant(nil)
        pushed = true
    }

    private struct VaultCheckout: Identifiable {
        let id = UUID()
        let items: [VaultItem]
    }

    /// The Vault segments, in the order they show (as on Android): Passes, Tokens, Cart, Orders.
    enum VaultTab: String, CaseIterable, Identifiable {
        case passes  = "Passes"
        /// Rave Tokens. Shown, and selectable, only while the wallet flag is on.
        case tokens  = "Tokens"
        case holding = "Cart"
        case orders  = "Orders"
        var id: String { rawValue }
    }

    private var visibleTabs: [VaultTab] { VaultTab.allCases.filter { $0 != .tokens || wallet.isEnabled } }
    private var shownTab: VaultTab { selectedTab == .tokens && !wallet.isEnabled ? .passes : selectedTab }
    private var cartBarShown: Bool { shownTab == .holding && !vault.items.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            if pushed {
                RvTopBar("Vault", onBack: { dismiss() }) { badge }
            } else {
                TabHeader("Vault", plannerSlot: true) { badge }
            }
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: RvSpace.l) {
                    picker
                    content
                }
                .padding(.horizontal, RvSpace.gutter)
                .padding(.top, RvSpace.s)
                .padding(.bottom, RvSpace.xxl)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .plannerScrollHide(.vault)
            // Cart total pinned at the bottom, so Checkout is always one tap away however long the cart is.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if cartBarShown {
                    CartTotalBar(total: vault.goodsTotal, count: vault.count, enabled: !vault.isBusy) {
                        checkout = VaultCheckout(items: vault.items)
                    }
                    .frame(maxWidth: 480)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.25), value: cartBarShown)
            .refreshable {
                async let parties = try? PartyRepository.fetch()
                await vault.load()
                _ = await parties
                if shownTab == .tokens { await wallet.refresh() }
            }
        }
        .background(Rv.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .tabBarRoot()
        .onChange(of: tour?.page) { _, page in
            if page == .qr { if qrTicketID == nil { qrTicketID = vault.tickets.first?.id } } else if !pushed { qrTicketID = nil }
        }
        .task {
            await vault.load()
            if await GatewayCheckout.confirmPending() { await vault.load(); await wallet.refresh() }
        }
        .task { await wallet.refresh() }
        .task { _ = try? await PartyRepository.fetch() }  // a party may have moved since the pass was booked
        .onChange(of: requestedTab, initial: true) { _, tab in
            if let tab {
                selectedTab = tab
                requestedTab = nil
            }
        }
        .alert("Couldn't update Vault", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) { Button("OK", role: .cancel) { } } message: { Text(errorMessage ?? "") }
        .alert("Remove from cart?", isPresented: Binding(
            get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }
        ), presenting: pendingRemoval) { item in
            Button("Remove", role: .destructive) { updateCart { try await vault.remove(item) } }
            Button("Cancel", role: .cancel) { }
        } message: { item in
            Text("\(item.product.name)\(item.size.map { " · size \($0)" } ?? "") will be taken out of your cart.")
        }
        .fullScreenCover(isPresented: Binding(get: { qrTicketID != nil }, set: { if !$0 { qrTicketID = nil } })) {
            DoorPassScreen(tickets: vault.tickets, selectedID: qrTicketID ?? "", onClose: { qrTicketID = nil; tour?.pressed(.closeQr) })
                .overlay { if let tour { WalkthroughOverlay(tour: tour, onPass: true) } }
        }
        .fullScreenCover(item: $checkout) { selection in
            CheckoutFlowView(
                items: selection.items,
                fromVault: true,
                onFinish: { checkout = nil },
                onOrderCompleted: { selectedTab = .orders }
            )
        }
        .fullScreenCover(isPresented: $showPayKicks) { PayFlowView() }
        .fullScreenCover(isPresented: $showLoadKicks) { LoadTokensView() }
    }

    /// Header badge: the user's Rave Tokens (wallet flag only); tapping it opens the Tokens segment.
    /// Hidden on Passes, which shows passes only.
    @ViewBuilder private var badge: some View {
        if wallet.isEnabled && shownTab != .passes {
            RaveTokenBalancePill(tokens: wallet.balance) { withAnimation { selectedTab = .tokens } }
        }
    }

    private var picker: some View {
        let counts: [VaultTab: Int] = [.holding: vault.count, .passes: vault.tickets.count, .orders: vault.orders.count]
        let tabs = visibleTabs
        return RvSegmented(
            options: tabs.map { tab in counts[tab].flatMap { $0 > 0 ? "\(tab.rawValue) \($0)" : nil } ?? tab.rawValue },
            selected: Binding(get: { tabs.firstIndex(of: shownTab) ?? 0 }, set: { selectedTab = tabs[$0] })
        )
    }

    // MARK: - Sections

    private enum SectionState { case content, loading, error, empty }

    private func sectionState(isEmpty: Bool, isCurrent: Bool) -> SectionState {
        if !isEmpty { return .content }
        if vault.isLoading { return .loading }
        if !isCurrent || vault.loadError != nil { return .error }
        return .empty
    }

    @ViewBuilder
    private var content: some View {
        switch shownTab {
        case .holding:
            switch sectionState(isEmpty: vault.items.isEmpty, isCurrent: true) {
            case .loading: skeletons(130, radius: RvRadius.card)
            case .error:
                RvErrorState(message: "Check your connection and try again.", title: "Couldn't load your cart") { reload() }
            case .empty:
                RvEmptyState(symbol: "bag", title: "Nothing in your cart yet",
                             message: "Pieces you add from the store land here, ready for checkout.")
            case .content: holdingContent
            }
        case .passes:
            switch sectionState(isEmpty: vault.tickets.isEmpty, isCurrent: vault.ticketsAreCurrent) {
            case .loading: skeletons(132, radius: RvRadius.ticketS)
            case .error:
                RvErrorState(message: "Check your connection and try again.", title: "Couldn't load your passes") { reload() }
            case .empty:
                PassesEmptyState { jumpToTab?(.party) }.tourSpot(.noPass)
            case .content:
                if vault.isShowingSavedTickets && !vault.isLoading {
                    RvBanner(message: "Showing saved bookings. Refreshing when connected.", actionTitle: "Retry") { reload() }
                }
                ForEach(vault.tickets) { ticket in
                    PassStub(ticket: ticket, onShowQr: { qrTicketID = ticket.id; tour?.pressed(.qr) },
                             cardSpot: ticket.id == vault.tickets.first?.id && tour?.section == .vault ? .qr : nil,
                             kicks: wallet.kicks(for: ticket.event.id),
                             onPayKicks: { showPayKicks = true }, onLoadKicks: { showLoadKicks = true })
                }
            }
        case .orders:
            switch sectionState(isEmpty: vault.orders.isEmpty, isCurrent: vault.ordersAreCurrent) {
            case .loading: skeletons(180, radius: RvRadius.card)
            case .error:
                RvErrorState(message: "Check your connection and try again.", title: "Couldn't load your orders") { reload() }
            case .empty:
                RvEmptyState(symbol: "shippingbox", title: "No orders yet",
                             message: "Orders you place show up here with their status and delivery address.")
            case .content:
                if vault.isShowingSavedOrders && !vault.isLoading {
                    RvBanner(message: "Showing saved orders. Refreshing when connected.", actionTitle: "Retry") { reload() }
                }
                ForEach(vault.orders) { OrderCard(order: $0) }
            }
        case .tokens:
            WalletVaultSection()
        }
    }

    private func skeletons(_ height: CGFloat, radius: CGFloat) -> some View {
        ForEach(0..<3, id: \.self) { _ in RvSkeleton(radius: radius).frame(height: height) }
    }

    @ViewBuilder
    private var holdingContent: some View {
        ForEach(vault.items) { item in
            VaultItemCard(
                item: item,
                enabled: !vault.isBusy,
                onIncrement: { updateCart { try await vault.increment(item) } },
                onDecrement: { updateCart { try await vault.decrement(item) } },
                onRemove: { pendingRemoval = item }
            )
        }
        Text("Delivery details are confirmed at checkout.").rvStyle(RvType.labelRegular).foregroundStyle(Rv.textDim)
            .padding(.horizontal, RvSpace.xs)
    }

    private func reload() { Task { await vault.load() } }

    private func updateCart(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do { try await action() }
            catch { errorMessage = error.localizedDescription }
        }
    }
}

// MARK: - Holding

/// Pinned cart total: item count and total on the left, Checkout on the right.
private struct CartTotalBar: View {
    let total: Int
    let count: Int
    let enabled: Bool
    let onCheckout: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RvRadius.card, style: .continuous)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: RvSpace.m) { totalBlock.frame(maxWidth: .infinity, alignment: .leading); button.frame(width: 170) }
            VStack(alignment: .leading, spacing: RvSpace.s) { totalBlock; button }
        }
        .padding(RvSpace.m)
        .background(shape.fill(Rv.surface1))
        .overlay(shape.strokeBorder(Rv.border, lineWidth: 1))
        .padding(.horizontal, RvSpace.gutter).padding(.vertical, RvSpace.s)
    }

    private var totalBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(count == 1 ? "Total, 1 item" : "Total, \(count) items").rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
            RvPrice(amount: total)
        }
        .accessibilityElement(children: .combine)
    }

    private var button: some View {
        RvButton("Checkout", enabled: enabled,
                 disabledReason: enabled ? nil : "Wait a moment, your cart is updating", action: onCheckout)
    }
}

/// Cart row (2b): outlined card, 72-wide 4:5 thumb, name and size, a bin, then the stepper and the price.
private struct VaultItemCard: View {
    let item: VaultItem
    let enabled: Bool
    let onIncrement: () -> Void
    let onDecrement: () -> Void
    let onRemove: () -> Void

    var body: some View {
        let name = Fmt.displayName(item.product.name)
        RvCard {
            HStack(alignment: .top, spacing: RvSpace.m) {
                VaultImage(name: item.product.imageName)
                    .frame(width: 72, height: 90)
                    .clipShape(RoundedRectangle(cornerRadius: RvRadius.thumb))
                VStack(alignment: .leading, spacing: RvSpace.xs) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name).rvStyle(RvType.bodyStrong).foregroundStyle(Rv.text).lineLimit(2)
                            if let size = item.size {
                                Text("Size \(size)").rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                            }
                        }
                        .padding(.top, RvSpace.xs)
                        Spacer(minLength: 0)
                        CircleIconButton("trash", label: "Remove \(name) from cart", size: 44, iconSize: 17,
                                         tint: Rv.textMuted, action: onRemove)
                            .overlay(Circle().strokeBorder(Rv.background, lineWidth: 2))
                            .disabled(!enabled)
                    }
                    HStack {
                        stepper(name)
                        Spacer(minLength: RvSpace.s)
                        RvPrice(amount: item.total)
                    }
                }
            }
        }
        .opacity(enabled ? 1 : 0.7)
    }

    /// − 2 + in a 14% pill; 48 touch on each side.
    private func stepper(_ name: String) -> some View {
        HStack(spacing: 0) {
            Button(action: onDecrement) {
                Image(systemName: "minus").font(.system(size: 15, weight: .semibold)).frame(width: 44, height: 40).contentShape(Rectangle())
            }
            .disabled(!enabled || item.quantity <= 1).opacity(item.quantity <= 1 ? 0.4 : 1)
            .accessibilityLabel("Decrease quantity of \(name)")
            Text("\(item.quantity)").rvStyle(RvType.labelStrong).monospacedDigit().frame(minWidth: 20)
                .accessibilityLabel("Quantity \(item.quantity)")
            Button(action: onIncrement) {
                Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).frame(width: 44, height: 40).contentShape(Rectangle())
            }
            .disabled(!enabled || item.quantity >= 99)
            .accessibilityLabel("Increase quantity of \(name)")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Rv.text)
        .overlay(Capsule().strokeBorder(Rv.hairline14, lineWidth: 1))
    }
}

// MARK: - Orders

private struct OrderCard: View {
    let order: Order

    var body: some View {
        let pending = order.paymentStatus == "pending"
        RvCard {
            VStack(alignment: .leading, spacing: RvSpace.m) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: RvSpace.xxs) {
                        Eyebrow("Order · " + String(order.id.suffix(8)).uppercased(), color: Rv.text)
                        Text(VaultFmt.dateTime(order.placedAt)).rvStyle(RvType.monoS).foregroundStyle(Rv.textDim)
                    }
                    Spacer(minLength: RvSpace.s)
                    RvChip(order.statusLabel, background: pending ? Rv.overlay : Rv.redTint,
                           color: pending ? Rv.warning : Rv.text)
                }
                ForEach(order.items) { item in
                    HStack(spacing: RvSpace.m) {
                        VaultImage(name: item.product.imageName)
                            .frame(width: 48, height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: RvRadius.s))
                        VStack(alignment: .leading, spacing: RvSpace.xxs) {
                            Text(item.product.name).rvStyle(RvType.titleS).foregroundStyle(Rv.text).lineLimit(1)
                            Text([item.size.map { "Size \($0)" }, "QTY \(item.quantity)"].compactMap { $0 }.joined(separator: " · "))
                                .rvStyle(RvType.monoS).foregroundStyle(Rv.textMuted)
                        }
                        Spacer(minLength: 0)
                        PriceText(amount: item.total)
                    }
                    .frame(minHeight: 56)
                    .accessibilityElement(children: .combine)
                }
                RvDivider()
                HStack {
                    Eyebrow("Total", color: Rv.text)
                    Spacer()
                    PriceText(amount: order.total)
                }
                .accessibilityElement(children: .combine)
                VStack(alignment: .leading, spacing: RvSpace.xxs) {
                    Text("\(order.address.name) · \(order.address.oneLine)").rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted)
                    Text((order.paymentMethod == "tokens" ? "Paid with Rave Tokens" : "\(order.paymentLabel) preference").uppercased())
                        .rvStyle(RvType.monoS).foregroundStyle(Rv.textDim)
                }
            }
        }
    }
}

// MARK: - Passes

/// No passes: where they come from and what a pass does here; "Find a party" opens the Party tab.
private struct PassesEmptyState: View {
    let onFindParty: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: RvSpace.m) {
            Text("No Passes Yet").rvStyle(RvType.displayM).foregroundStyle(Rv.text).accessibilityAddTraits(.isHeader)
            Text("When you book a night, its pass lands here and works offline.")
                .rvStyle(RvType.labelRegular).foregroundStyle(Rv.textMuted).frame(maxWidth: 300, alignment: .leading)
            HStack(alignment: .top, spacing: RvSpace.m) {
                Image(systemName: "qrcode").font(.system(size: 18)).foregroundStyle(Rv.text)
                    .frame(width: 40, height: 40).overlay(Circle().strokeBorder(Rv.hairline12, lineWidth: 1))
                VStack(alignment: .leading, spacing: 2) {
                    Text("One QR for your whole crew").rvStyle(RvType.labelStrong).foregroundStyle(Rv.text)
                    Text("Book for your friends and one scan at the door lets you all in.")
                        .rvStyle(RvType.labelRegular).foregroundStyle(Rv.textMuted)
                }
                .padding(.top, 2)
            }
            .accessibilityElement(children: .combine)
            .padding(.top, RvSpace.xs)
            RvButton("Find a party", action: onFindParty).padding(.top, RvSpace.xs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, RvSpace.xl)
    }
}

/// One pass in the list: the bone ticket (QR column only while it's valid), "Open event group", and the
/// Rave Tokens row for open wallet events.
private struct PassStub: View {
    let ticket: Ticket
    let onShowQr: () -> Void
    var cardSpot: TourSpot?
    /// Null unless the wallet is visible and this pass's event is an open wallet event.
    var kicks: EventKicks? = nil
    var onPayKicks: () -> Void = {}
    var onLoadKicks: () -> Void = {}

    var body: some View {
        let event = ticket.event
        let ended = ticket.isActive && event.date.addingTimeInterval(8 * 3600) <= .now
        let status = [LiveParties.shared.chip(for: event.id), ticket.doorNote, ended ? "Ended" : nil].compactMap { $0 }.joined(separator: " · ")
        VStack(alignment: .leading, spacing: RvSpace.s) {
            RvPassTicketCard(
                dateLabel: "\(Fmt.partyDate(event.date)) · \(event.placeLine)",
                title: Fmt.displayName(event.name),
                detail: "\(ticket.tier.name) · admits \(ticket.quantity)",
                qrContent: ticket.isActive ? ticket.qrPayload : nil,
                statusLabel: status.isEmpty ? nil : status,
                onClick: onShowQr
            )
            .tourSpot(cardSpot)
            if ticket.grantsEventChat {
                NavigationLink { EventChatView(event: ticket.event) } label: {
                    HStack(spacing: RvSpace.xs) {
                        Text("Open event group").rvStyle(RvType.labelStrong)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(Rv.text)
                    .frame(minHeight: RvSpace.touch).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if let kicks {
                PassTokensRow(kicks: kicks, onPay: onPayKicks, onLoad: onLoadKicks)
            }
        }
    }
}
