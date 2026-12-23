//
//  FeedbackInboxView.swift
//  Super admins: what people sent (Android FeedbackInboxView.kt). Read it, reply, and say where it stands.
//

import SwiftUI

struct FeedbackInboxView: View {
    @Bindable var store: FeedbackInboxStore
    @Environment(\.dismiss) private var dismiss
    @State private var busyID: String?
    @State private var replyingID: String?
    @State private var draft = ""
    @State private var note: (text: String, isError: Bool)?
    @State private var noteTick = 0

    private var tab: Binding<Int> {
        Binding(get: { FeedbackStatus.allCases.firstIndex(of: store.status) ?? 0 },
                set: { store.status = FeedbackStatus.allCases[$0]; replyingID = nil })
    }

    var body: some View {
        VStack(spacing: 0) {
            RvTopBar("Feedback inbox", onBack: { dismiss() })
            RvSegmented(options: FeedbackStatus.allCases.map { s in
                let n = store.counts[s.rawValue] ?? 0
                return n == 0 ? s.label : "\(s.label) (\(n))"
            }, selected: tab)
            .frame(maxWidth: 560).padding(.horizontal, RvSpace.gutter).padding(.vertical, RvSpace.s)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: RvSpace.l) { list }
                    .frame(maxWidth: 560)
                    .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.s).padding(.bottom, RvSpace.xxxl)
                    .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await store.refresh() }
            .clipped()
        }
        .orgScreen()
        .overlay(alignment: .bottom) { noteBar }
        .animation(.easeOut(duration: 0.2), value: note?.text)
        .task(id: store.status) { await store.refresh() }
        .task(id: noteTick) {
            guard noteTick > 0 else { return }
            try? await Task.sleep(for: .seconds(note?.isError == true ? 6 : 3))
            if !Task.isCancelled { note = nil }
        }
        // The Profile row counts new messages, so it goes back to that list.
        .onDisappear { store.status = .new }
    }

    @ViewBuilder private var list: some View {
        if let items = store.items {
            if let error = store.error {
                RvBanner(message: "Couldn't refresh. Showing the last list. \(error)", actionTitle: "Retry") { Task { await store.refresh() } }
            }
            if items.isEmpty {
                switch store.status {
                case .new: RvEmptyState(symbol: "tray", title: "Nothing new", message: "Feedback people send from Profile shows up here.")
                case .inProgress: RvEmptyState(symbol: "tray", title: "Nothing in progress", message: "Messages you replied to or are working on stay here.")
                case .resolved: RvEmptyState(symbol: "tray", title: "Nothing resolved yet", message: "Messages you mark as resolved move here.")
                }
            }
            ForEach(items) { card($0) }
        } else if let error = store.error {
            RvErrorState(message: error, title: "Couldn't load the feedback") { Task { await store.refresh() } }
        } else {
            RvLoader(barWidth: 4, height: 28).frame(maxWidth: .infinity).padding(.top, RvSpace.xxxl)
        }
    }

    private func card(_ item: FeedbackItem) -> some View {
        RvCard {
            VStack(alignment: .leading, spacing: RvSpace.s) {
                HStack(alignment: .firstTextBaseline, spacing: RvSpace.m) {
                    Text(FeedbackTopic.label(item.category)).rvStyle(RvType.title).foregroundStyle(Rv.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let rating = item.rating {
                        Label("\(rating)", systemImage: "star.fill").rvStyle(RvType.labelStrong).foregroundStyle(Rv.text)
                            .accessibilityLabel("\(rating) of 5 stars")
                    }
                }
                if let about = item.about { Text(about).rvStyle(RvType.label).foregroundStyle(Rv.textMuted) }
                Text(item.message).rvStyle(RvType.body).foregroundStyle(Rv.text).textSelection(.enabled)
                VStack(alignment: .leading, spacing: RvSpace.xxs) {
                    Text([item.userName, item.userEmail].compactMap { $0 }.joined(separator: " · "))
                        .rvStyle(RvType.label).foregroundStyle(Rv.textMuted).textSelection(.enabled)
                    Text([item.timeText, item.appVersion, item.device].compactMap { $0 }.joined(separator: " · "))
                        .rvStyle(RvType.caption).foregroundStyle(Rv.textDim)
                }
                if let reply = item.reply { FeedbackReply(text: reply, from: "Your reply") }
            }
            .fixedSize(horizontal: false, vertical: true)
            if replyingID == item.id { replyBox(item) } else { actions(item) }
        }
    }

    private func actions(_ item: FeedbackItem) -> some View {
        ProfileFlowLayout(lineSpacing: RvSpace.xs) {
            RvButton(item.reply == nil ? "Reply" : "Change reply", variant: .secondary, enabled: busyID == nil, size: .small) {
                draft = item.reply ?? ""
                replyingID = item.id
            }
            .fixedSize()
            if item.state != .resolved {
                RvButton("Mark resolved", variant: .outline, loading: busyID == item.id, size: .small) { move(item, .resolved) }.fixedSize()
            } else {
                RvButton("Open again", variant: .outline, loading: busyID == item.id, size: .small) { move(item, .inProgress) }.fixedSize()
            }
            if item.state == .new {
                RvButton("In progress", variant: .outline, enabled: busyID == nil, size: .small) { move(item, .inProgress) }.fixedSize()
            }
        }
        .padding(.top, RvSpace.m)
    }

    private func replyBox(_ item: FeedbackItem) -> some View {
        VStack(alignment: .leading, spacing: RvSpace.m) {
            OrgField(label: "Reply", text: $draft, placeholder: "They read this in the app", capitalization: .sentences,
                     multiline: true, enabled: busyID == nil)
            HStack(spacing: RvSpace.s) {
                RvButton("Send reply", loading: busyID == item.id, size: .small) { reply(item) }.fixedSize()
                RvButton("Cancel", variant: .ghost, enabled: busyID == nil, size: .small) { replyingID = nil }.fixedSize()
            }
        }
        .padding(.top, RvSpace.m)
    }

    private func reply(_ item: FeedbackItem) {
        guard busyID == nil else { return }
        busyID = item.id
        let words = draft
        Task {
            let problem = await store.reply(to: item, words)
            busyID = nil
            if problem == nil { replyingID = nil }
            say(problem ?? (item.state == .new ? "Reply sent. Moved to In progress." : "Reply sent."), isError: problem != nil)
        }
    }

    private func move(_ item: FeedbackItem, _ status: FeedbackStatus) {
        guard busyID == nil else { return }
        busyID = item.id
        Task {
            let problem = await store.move(item, to: status)
            busyID = nil
            say(problem ?? "Moved to \(status.label).", isError: problem != nil)
        }
    }

    @ViewBuilder private var noteBar: some View {
        if let note {
            Text(note.text).rvStyle(RvType.label).foregroundStyle(note.isError ? Rv.redText : Rv.text)
                .padding(.horizontal, RvSpace.l).padding(.vertical, RvSpace.m)
                .background(RoundedRectangle(cornerRadius: RvRadius.control).fill(Rv.surface2))
                .overlay(RoundedRectangle(cornerRadius: RvRadius.control).strokeBorder(Rv.hairline12, lineWidth: 1))
                .padding(.horizontal, RvSpace.gutter).padding(.bottom, RvSpace.l)
                .transition(.opacity)
        }
    }

    private func say(_ text: String, isError: Bool = false) {
        note = (text, isError)
        noteTick += 1
        AccessibilityNotification.Announcement(text).post()
    }
}
