//
//  SquadChatView.swift
//  An Offline Group's chat: text, photos from the library, voice notes, stickers and locations. The bar under the title
//  shows whether it's going online or phone to phone, and switches by itself.
//

import CoreLocation
import MapKit
import PhotosUI
import Supabase
import SwiftUI

/// Words shared with the Android app (GroupItemCopy in GroupItems.kt). Change both together.
nonisolated enum SquadCopy {
    static let attach = "Add photo, voice note, sticker or location"
    static let hide = "Hide attachments"
    static let photoUnreadable = "Couldn't open that photo."
    static let photoTooBig = "That photo couldn't be prepared."
    static let mic = "Allow the microphone for RAVERS in Settings to send voice notes."
    static let micBusy = "Couldn't record. Another app may be using the microphone."
    static let voiceShort = "That voice note was too short."
    static let voiceBroken = "Couldn't play that voice note."
    static let photoWaiting = "Photo loads with signal"
    static let voiceWaiting = "Voice note loads with signal"
    static let shareTitle = "Share your location?"
    static let shareBody = "Everyone in this group will see where you are now. It's a one-time pin. Your phone doesn't keep sharing it."
}

struct SquadChatView: View {
    let groupID: String
    @Environment(\.dismiss) private var dismiss
    @Environment(SquadStore.self) private var store
    @State private var live = CommunityLive()
    @State private var draft = ""
    @State private var showAttach = false
    @State private var showStickers = false
    @State private var showMembers = false
    @State private var showMap = false
    @State private var focusOn: SquadMessage?
    @State private var viewing: SquadMessage?
    @State private var picked: PhotosPickerItem?
    @State private var showPicker = false
    @State private var locating = false
    @State private var confirmLocation = false
    @State private var problem: String?
    @State private var locator = SquadLocator()
    @State private var showOffline = false
    @State private var control = OfflineChatControl.shared
    @State private var recorder = SquadRecorder()
    @State private var player = SquadPlayer()
    @Environment(\.scenePhase) private var phase

    private var squad: Squad? { store.squad(groupID) }

