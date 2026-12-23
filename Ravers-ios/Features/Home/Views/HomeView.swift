//
//  HomeView.swift
//  The store (Android HomeView.kt, Doorlight). The flagship photo is the top of the screen, full
//  bleed and fading into black, with the wordmark, the Wishlist and Vault icons over its scrim and
//  its name in display XL. Under it the category tabs between seams, then "Just dropped" and
//  "The catalog" as frameless photo tiles. Section titles sit at 20% until they scroll up into view.
//

import SwiftUI

/// Pushes inside the Home stack other than products.
enum HomeRoute: Hashable { case vault }

/// The first-show stagger plays once per app session; tab switches come back settled.
@MainActor private var homeEntrancePlayed = false

struct HomeView: View {
    @State private var model = HomeViewModel()
    @Environment(WishlistStore.self) private var wishlist
    @Environment(VaultStore.self) private var vault
    @State private var showWishlist = false
    @State private var path = NavigationPath()
    @Environment(\.jumpToTab) private var jumpToTab
    @State private var scrolled = false
    @Environment(Walkthrough.self) private var tour: Walkthrough?
    /// The product whose heart the app tour lights up, and whether the tour is what saved it.
    @State private var tourDrop: Product?
    @State private var tourSaves = false

    /// Shelf card width ("Just dropped"); catalog cards split the row.
    private let shelfCardWidth: CGFloat = 156

    private var chipTitles: [String] { model.categories.map { $0.title.displayCase } }
    private var selectedChip: Int { max(0, model.categories.firstIndex { $0.id == model.selectedCategory } ?? 0) }
    private var products: [Product] { model.filteredCatalog }

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { geo in
                ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        TabHeader("Shop", logo: true, plannerSlot: true) {
                            CircleIconButton("heart", label: "Wishlist", dot: wishlist.count > 0) { showWishlist = true }
                                .accessibilityValue(wishlist.count > 0 ? "\(wishlist.count) saved" : "")
                            CircleIconButton("cart", label: "Cart", dot: vault.count > 0) {
                                if let jumpToTab { jumpToTab(.vault(.holding)) } else { path.append(HomeRoute.vault) }
                            }
                            .accessibilityValue(vault.count > 0 ? "\(vault.count) \(vault.count == 1 ? "item" : "items")" : "")
                        }
                        .id("top")

                        if let hero = model.heroProduct { dropHero(hero) }

                        if !model.newDrops.isEmpty {
                            SectionHeader("Just dropped")
                                .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.xl).padding(.bottom, RvSpace.xs)
                                .id("drops")
                            ScrollView(.horizontal) {
                                LazyHStack(alignment: .top, spacing: RvSpace.m) {
                                    ForEach(model.newDrops) { drop in
                                        card(drop).frame(width: shelfCardWidth)
                                    }
                                }
                                .padding(.horizontal, RvSpace.gutter)
                            }
                            .scrollIndicators(.hidden)
                        }

                        catalogHeader
                        ScrollView(.horizontal) {
                            HStack(spacing: RvSpace.s) {
                                ForEach(chipTitles.indices, id: \.self) { i in
                                    RvSelectChip(text: chipTitles[i], selected: i == selectedChip) {
                                        withAnimation(.easeOut(duration: 0.15)) { model.selectedCategory = model.categories[i].id }
                                    }
                                }
                            }
                            .padding(.horizontal, RvSpace.gutter)
                        }
                        .scrollIndicators(.hidden)
                        .padding(.top, RvSpace.xs).padding(.bottom, RvSpace.l)

                        if products.isEmpty {
                            RvEmptyState(symbol: "tshirt", title: "Nothing in this category yet",
                                         message: "New pieces land with every drop.", actionTitle: "Show all") {
                                model.selectedCategory = "ALL"
                            }
                        } else {
                            ForEach(pairs, id: \.first!.id) { pair in
                                HStack(alignment: .top, spacing: RvSpace.m) {
                                    ForEach(pair) { card($0).frame(maxWidth: .infinity) }
                                    if pair.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                                }
                                .padding(.horizontal, RvSpace.gutter).padding(.bottom, RvSpace.xl)
                            }
                        }

