//
//  SendFeedbackView.swift
//  Profile › Send feedback (Android SendFeedbackView.kt): a topic, stars if you like, a message, and what you sent before.
//

import SwiftUI

struct SendFeedbackView: View {
    @State var store = FeedbackStore()
    @State private var sent = false

    var body: some View {
        ProfileSubpage("Send feedback") {
            if sent { thanks } else { form }
            past
        }
        .task { await store.loadMine() }
        .refreshable { await store.loadMine() }
        .sensoryFeedback(.success, trigger: sent) { _, now in now }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: RvSpace.xl) {
            VStack(alignment: .leading, spacing: RvSpace.s) {
                Text("What's on your mind?").rvStyle(RvType.displayM).foregroundStyle(Rv.text).accessibilityAddTraits(.isHeader)
                Text("Something broken, something missing or something you love. The team reads every message.")
                    .rvStyle(RvType.body).foregroundStyle(Rv.textMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: RvSpace.s) {
                Text("What is it about?").rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                ProfileFlowLayout(lineSpacing: 0) {
                    ForEach(FeedbackTopic.allCases) { t in
                        RvSelectChip(text: t.label, selected: store.topic == t) { store.topic = t }
                    }
                }
            }
            VStack(alignment: .leading, spacing: RvSpace.xs) {
                Text("Rate it, if you like").rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                FeedbackStarPicker(rating: $store.rating)
            }
            OrgField(label: "Message", text: $store.message, placeholder: "Tell us what happened",
                     capitalization: .sentences, multiline: true, enabled: !store.sending,
                     hint: "Your app version and phone model go along, so we can find the problem.", error: store.problem)
            RvButton("Send feedback", loading: store.sending, loadingTitle: "Sending") {
                Task {
                    if await store.submit() {
                        withAnimation(RvMotion.easeOut) { sent = true }
                        await store.loadMine()
                    } else if let problem = store.problem {
                        AccessibilityNotification.Announcement(problem).post()
                    }
                }
            }
        }
    }

    private var thanks: some View {
        VStack(alignment: .leading, spacing: RvSpace.m) {
            Text("Got it, thank you").rvStyle(RvType.displayM).foregroundStyle(Rv.text).accessibilityAddTraits(.isHeader)
            Text("If the team replies, you'll see it on this page.").rvStyle(RvType.body).foregroundStyle(Rv.textMuted)
            RvButton("Send another", variant: .outline, size: .small) { withAnimation(RvMotion.easeOut) { sent = false } }.fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var past: some View {
        if let mine = store.mine, !mine.isEmpty {
            VStack(alignment: .leading, spacing: RvSpace.m) {
                SectionHeader("What you sent")
                ForEach(mine) { FeedbackMineCard(item: $0) }
            }
        }
        if let problem = store.loadProblem {
            RvBanner(message: problem, actionTitle: "Retry") { Task { await store.loadMine() } }
        }
    }
}

/// One past message: its topic, where it stands and the team's reply.
private struct FeedbackMineCard: View {
    let item: FeedbackItem
    var body: some View {
        RvCard {
            VStack(alignment: .leading, spacing: RvSpace.s) {
                HStack {
                    Text(FeedbackTopic.label(item.category)).rvStyle(RvType.bodyStrong).foregroundStyle(Rv.text)
                    Spacer()
                    RvSmallChip(text: item.state == .new ? "Sent" : item.state.label)
                }
                Text([item.timeText, item.rating.map { "\($0) of 5 stars" }].compactMap { $0 }.joined(separator: " · "))
                    .rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
                Text(item.message).rvStyle(RvType.labelRegular).foregroundStyle(Rv.text)
                if let reply = item.reply { FeedbackReply(text: reply, from: "RAVERS.IN replied") }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

struct FeedbackReply: View {
    let text: String
    let from: String
    var body: some View {
        VStack(alignment: .leading, spacing: RvSpace.xxs) {
            Text(from).rvStyle(RvType.captionStrong).foregroundStyle(Rv.textMuted)
            Text(text).rvStyle(RvType.labelRegular).foregroundStyle(Rv.text)
        }
        .padding(RvSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: RvRadius.thumb).fill(Rv.surface2))
        .padding(.top, RvSpace.xs)
    }
}

/// Five stars. Tapping the chosen one again takes the rating back.
struct FeedbackStarPicker: View {
    @Binding var rating: Int?
    var body: some View {
        HStack(spacing: 0) {
            ForEach(1...5, id: \.self) { n in
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    rating = rating == n ? nil : n
                } label: {
                    Image(systemName: n <= (rating ?? 0) ? "star.fill" : "star").font(.system(size: 24))
                        .foregroundStyle(n <= (rating ?? 0) ? Rv.red : Rv.textDim)
                        .frame(width: RvSpace.touch, height: RvSpace.touch).contentShape(Rectangle())
                }
                .buttonStyle(RvPressStyle(scale: 0.9))
                .accessibilityLabel(n == 1 ? "1 star" : "\(n) stars")
                .accessibilityAddTraits(rating == n ? .isSelected : [])
            }
        }
        .padding(.leading, -RvSpace.m)
    }
}
