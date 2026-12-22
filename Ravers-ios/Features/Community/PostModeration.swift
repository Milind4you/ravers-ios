import SwiftUI

/// Reporting and hiding posts, shared by the party board, the party page and the city feeds (Android
/// CommunityStore report / hide). The server hides a post once three different people report it.
@MainActor
@Observable
final class PostModeration {
    static let reasonLimit = 200

    /// True when this person may hide posts here: a super admin, or an organizer of this party.
    private(set) var isModerator = false
    var reporting: CommunityPost?
    var notice: String?

    /// `party` nil: a city feed, where only super admins may hide.
    func check(party: String?) async {
        isModerator = false
        let allowed = (try? await CommunityService.isModerator(party: party)) ?? false
        if !Task.isCancelled { isModerator = allowed }
    }

    /// Hides a post for everyone; `onHidden` takes it off the screen once the server agreed.
    func hide(_ post: CommunityPost, onHidden: @escaping () -> Void) {
        Task {
            do {
                try await CommunityService.setHidden(post.id, true)
                onHidden()
                notice = "Hidden from the board."
            } catch { notice = CommunityError.describe(error) }
        }
    }
}

private struct ReportPostSheet: View {
    let post: CommunityPost
    /// Called with whether the report hid the post.
    let onSent: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        CommunitySheet(title: "Report this post", action: "Send report", busy: busy,
                       canSubmit: reason.count <= PostModeration.reasonLimit, error: error,
                       onClose: { dismiss() }, onSubmit: send) {
            Text("Tell us what is wrong if you like. A few reports from different people hide a post.")
                .rvStyle(RvType.body).foregroundStyle(Rv.textMuted)
            CommunityField(title: "What is wrong? (optional)", text: $reason, limit: PostModeration.reasonLimit, axis: .vertical)
        }
        .interactiveDismissDisabled(busy)
    }

    private func send() {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            do {
                let hidden = try await CommunityService.reportPost(
                    post.id, reason: reason.trimmingCharacters(in: .whitespacesAndNewlines))
                onSent(hidden)
                dismiss()
            } catch { self.error = CommunityError.describe(error) }
            busy = false
        }
    }
}

private struct PostModerationModifier: ViewModifier {
    @Bindable var moderation: PostModeration
    let party: String?
    let onHidden: (CommunityPost) -> Void
    @State private var sent = false

    func body(content: Content) -> some View {
        content
            .task(id: party) { await moderation.check(party: party) }
            .sheet(item: $moderation.reporting, onDismiss: {
                // After the sheet has closed, so the message isn't lost behind it.
                if sent { moderation.notice = "Thanks. We'll take a look." }
                sent = false
            }) { post in
                ReportPostSheet(post: post) { hidden in
                    sent = true
                    if hidden { onHidden(post) }
                }
            }
            .alert(moderation.notice ?? "", isPresented: Binding(get: { moderation.notice != nil },
                                                                set: { if !$0 { moderation.notice = nil } })) {
                Button("OK", role: .cancel) { }
            }
    }
}

extension View {
    /// The report sheet, its messages and the moderator check for a list of posts.
    func postModeration(_ moderation: PostModeration, party: String?, onHidden: @escaping (CommunityPost) -> Void) -> some View {
        modifier(PostModerationModifier(moderation: moderation, party: party, onHidden: onHidden))
    }
}

/// The super admin's list of hidden posts across every party (Android HiddenPostsSection). Putting a post
/// back clears its reports.
struct HiddenPostsSection: View {
    @State private var posts = CommunityList<HiddenPost>()
    @State private var busyID: String?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: RvSpace.m) {
            SectionHeader("Hidden posts")
            if let error = posts.error {
                RvBanner(message: "Couldn't load the hidden posts. \(error)", actionTitle: "Retry") { Task { await load() } }
            }
            if let problem { RvBanner(message: problem) }
            if !posts.loaded {
                RvLoader(barWidth: 3, height: 20).frame(maxWidth: .infinity).padding(RvSpace.l)
            } else if posts.items.isEmpty && posts.error == nil {
                Text("No hidden posts.").rvStyle(RvType.label).foregroundStyle(Rv.textMuted)
            }
            ForEach(posts.items) { card($0) }
        }
        .task { await load() }
    }

    private func load() async { await posts.load { try await CommunityService.hiddenPosts() } }

    private func card(_ post: HiddenPost) -> some View {
        RvCard {
            VStack(alignment: .leading, spacing: RvSpace.xs) {
                Text(post.partyName ?? "No party").rvStyle(RvType.caption).foregroundStyle(Rv.textMuted).lineLimit(1)
                Text(post.author.name).rvStyle(RvType.labelStrong).foregroundStyle(Rv.text).lineLimit(1)
                Text(post.body).rvStyle(RvType.labelRegular).foregroundStyle(Rv.text).lineLimit(6)
                Text(post.reportCount == 1 ? "1 report" : "\(post.reportCount) reports")
                    .rvStyle(RvType.caption).foregroundStyle(Rv.redText)
                ForEach(Array(post.shownReasons.enumerated()), id: \.offset) { _, reason in
                    Text("“\(reason)”").rvStyle(RvType.caption).foregroundStyle(Rv.textMuted).lineLimit(3)
                }
                RvButton("Unhide", variant: .outline, enabled: busyID == nil || busyID == post.id,
                         loading: busyID == post.id, size: .small) { unhide(post) }
                    .fixedSize()
                    .padding(.top, RvSpace.xs)
                    .accessibilityLabel("Unhide the post by \(post.author.name)")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func unhide(_ post: HiddenPost) {
        guard busyID == nil else { return }
        busyID = post.id
        problem = nil
        Task {
            do {
                try await CommunityService.setHidden(post.id, false)
                posts.replace(posts.items.filter { $0.id != post.id })
            } catch { problem = CommunityError.describe(error) }
            busyID = nil
        }
    }
}
