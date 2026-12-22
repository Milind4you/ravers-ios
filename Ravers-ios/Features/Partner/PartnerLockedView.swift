import SwiftUI

/// Partner, locked (Android PartnerLockedView, 2b): how to get in and what's inside.
/// Membership is earned with an order or a party pass.
struct PartnerLockedView: View {
    /// Lets the CTAs jump to another tab (Shop / Party) or open your profile.
    var goToStore: () -> Void = {}
    var goToParties: () -> Void = {}
    var goToProfile: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            TabHeader("Partner", logo: true) {
                CircleIconButton("person", label: "Your profile", action: goToProfile)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: RvSpace.m) {
                        HStack(spacing: RvSpace.xs) {
                            Image(systemName: "lock.fill").font(.system(size: 13))
                            Text("Members only").rvStyle(RvType.label)
                        }
                        .foregroundStyle(Rv.textMuted)
                        .accessibilityElement(children: .combine)
                        Text("Find Your Techno Partners").rvStyle(RvType.displayM).foregroundStyle(Rv.text)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        Text("Partner pairs you with people on your frequency: the same genres, the same venues, the same nights out. It isn't sold on its own. You get in by being part of the scene.")
                            .rvStyle(RvType.body).foregroundStyle(Rv.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    SectionHeader("How to get in").padding(.top, RvSpace.section).padding(.bottom, RvSpace.l)
                    UnlockOption(number: "01", title: "Order from the drop",
                                 bodyText: "Any RAVERS.IN order opens Partner as soon as it's placed.") {
                        RvButton("Shop the drop", symbol: "bag", action: goToStore)
                    }
                    UnlockOption(number: "02", title: "Book a party pass",
                                 bodyText: "A paid, confirmed pass opens Partner while it's active, and puts you in that night's group chat.") {
                        RvButton("Book a pass", variant: .secondary, symbol: "ticket", action: goToParties)
                    }
                    .padding(.top, RvSpace.l)

                    SectionHeader("What's inside").padding(.top, RvSpace.section).padding(.bottom, RvSpace.l)
                    RvCard {
                        PerkRow(icon: "waveform", title: "Taste-matched crew",
                                subtitle: "Paired on the music you live in, never on a photo grid.")
                        RvDivider().padding(.vertical, RvSpace.m)
                        PerkRow(icon: "antenna.radiowaves.left.and.right", title: "See who's on the same floor",
                                subtitle: "Spot ravers heading to the parties you hold passes for.")
                        RvDivider().padding(.vertical, RvSpace.m)
                        PerkRow(icon: "bubble.left.and.bubble.right.fill", title: "Chats that open on a match",
                                subtitle: "Chat opens only when you both swipe right, so it's about the music first.")
                        RvDivider().padding(.vertical, RvSpace.m)
                        PerkRow(icon: "checkmark.seal.fill", title: "Members only",
                                subtitle: "Everyone here bought a drop or booked a pass. Ghost mode keeps you hidden whenever you want.")
                    }
                    Text("No subscription · membership is earned")
                        .rvStyle(RvType.caption).foregroundStyle(Rv.textDim)
                        .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                        .padding(.top, RvSpace.xl)
                }
                .padding(.horizontal, RvSpace.gutter)
                .padding(.top, RvSpace.s)
                .padding(.bottom, RvSpace.xxl)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
        .background(Rv.background.ignoresSafeArea())
    }
}

private struct UnlockOption<Action: View>: View {
    let number: String
    let title: String
    let bodyText: String
    @ViewBuilder var action: Action

    var body: some View {
        RvCard {
            HStack(alignment: .top, spacing: RvSpace.m) {
                Text(number).rvStyle(RvType.mono).foregroundStyle(Rv.textMuted).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: RvSpace.s) {
                    Text(title).rvStyle(RvType.title).foregroundStyle(Rv.text)
                    Text(bodyText).rvStyle(RvType.labelRegular).foregroundStyle(Rv.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            Spacer().frame(height: RvSpace.l)
            action
        }
    }
}

private struct PerkRow: View {
    let icon: String
    let title: String
    let subtitle: String
    var body: some View {
        HStack(alignment: .top, spacing: RvSpace.m) {
            Image(systemName: icon).font(.system(size: 17)).foregroundStyle(Rv.text)
                .frame(width: 24, height: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: RvSpace.xxs) {
                Text(title).rvStyle(RvType.bodyStrong).foregroundStyle(Rv.text)
                Text(subtitle).rvStyle(RvType.labelRegular).foregroundStyle(Rv.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    PartnerLockedView()
}
