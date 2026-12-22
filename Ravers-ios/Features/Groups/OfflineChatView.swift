//
//  OfflineChatView.swift
//  Offline chat settings: the switch, what iPhone needs, groups that work offline, limits and my phones.
//  Twin of Android OfflineChatView.kt.
//

import SwiftUI

struct OfflineChatView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SquadStore.self) private var store
    @State private var control = OfflineChatControl.shared
    @State private var phones: [OfflineDevice]?
    @State private var removing: OfflineDevice?
    @State private var busy = false
    @State private var problem: String?
    @State private var open: String?

    private var removed: Bool { store.offline?.removed == true }

    var body: some View {
        let ready = store.squads.filter { store.offline?.canChat($0.id) == true }
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: RvSpace.m) {
                RvTopBar("Offline chat", onBack: { dismiss() }) {}
                    .padding(.horizontal, -RvSpace.gutter)
                note("When there is no internet, your group chats go from phone to phone over Bluetooth.")
                if removed { RvBanner(message: OfflineCopy.removed) }
                ProfileMenuCard {
                    Toggle(isOn: Binding(get: { control.keepOn }, set: turn)) {
                        VStack(alignment: .leading, spacing: RvSpace.xxs) {
                            Text(OfflineCopy.keepOn).rvStyle(RvType.body).foregroundStyle(Rv.text)
                            Text("Works in the background or with the phone locked, for up to 12 hours. \(OfflineCopy.locked)")
                                .rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted)
                        }
                    }
                    .tint(Rv.success)
                    .disabled(removed)
                    .padding(RvSpace.l)
                }
                if store.radioAccess == .notAllowed {
                    RvBanner(message: OfflineCopy.allow, actionTitle: "Settings") { OfflineChatView.openSettings() }
                } else if store.radioAccess == .off {
                    RvBanner(message: OfflineCopy.turnOn)
                }
                if control.keepOn && ready.isEmpty && !removed {
                    RvBanner(message: "Open RAVERS once with internet so your groups are ready offline.", symbol: "info.circle")
                }
                RvBanner(message: OfflineCopy.dontSwipe, symbol: "info.circle")

                if !ready.isEmpty {
                    SectionHeader("Ready offline").padding(.top, RvSpace.l)
                    ProfileMenuCard {
                        ForEach(Array(ready.enumerated()), id: \.element.id) { i, g in
                            ProfileMenuRow(symbol: "person.3", title: g.name) { open = g.id }
                            if i < ready.count - 1 { ProfileMenuDivider() }
                        }
                    }
                }

                SectionHeader("Limits").padding(.top, RvSpace.l)
                note(OfflineCopy.limits)

                SectionHeader("My phones").padding(.top, RvSpace.l)
                myPhones
                if let problem { RvBanner(message: problem, actionTitle: "OK") { self.problem = nil } }
                Text("Up to 5 phones. Remove one you have lost.").rvStyle(RvType.bodyS).foregroundStyle(Rv.textDim)
            }
            .padding(.horizontal, RvSpace.gutter).padding(.bottom, RvSpace.xxxl)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .background(Rv.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task(id: store.isOnline) { if store.isOnline { phones = await store.offline?.devices() ?? phones } }
        .navigationDestination(item: $open) { SquadChatView(groupID: $0) }
        .confirmationDialog(OfflineCopy.removeTitle, isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { d in
            Button("Remove", role: .destructive) { remove(d) }
        } message: { _ in Text(OfflineCopy.removeBody) }
    }

    @ViewBuilder private var myPhones: some View {
        if let phones {
            if phones.isEmpty { note("No phones yet. Join a group to set this one up.") } else {
                ProfileMenuCard {
                    ForEach(Array(phones.enumerated()), id: \.element.id) { i, d in
                        let here = d.id == store.offline?.myPublicKey
                        HStack(spacing: RvSpace.m) {
                            Image(systemName: "iphone").frame(width: 24).foregroundStyle(Rv.text)
                            VStack(alignment: .leading, spacing: RvSpace.xxs) {
                                Text(d.name ?? "Phone").rvStyle(RvType.body).foregroundStyle(Rv.text)
                                if here { small("This phone") } else if let at = d.lastSeen {
                                    small("Last used \(at.formatted(.dateTime.day().month(.abbreviated).year()))")
                                }
                            }
                            Spacer(minLength: 0)
                            if !here { TextAction("Remove") { removing = d }.disabled(busy) }
                        }
                        .padding(.horizontal, RvSpace.l).padding(.vertical, RvSpace.m)
                        if i < phones.count - 1 { ProfileMenuDivider() }
                    }
                }
            }
        } else {
            note(store.isOnline ? "Loading your phones" : "Connect to the internet to see your phones.")
        }
    }

    private func note(_ text: String) -> some View { Text(text).rvStyle(RvType.body).foregroundStyle(Rv.textMuted) }
    private func small(_ text: String) -> some View { Text(text).rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted) }

    private func turn(_ on: Bool) {
        control.setKeepOn(on, user: store.userID)
        // Asks for Bluetooth now, while the app is open: iOS can't ask from the background.
        if on { store.offline?.mesh.askForBluetooth(); Task { await OfflineNotifier.shared.ask() } }
    }

    private func remove(_ d: OfflineDevice) {
        busy = true
        Task {
            if await store.offline?.removeDevice(d.id) != true {
                problem = "Couldn't remove that phone. Check your internet and try again."
            }
            await store.refresh()
            phones = await store.offline?.devices() ?? phones
            busy = false
        }
    }

    static func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}