                        RvSignOff().padding(.horizontal, RvSpace.gutter)
                    }
                    .frame(maxWidth: 560).frame(maxWidth: .infinity)
                }
                .plannerScrollHide(.shop)
                .scrollIndicators(.hidden)
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 0.5 } action: { _, now in
                    scrolled = now
                }
                .onChange(of: tour?.step?.spot) { _, spot in follow(spot, proxy) }
                }
                // Nothing may run under the status bar once the list scrolls.
                .overlay(alignment: .top) {
                    Rv.background.frame(height: geo.safeAreaInsets.top).offset(y: -geo.safeAreaInsets.top)
                        .opacity(scrolled ? 1 : 0).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .background(Rv.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .tabBarRoot()
            .navigationDestination(for: Product.self) { product in
                ProductDetailView(product: product, related: model.catalog.filter { $0.id != product.id })
            }
            .navigationDestination(for: HomeRoute.self) { _ in VaultView() }
        }
        .fullScreenCover(isPresented: $showWishlist) { WishlistView() }
        .task { await model.load() }
    }

    private var pairs: [[Product]] {
        stride(from: 0, to: products.count, by: 2).map { Array(products[$0..<min($0 + 2, products.count)]) }
    }

    private func open(_ product: Product) { path.append(product) }

    private func toggleSaved(_ product: Product) {
        guard product.id == tourDrop?.id, tour?.step?.spot == .heart else { wishlist.toggle(product); return }
        // The app tour never takes away something you saved yourself.
        if !wishlist.contains(product) { wishlist.toggle(product) }
        tour?.pressed(.heart)
    }

    /// The app tour: brings a heart into view, and at the end puts the page and the wishlist back as they were.
    private func follow(_ spot: TourSpot?, _ proxy: ScrollViewProxy) {
        switch spot {
        case .heart:
            if tourDrop == nil {
                tourDrop = model.newDrops.first { !wishlist.contains($0) } ?? model.newDrops.first
                tourSaves = tourDrop.map { !wishlist.contains($0) } ?? false
            }
            withAnimation(RvMotion.easeOut) { proxy.scrollTo("drops", anchor: UnitPoint(x: 0.5, y: 0.08)) }
        case .button: withAnimation(RvMotion.easeOut) { proxy.scrollTo("top", anchor: .top) }
        case nil:
            if tourSaves, let tourDrop { wishlist.remove(tourDrop) }
            tourDrop = nil; tourSaves = false
        default: break
        }
    }

    /// The flagship drop: no card. The square loop runs the full width and fades into the page, then the
    /// "Flagship drop" eyebrow, the name in Display M, a line about it, the price and "See the drop".
    private func dropHero(_ product: Product) -> some View {
        let name = Fmt.displayName(product.name)
        return Button { open(product) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if let video = StoreMedia.video(for: product.imageName) {
                        StoreLoopVideo(url: video, poster: product.imageName, label: "\(name), the flagship drop")
                    } else {
                        DlPhoto(name: product.imageName, label: "\(name), the flagship drop")
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipped()
                .dlFadeBottom()
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("Flagship drop")
                    Text(name).rvStyle(RvType.displayM).foregroundStyle(Rv.text).lineLimit(2)
                        .padding(.top, RvSpace.m).accessibilityAddTraits(.isHeader)
                    if let description = product.description {
                        Text(description).rvStyle(RvType.labelRegular).foregroundStyle(Rv.textMuted).lineLimit(2)
                            .multilineTextAlignment(.leading).padding(.top, RvSpace.s)
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack { RvPrice(amount: product.price, compareAt: product.compareAtPrice); Spacer(minLength: RvSpace.m); seeTheDrop }
                        VStack(alignment: .leading, spacing: RvSpace.s) { RvPrice(amount: product.price, compareAt: product.compareAtPrice); seeTheDrop }
                    }
                    .padding(.top, RvSpace.l)
                }
                .padding(.horizontal, RvSpace.gutter)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(RvPressStyle(scale: 0.985))
        .accessibilityHint("Opens \(name)")
    }

    private var seeTheDrop: some View {
        HStack(spacing: RvSpace.xs) {
            Text("See the drop").rvStyle(RvType.labelStrong).foregroundStyle(Rv.text).lineLimit(1)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Rv.textMuted)
        }
    }

    /// "The catalog" with the live piece count on the right.
    private var catalogHeader: some View {
        let count = "\(products.count) \(products.count == 1 ? "piece" : "pieces")"
        return HStack(spacing: RvSpace.m) {
            Text("The catalog").rvStyle(RvType.title).foregroundStyle(Rv.text).lineLimit(2)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(count).rvStyle(RvType.label).monospacedDigit().foregroundStyle(Rv.textMuted).lineLimit(1)
                .contentTransition(.numericText())
                .animation(.easeOut(duration: 0.2), value: products.count)
        }
        .frame(minHeight: RvSpace.touch)
        .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.xl).padding(.bottom, RvSpace.xs)
    }

    private func card(_ product: Product) -> some View {
        RvProductCard(name: Fmt.displayName(product.name), price: product.price, compareAt: product.compareAtPrice,
                      isSaved: wishlist.contains(product), onToggleSave: { toggleSaved(product) },
                      heartSpot: product.id == tourDrop?.id ? .heart : nil,
                      onOpen: { open(product) }) {
            DlPhoto(name: product.imageName, label: Fmt.displayName(product.name))
        }
    }
}

extension View {
    /// Light follows focus, scrubbed with the scroll: low in the viewport a title sits at Dl.dim and
    /// comes up to full exposure as it rises (Android exposeInList).
    func storeExposure() -> some View {
        // Read on the main actor; visualEffect's closure runs off it.
        let low = Dl.dim
        return visualEffect { content, proxy in
            let y = proxy.frame(in: .scrollView).minY
            let end = max(1, proxy.bounds(of: .scrollView)?.height ?? 800)
            let dim = end * 0.78, full = end * 0.6
            let t = min(max((dim - y) / (dim - full), 0), 1)
            return content.opacity(low + (1 - low) * t)
        }
    }
}

#Preview {
    HomeView()
        .environment(VaultStore())
        .environment(WishlistStore())
}