    var body: some View {
        VStack(spacing: 0) {
            RvTopBar(squad?.name ?? "Group", onBack: { dismiss() }) {
                if !store.latestLocations(groupID).isEmpty {
                    CircleIconButton("map", label: "Group map") { focusOn = nil; showMap = true }
                }
                CircleIconButton("person.2", label: "Members and invite code") { showMembers = true }
            }
            if let squad, !squad.isFriends {
                HStack(spacing: RvSpace.s) {
                    Image(systemName: squad.kind == "ride" ? "car.fill" : squad.kind == "ticket" ? "ticket.fill" : "person.3.fill")
                        .font(.system(size: 12)).foregroundStyle(Rv.red)
                    Text("\(squad.partyName ?? "Group") · \(squad.members.count) \(squad.members.count == 1 ? "member" : "members")")
                        .rvStyle(RvType.monoS).foregroundStyle(Rv.redText).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, RvSpace.gutter).padding(.bottom, RvSpace.s)
                if squad.kind == "ticket" {
                    RvBanner(message: "Check the ticket before you pay. Never pay a stranger in advance.", symbol: "shield.lefthalf.filled")
                        .padding(.horizontal, RvSpace.gutter).padding(.bottom, RvSpace.s)
                }
            }
            let link = store.link(for: groupID)
            SquadLinkBar(link: link, action: link == .notAllowed ? "Allow" : link == .bluetoothOff ? "Turn on" : nil,
                         onAction: OfflineChatView.openSettings) { showOffline = true }
                .padding(.horizontal, RvSpace.gutter).padding(.bottom, RvSpace.s)
            if let notice = control.notice {
                RvBanner(message: notice, symbol: "info.circle", actionTitle: "OK") { control.notice = nil }
                    .padding(.horizontal, RvSpace.gutter).padding(.bottom, RvSpace.s)
            }
            if let problem {
                RvBanner(message: problem, symbol: "exclamationmark.circle", actionTitle: "OK") { self.problem = nil }
                    .padding(.horizontal, RvSpace.gutter).padding(.bottom, RvSpace.s)
            }
            if squad == nil {
                RvEmptyState(symbol: "lock", title: "Group not found", message: "You're not in this group any more.")
                    .frame(maxHeight: .infinity)
            } else {
                thread
            }
        }
        .frame(maxWidth: 560).frame(maxWidth: .infinity)
        .background(Rv.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task {
            await store.refresh(group: groupID)
            live.start("squad", tables: [.init(name: "community_group_messages", filter: .eq("group_id", value: groupID))],
                       poll: .seconds(30)) { await store.refresh(group: groupID) }
        }
        .onAppear { store.chatOpened(groupID) }
        .onDisappear { live.stop(); store.chatClosed(groupID); recorder.cancel(); player.stop() }
        .onChange(of: phase) { if phase == .background { recorder.hold(); player.stop() } }
        .sheet(isPresented: $showOffline) { NavigationStack { OfflineChatView() } }
        .photosPicker(isPresented: $showPicker, selection: $picked, matching: .images, photoLibrary: .shared())
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self) else {
                    problem = SquadCopy.photoUnreadable; return
                }
                if !store.send(.photo(data, caption: ""), to: groupID) { problem = SquadCopy.photoTooBig }
            }
        }
        .sheet(isPresented: $showStickers) {
            SquadStickerPicker { id in
                showStickers = false
                store.send(.sticker(id), to: groupID)
            }
        }
        .sheet(isPresented: $showMembers) { if let squad { SquadMembersSheet(squad: squad) { dismiss() } } }
        .sheet(item: $viewing) { m in SquadPhotoViewer(message: m) }
        .fullScreenCover(isPresented: $showMap) { SquadMapView(groupID: groupID, focus: focusOn) }
        .confirmationDialog(SquadCopy.shareTitle, isPresented: $confirmLocation, titleVisibility: .visible) {
            Button("Share") { shareLocation() }
        } message: {
            Text(SquadCopy.shareBody)
        }
    }

    // MARK: Thread

    private var thread: some View {
        let items = store.thread(groupID)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: RvSpace.s) {
                    if items.isEmpty {
                        RvEmptyState(symbol: "bubble.left.and.bubble.right", title: "Say hi",
                                     message: "Agree a meeting spot now. If the signal drops, this chat keeps going phone to phone.")
                    }
                    ForEach(items) { m in
                        SquadBubble(message: m, isMine: store.isMine(m), showSender: !store.isMine(m),
                                    onPhoto: { viewing = m }, onLocation: { focusOn = m; showMap = true },
                                    player: player, onPlay: { play(m) })
                            .id(m.id)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, RvSpace.gutter).padding(.vertical, RvSpace.s)
            }
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom)
            .onChange(of: items.count) { withAnimation(.snappy) { proxy.scrollTo("bottom", anchor: .bottom) } }
            .refreshable { await store.refresh(group: groupID) }
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
        }
    }

    // MARK: Composer

    private var composer: some View {
        let canSend = SquadText.clean(draft, max: 2000) != nil && draft.count <= 2000
        return VStack(alignment: .leading, spacing: RvSpace.s) {
            if draft.count > 2000 {
                Text("\(draft.count) of 2,000 · Messages can contain up to 2,000 characters.").rvStyle(RvType.bodyS).foregroundStyle(Rv.redText)
            }
            if showAttach {
                HStack(spacing: RvSpace.s) {
                    attach("Photo", "photo.on.rectangle") { showPicker = true }
                    attach("Voice", "mic.fill") { player.stop(); Task { problem = await recorder.start() } }
                    attach("Sticker", "face.smiling") { showStickers = true }
                    attach(locating ? "Finding you…" : "Location", "location.fill") { confirmLocation = true }
                        .disabled(locating)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if recorder.isOpen { recorderBar } else { HStack(alignment: .bottom, spacing: RvSpace.s) {
                Button { withAnimation(.snappy) { showAttach.toggle() } } label: {
                    Image(systemName: "plus").font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Rv.text)
                        .rotationEffect(.degrees(showAttach ? 45 : 0))
                        .frame(width: RvSpace.touch, height: RvSpace.touch)
                        .rvFlatGlass(RvGlass.standard, in: Circle())
                }
                .buttonStyle(RvGlassPressStyle())
                .accessibilityLabel(showAttach ? SquadCopy.hide : SquadCopy.attach)
                TextField("", text: $draft, prompt: Text("Write a message…").foregroundStyle(Rv.textDim), axis: .vertical)
                    .lineLimit(1...5)
                    .font(RvType.body.font).foregroundStyle(Rv.text).tint(Rv.red)
                    .padding(RvSpace.m).frame(minHeight: RvSpace.touch)
                    .background(RoundedRectangle(cornerRadius: RvRadius.m).fill(Rv.surface0))
                    .overlay(RoundedRectangle(cornerRadius: RvRadius.m).stroke(Rv.border))
                    .accessibilityLabel("Message")
                Button {
                    if store.send(.text(draft), to: groupID) { draft = "" }
                } label: {
                    Image(systemName: "paperplane.fill").font(.system(size: 18))
                        .foregroundStyle(canSend ? Rv.onRed : Rv.textDim)
                        .frame(width: RvSpace.touch, height: RvSpace.touch)
                        .rvRedFill(canSend, in: Circle())
                }
                .buttonStyle(RvGlassPressStyle())
                .disabled(!canSend)
                .accessibilityLabel("Send message")
            } }
        }
        .padding(.horizontal, RvSpace.gutter - RvSpace.xs).padding(.vertical, RvSpace.s)
        .background(Rv.glass)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Rectangle().fill(Rv.border).frame(height: 1) }
        .environment(\.colorScheme, .dark)
    }

    /// While a voice note is being recorded: Cancel, the time so far and Send.
    private var recorderBar: some View {
        HStack(spacing: RvSpace.s) {
            TextAction("Cancel") { recorder.cancel() }
            HStack(spacing: RvSpace.s) {
                Circle().fill(Rv.red).frame(width: 8, height: 8)
                Text("\(SquadRecorder.text(recorder.ms)) of \(SquadRecorder.text(SquadRecorder.maxMs))").rvStyle(RvType.body).foregroundStyle(Rv.text)
            }
            .frame(maxWidth: .infinity)
            Button {
                guard let v = recorder.finish() else { problem = SquadCopy.voiceShort; return }
                if !store.send(.voice(v.data, ms: v.ms), to: groupID) { problem = "That message couldn't be sent." }
            } label: {
                Image(systemName: "paperplane.fill").font(.system(size: 18)).foregroundStyle(Rv.onRed)
                    .frame(width: RvSpace.touch, height: RvSpace.touch)
                    .rvRedFill(true, in: Circle())
            }
            .buttonStyle(RvGlassPressStyle())
            .accessibilityLabel("Send voice note")
        }
        .frame(minHeight: RvSpace.touch)
    }

    private func play(_ m: SquadMessage) {
        if player.playing == m.id { return player.stop() }
        Task {
            guard let data = await store.file(for: m) else { problem = SquadCopy.voiceWaiting; return }
            if !player.play(m.id, data) { problem = SquadCopy.voiceBroken }
        }
    }

    private func attach(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { showAttach = false }
            action()
        } label: {
            VStack(spacing: RvSpace.xs) {
                Image(systemName: symbol).font(.system(size: 18))
                Text(title).rvStyle(RvType.captionStrong).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(Rv.text)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(RoundedRectangle(cornerRadius: RvRadius.control).fill(Rv.surface2))
        }
        .buttonStyle(RvGlassPressStyle())
    }

    private func shareLocation() {
        locating = true
        Task {
            defer { locating = false }
            do {
                let fix = try await locator.current()
                let label = fix.horizontalAccuracy > 0 ? "within \(Int(fix.horizontalAccuracy.rounded())) m" : ""
                store.send(.location(lat: fix.coordinate.latitude, lng: fix.coordinate.longitude, label: label), to: groupID)
            } catch {
                problem = (error as? LocalizedError)?.errorDescription ?? "Couldn't find your location."
            }
        }
    }
}

