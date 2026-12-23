//
//  RvTabBar.swift
//  The floating capsule bottom bar from Android (app/FluidTabBar.kt, direction 2b):
//  80 tall, 16 in from the sides, Base 96% with a 1pt 12% ring, a soft drop under the selected tab,
//  selected icon red and lifted, labels 11pt (bone when selected, dim otherwise).
//

import SwiftUI

struct RvTabItem: Identifiable, Equatable {
    let id: Int
    let label: String
    let symbol: String
    let selectedSymbol: String
    var badge: Int = 0
}

struct RvTabBar: View {
    let items: [RvTabItem]
    @Binding var selection: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var drop

    static let height: CGFloat = 80
    static let bottomGap: CGFloat = RvSpace.s
    /// Space content should leave at the bottom so the bar never covers it.
    static let inset: CGFloat = height + bottomGap

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                let selected = item.id == selection
                Button {
                    guard item.id != selection else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.72)) { selection = item.id }
                } label: {
                    VStack(spacing: 3) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: selected ? item.selectedSymbol : item.symbol)
                                .font(.system(size: 21, weight: .medium))
                                .foregroundStyle(selected ? Rv.red : Rv.dim)
                                .frame(width: 40, height: 24)
                                .scaleEffect(selected ? 1.08 : 1)
                                .offset(y: selected ? -1.5 : 0)
                            if item.badge > 0 {
                                Text(item.badge > 99 ? "99+" : "\(item.badge)")
                                    .rvStyle(RvType.captionStrong).monospacedDigit()
                                    .foregroundStyle(Rv.ink)
                                    .padding(.horizontal, 4)
                                    .frame(minWidth: 16, minHeight: 16)
                                    .background(Capsule().fill(Rv.bone))
                                    .offset(x: 2, y: -6)
                            }
                        }
                        Text(item.label)
                            .font(RvFontFace.body(11, selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Rv.bone : Rv.dim)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background {
                        if selected {
                            Capsule()
                                .fill(LinearGradient(colors: [Color(hex: 0x24252C), Color(hex: 0x1A1B21)], startPoint: .top, endPoint: .bottom))
                                .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.06)],
                                                                               startPoint: .top, endPoint: .bottom), lineWidth: 1))
                                .padding(.vertical, RvSpace.s)
                                .matchedGeometryEffect(id: "drop", in: drop)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .tourSpot(AppTab(rawValue: item.id).map(TourSpot.tab))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.badge > 0 ? "\(item.label), \(item.badge) item\(item.badge == 1 ? "" : "s")" : item.label)
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(.horizontal, RvSpace.s)
        .frame(height: Self.height)
        .background(Capsule().fill(Rv.base.opacity(0.96)))
        .overlay(Capsule().strokeBorder(Rv.hairline12, lineWidth: 1))
        .padding(.horizontal, RvSpace.gutter)
        .padding(.bottom, Self.bottomGap)
    }
}

#Preview {
    @Previewable @State var sel = 1
    ZStack(alignment: .bottom) {
        Color.black.ignoresSafeArea()
        RvTabBar(items: [
            .init(id: 0, label: "Partner", symbol: "person.2", selectedSymbol: "person.2.fill"),
            .init(id: 1, label: "Party", symbol: "waveform", selectedSymbol: "waveform"),
            .init(id: 2, label: "Shop", symbol: "bag", selectedSymbol: "bag.fill"),
            .init(id: 3, label: "Vault", symbol: "lock", selectedSymbol: "lock.fill", badge: 2),
            .init(id: 4, label: "Profile", symbol: "person.crop.circle", selectedSymbol: "person.crop.circle.fill"),
        ], selection: $sel)
    }
}

// MARK: - Showing and hiding (Android RootView barShown)

/// Which tabs are on their first screen. The bar shows only there; any screen opened from a tab slides it away.
@MainActor @Observable final class TabBarVisibility {
    private(set) var rootsOnScreen: Set<Int> = []
    func set(_ tab: Int, onScreen: Bool) {
        if onScreen { rootsOnScreen.insert(tab) } else { rootsOnScreen.remove(tab) }
    }
}

extension EnvironmentValues {
    @Entry var tabBarVisibility: TabBarVisibility? = nil
    /// The tab this view belongs to (set by MainTabView).
    @Entry var tabBarTab: Int? = nil
}

private struct TabBarRoot: ViewModifier {
    @Environment(\.tabBarVisibility) private var visibility
    @Environment(\.tabBarTab) private var tab
    func body(content: Content) -> some View {
        content
            .onAppear { if let tab { visibility?.set(tab, onScreen: true) } }
            .onDisappear { if let tab { visibility?.set(tab, onScreen: false) } }
    }
}

extension View {
    /// Marks a tab's first screen: the bar shows while it is on screen and hides when a screen is pushed over it.
    func tabBarRoot() -> some View { modifier(TabBarRoot()) }
}