// MARK: - Link bar

/// "Online" or "Offline mode", with how messages travel right now.
struct SquadLinkBar: View {
    let link: SquadLink
    var action: String? = nil
    var onAction: () -> Void = {}
    /// Opens the offline chat settings.
    var onTap: (() -> Void)? = nil

    private var color: Color {
        switch link {
        case .online: Rv.success
        case .offlineNearby, .offlineMesh: Rv.warning
        default: Rv.textDim
        }
    }

    var body: some View {
        HStack(spacing: RvSpace.s) {
            Circle().fill(color).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 0) {
                Text(link.title).rvStyle(RvType.captionStrong).foregroundStyle(Rv.text)
                Text(link.detail).rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if let action { TextAction(action, action: onAction) }
        }
        .padding(.horizontal, RvSpace.m).padding(.vertical, RvSpace.s)
        .background(RoundedRectangle(cornerRadius: RvRadius.control).fill(Rv.surface1))
        .overlay(RoundedRectangle(cornerRadius: RvRadius.control).strokeBorder(Rv.hairline8, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { onTap?() }
        .accessibilityAction(named: "Offline chat settings") { onTap?() }
        .animation(.smooth, value: link)
    }
}

// MARK: - Bubbles

/// Bone text on grey, like Android's SocialMessageBubble and GroupItemBubble.
struct SquadBubble: View {
    let message: SquadMessage
    let isMine: Bool
    let showSender: Bool
    let onPhoto: () -> Void
    let onLocation: () -> Void
    let player: SquadPlayer
    let onPlay: () -> Void
    @Environment(SquadStore.self) private var store

    private var transfer: SquadTransfer? { store.transfer(message) }
    private var failed: Bool { message.delivery == .failed }
    private var canRetry: Bool { failed || (!isMine && transfer?.stalled == true) }
    /// On its way to the server right now.
    private var sending: Bool { isMine && message.delivery == .waiting && transfer == nil && store.isOnline }

    private var footer: String {
        if failed { return "Not sent · tap to retry" }
        if sending { return "Sending…" }
        let time = SocialTime.time(message.sentAt)
        if let transfer { return "\(time) · \(transfer.label(mine: isMine))" }
        guard isMine else { return message.delivery == .nearby ? "\(time) · via nearby" : time }
        switch message.delivery {
        case .server: return "\(time) · Sent"
        case .nearby: return "\(time) · Sent nearby"
        case .waiting, .failed: return "\(time) · Waiting for signal"
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            if isMine { Spacer(minLength: RvSpace.xxxl) }
            Group {
                if message.kind == .text { textBubble } else {
                    VStack(alignment: isMine ? .trailing : .leading, spacing: RvSpace.xs) {
                        sender
                        content
                        status
                    }
                }
            }
            .frame(maxWidth: 340, alignment: isMine ? .trailing : .leading)
            if !isMine { Spacer(minLength: RvSpace.xxxl) }
        }
        .opacity(sending ? 0.72 : 1)
        .accessibilityElement(children: message.kind == .voice || canRetry ? .contain : .combine)
        .accessibilityLabel("\(isMine ? "You" : message.senderName): \(message.preview), \(footer)")
    }

    @ViewBuilder private var sender: some View {
        if showSender { Text(message.senderName).rvStyle(RvType.captionStrong).foregroundStyle(Rv.textMuted).lineLimit(1) }
    }

    @ViewBuilder private var status: some View {
        let line = Text(footer).rvStyle(RvType.monoS).foregroundStyle(failed ? Rv.redText : Rv.textDim)
        if canRetry { Button { store.retry(message) } label: { line.frame(minHeight: 32) }.buttonStyle(.plain) } else { line }
    }

    private var textBubble: some View {
        let r = RvRadius.m, tail = RvRadius.xs
        let shape = UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: isMine ? r : tail,
                                           bottomTrailingRadius: isMine ? tail : r, topTrailingRadius: r)
        return VStack(alignment: isMine ? .trailing : .leading, spacing: RvSpace.xs) {
            sender.frame(maxWidth: nil, alignment: .leading)
            Text(message.body).rvStyle(RvType.body).foregroundStyle(Rv.text)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            status
        }
        .padding(.horizontal, RvSpace.m).padding(.vertical, RvSpace.s + RvSpace.xxs)
        .background(shape.fill(isMine ? Rv.surface2 : Rv.surface))
        .overlay { if failed { shape.stroke(Rv.redText) } }
    }

    @ViewBuilder private var content: some View {
        switch message.kind {
        case .text: EmptyView()
        case .voice: SquadVoiceBubble(message: message, isMine: isMine, percent: transfer?.percent, player: player, onPlay: onPlay)
        case .sticker:
            let s = SquadSticker.find(message.sticker)
            VStack(spacing: 2) {
                Text(s?.emoji ?? "✨").font(.system(size: 64))
                Text(s?.caption ?? "Sticker").rvStyle(RvType.captionStrong).foregroundStyle(Rv.text)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(Rv.surface2))
            }
        case .image:
            VStack(alignment: .leading, spacing: RvSpace.xs) {
                SquadPhotoThumb(message: message).onTapGesture(perform: onPhoto)
                    .overlay(alignment: .bottom) { if let transfer { SquadTransferBar(percent: transfer.percent) } }
                    .clipShape(RoundedRectangle(cornerRadius: RvRadius.m, style: .continuous))
                if !message.body.isEmpty {
                    Text(message.body).rvStyle(RvType.body).foregroundStyle(Rv.text)
                }
            }
        case .location:
            Button(action: onLocation) {
                VStack(alignment: .leading, spacing: 0) {
                    if let c = message.coordinate {
                        Map(initialPosition: .region(MKCoordinateRegion(center: c, latitudinalMeters: 300, longitudinalMeters: 300)),
                            interactionModes: []) {
                            Marker(message.senderName, systemImage: "figure.dance", coordinate: c).tint(Rv.red)
                        }
                        .frame(width: 230, height: 130)
                        .allowsHitTesting(false)
                    }
                    HStack(spacing: 6) {
                        Image(systemName: "location.fill").foregroundStyle(Rv.red)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(isMine ? "My location" : "\(message.senderName)'s location").rvStyle(RvType.titleS)
                                .foregroundStyle(Rv.text)
                            Text(message.body.isEmpty ? "Tap to see on the map" : message.body)
                                .rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Rv.textDim)
                    }
                    .padding(RvSpace.s)
                }
                .frame(width: 230)
                .background(Rv.surface0)
                .clipShape(RoundedRectangle(cornerRadius: RvRadius.m, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: RvRadius.m, style: .continuous).stroke(Rv.border))
            }
            .buttonStyle(RvPressStyle())
        }
    }
}

struct SquadTransferBar: View {
    let percent: Int
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rv.surface
                Rv.text.frame(width: g.size.width * CGFloat(percent) / 100)
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

struct SquadVoiceBubble: View {
    let message: SquadMessage
    let isMine: Bool
    let percent: Int?
    let player: SquadPlayer
    let onPlay: () -> Void

    var body: some View {
        let ms = message.durationMs ?? 0, playing = player.playing == message.id
        VStack(spacing: 0) {
            HStack(spacing: RvSpace.m) {
                Button(action: onPlay) {
                    Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 18)).foregroundStyle(Rv.background)
                        .frame(width: RvSpace.touch, height: RvSpace.touch)
                        .background(Circle().fill(Rv.text))
                }
                .buttonStyle(RvPressStyle())
                .accessibilityLabel(playing ? "Stop voice note" : "Play voice note, \(ms / 1000) seconds")
                TimelineView(.animation(minimumInterval: 0.1, paused: !playing)) { _ in
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Rv.border)
                            Capsule().fill(Rv.text).frame(width: g.size.width * (playing ? min(1, player.progress) : 0))
                        }
                    }
                    .frame(height: 4)
                }
                Text(SquadRecorder.text(ms)).rvStyle(RvType.monoS).foregroundStyle(Rv.textMuted).padding(.trailing, RvSpace.xs)
            }
            .padding(RvSpace.s)
            if let percent { SquadTransferBar(percent: percent) }
        }
        .frame(width: 230)
        .background(isMine ? Rv.surface2 : Rv.surface)
        .clipShape(RoundedRectangle(cornerRadius: RvRadius.m, style: .continuous))
    }
}

struct SquadPhotoThumb: View {
    let message: SquadMessage
    var maxSide: CGFloat = 230
    @Environment(SquadStore.self) private var store
    @State private var image: UIImage?
    @State private var tried = false

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Rv.surface2
                VStack(spacing: 6) {
                    if tried {
                        Image(systemName: "photo").font(.system(size: 22)).foregroundStyle(Rv.textDim)
                        if store.transfer(message) == nil {
                            Text(SquadCopy.photoWaiting).rvStyle(RvType.bodyS).foregroundStyle(Rv.textDim)
                        }
                    } else {
                        RvLoader(height: 18)
                    }
                }
            }
        }
        .frame(width: maxSide, height: maxSide * 0.75)
        .clipShape(RoundedRectangle(cornerRadius: RvRadius.m, style: .continuous))
        .contentShape(Rectangle())
        .task(id: "\(message.id)-\(store.isOnline)-\(store.transfer(message) == nil)") {
            if image == nil { image = await store.photo(for: message) }
            tried = true
        }
        .accessibilityLabel("Photo")
    }
}

struct SquadPhotoViewer: View {
    let message: SquadMessage
    @Environment(\.dismiss) private var dismiss
    @Environment(SquadStore.self) private var store
    @State private var image: UIImage?
    @State private var zoom: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .scaleEffect(zoom)
                    .gesture(MagnifyGesture().onChanged { zoom = max(1, min(4, $0.magnification)) }
                        .onEnded { _ in withAnimation(.snappy) { zoom = 1 } })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                RvLoader(color: .white).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                if let image {
                    ShareLink(item: Image(uiImage: image), preview: SharePreview("Photo", image: Image(uiImage: image))) {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                    }
                }
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Close")
            }
            .padding()
        }
        .task { image = await store.photo(for: message) }
    }
}

// MARK: - Stickers

struct SquadStickerPicker: View {
    let pick: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: RvSpace.m) {
            Text("Stickers").rvStyle(RvType.displayS).foregroundStyle(Rv.text).padding(.top, RvSpace.xl)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: RvSpace.m), count: 4), spacing: RvSpace.m) {
                    ForEach(SquadSticker.all) { s in
                        Button { pick(s.id) } label: {
                            VStack(spacing: 4) {
                                Text(s.emoji).font(.system(size: 40))
                                Text(s.caption).rvStyle(RvType.monoS)
                                    .foregroundStyle(Rv.textMuted).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7).padding(.horizontal, RvSpace.xs)
                            }
                            .frame(maxWidth: .infinity, minHeight: 84)
                            .background(RoundedRectangle(cornerRadius: RvRadius.m).fill(Rv.surface0))
                            .overlay(RoundedRectangle(cornerRadius: RvRadius.m).stroke(Rv.hairline))
                        }
                        .buttonStyle(RvPressStyle())
                        .accessibilityLabel(s.spoken)
                    }
                }
            }
        }
        .padding(.horizontal, RvSpace.gutter)
        .background(Rv.background.ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Members

struct SquadMembersSheet: View {
    let squad: Squad
    let onLeft: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(SquadStore.self) private var store
    @State private var confirmLeave = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            List {
                if let code = squad.inviteCode {
                    Section {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Invite code").font(.caption.weight(.semibold)).foregroundStyle(Rv.textDim)
                                Text(code).font(.system(size: 28, weight: .bold, design: .monospaced)).foregroundStyle(Rv.text)
                            }
                            Spacer()
                            Button(copied ? "Copied" : "Copy") { UIPasteboard.general.string = code; copied = true }
                                .buttonStyle(.bordered)
                            ShareLink(item: "Join my group \"\(squad.name)\" on RAVERS.IN: Partner > Offline Groups > Join with a code > \(code)") {
                                Image(systemName: "square.and.arrow.up")
                            }
                            .buttonStyle(.bordered)
                        }
                        .listRowBackground(Rv.surface)
                    } footer: {
                        Text("Share it before you go. Joining needs internet once; after that the group works offline too.")
                    }
                }
                Section("\(squad.members.count) of 30") {
                    let near = store.mesh.membersInRange(squad.id)
                    ForEach(squad.members) { m in
                        HStack(spacing: RvSpace.m) {
                            CommunityAvatar(person: CommunityPerson(id: m.id, name: m.name, avatarPath: m.avatarPath), size: 34)
                            Text(m.id == store.userID ? "\(m.name) (you)" : m.name).foregroundStyle(Rv.text)
                            Spacer()
                            if near.contains(m.id) {
                                Label("Nearby", systemImage: "dot.radiowaves.left.and.right").font(.footnote).foregroundStyle(Rv.success)
                            } else if m.role == "owner" {
                                Text("Started it").font(.footnote).foregroundStyle(Rv.textDim)
                            }
                        }
                        .swipeActions {
                            if m.id != store.userID {
                                Button("Report", role: .destructive) {
                                    Task { try? await CommunityService.report(m.id, reason: "harassment"); await store.refresh() }
                                }
                            }
                        }
                        .listRowBackground(Rv.surface)
                    }
                }
                Section {
                    Button("Leave group", role: .destructive) { confirmLeave = true }.listRowBackground(Rv.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Rv.background)
            .navigationTitle(squad.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("Leave \(squad.name)?", isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Leave", role: .destructive) {
                    Task {
                        try? await store.leave(squad.id)
                        dismiss()
                        onLeft()
                    }
                }
            } message: {
                Text("You'll stop getting its messages. You can rejoin with the invite code. Leaving needs internet.")
            }
        }
        .environment(\.colorScheme, .dark)
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Map

/// Everyone's latest shared location in a group. Pins and distances work offline; map tiles need internet
/// (or ones already cached).
struct SquadMapView: View {
    let groupID: String
    var focus: SquadMessage?
    @Environment(\.dismiss) private var dismiss
    @Environment(SquadStore.self) private var store
    @State private var position: MapCameraPosition = .automatic
    @State private var locator = SquadLocator()
    @State private var sharing = false
    @State private var problem: String?

    var body: some View {
        let pins = store.latestLocations(groupID)
        ZStack(alignment: .top) {
            Map(position: $position) {
                UserAnnotation()
                ForEach(pins) { m in
                    if let c = m.coordinate {
                        Annotation(store.isMine(m) ? "You" : m.senderName, coordinate: c) {
                            Text(String((store.isMine(m) ? "You" : m.senderName).prefix(1)).uppercased())
                                .font(.system(size: 15, weight: .bold)).foregroundStyle(Rv.onRed)
                                .frame(width: 34, height: 34)
                                .background(Circle().fill(Rv.red))
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                        }
                    }
                }
            }
            .mapControls { MapUserLocationButton(); MapCompass() }
            .ignoresSafeArea()

            HStack {
                CircleIconButton("xmark", label: "Close") { dismiss() }
                Spacer()
            }
            .padding(.horizontal, RvSpace.m)
        }
        .safeAreaInset(edge: .bottom) { sheet(pins) }
        .onAppear {
            if let c = focus?.coordinate {
                position = .region(MKCoordinateRegion(center: c, latitudinalMeters: 400, longitudinalMeters: 400))
            }
        }
    }

    private func sheet(_ pins: [SquadMessage]) -> some View {
        VStack(alignment: .leading, spacing: RvSpace.s) {
            SquadLinkBar(link: store.link(for: groupID))
            if let problem { Text(problem).rvStyle(RvType.bodyS).foregroundStyle(Rv.redText) }
            ForEach(pins.prefix(4)) { m in
                HStack(spacing: RvSpace.s) {
                    Image(systemName: "mappin.circle.fill").foregroundStyle(Rv.red)
                    Text(store.isMine(m) ? "You" : m.senderName).rvStyle(RvType.titleS).foregroundStyle(Rv.text)
                    Text("· \(CommunityTime.ago(m.sentAt))\(distance(m).map { " · \($0)" } ?? "")")
                        .rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted).lineLimit(1)
                    Spacer(minLength: 0)
                    if !store.isMine(m), let c = m.coordinate {
                        Button("Go") {
                            let item = MKMapItem(location: CLLocation(latitude: c.latitude, longitude: c.longitude), address: nil)
                            item.name = m.senderName
                            item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                        }
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Rv.redText)
                        .accessibilityLabel("Walking directions to \(m.senderName)")
                    }
                }
                .onTapGesture {
                    if let c = m.coordinate {
                        withAnimation { position = .region(MKCoordinateRegion(center: c, latitudinalMeters: 300, longitudinalMeters: 300)) }
                    }
                }
            }
            RvButton(sharing ? "Finding you…" : "Share my location", loading: sharing, symbol: "location.fill", height: 48) {
                share()
            }
        }
        .padding(RvSpace.l)
        .background(RoundedRectangle(cornerRadius: RvRadius.l, style: .continuous).fill(Rv.surface))
        .padding(.horizontal, RvSpace.m)
        .environment(\.colorScheme, .dark)
    }

    private func distance(_ m: SquadMessage) -> String? {
        guard !store.isMine(m), let mine = locator.last, let c = m.coordinate else { return nil }
        let d = mine.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
        return d < 1000 ? "\(Int(d.rounded())) m away" : String(format: "%.1f km away", d / 1000)
    }

    private func share() {
        sharing = true
        problem = nil
        Task {
            defer { sharing = false }
            do {
                let fix = try await locator.current()
                store.send(.location(lat: fix.coordinate.latitude, lng: fix.coordinate.longitude,
                                     label: "within \(Int(max(fix.horizontalAccuracy, 0).rounded())) m"), to: groupID)
                withAnimation { position = .region(MKCoordinateRegion(center: fix.coordinate, latitudinalMeters: 400, longitudinalMeters: 400)) }
            } catch {
                problem = (error as? LocalizedError)?.errorDescription
            }
        }
    }
}
