import SwiftUI

/// Opened by an invite link (Android JoinGroupView): shows the code and joins only when Join is tapped.
/// Joining a group you are already in opens it.
struct JoinInviteView: View {
    let code: String
    @Environment(\.dismiss) private var dismiss
    @Environment(SquadStore.self) private var squads
    @State private var joined: String?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            if let joined {
                // Offline Groups have their own chat; crew, ride and ticket groups use the online one.
                if squads.squad(joined) != nil { SquadChatView(groupID: joined) } else { GroupChatView(groupID: joined) }
            } else {
                question
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 0) {
            RvTopBar("Join a group", onBack: { if !busy { dismiss() } })
            VStack(alignment: .leading, spacing: RvSpace.m) {
                Text(code).rvStyle(RvType.readoutM).foregroundStyle(Rv.text)
                    .accessibilityLabel("Invite code \(code.map(String.init).joined(separator: " "))")
                Text("Join this group? Its members will see your name and photo.")
                    .rvStyle(RvType.body).foregroundStyle(Rv.textMuted)
                RvButton("Join group", loading: busy, action: join)
                RvButton("Not now", variant: .outline, enabled: !busy) { dismiss() }
                if let error { Text(error).rvStyle(RvType.bodyS).foregroundStyle(Rv.redText) }
            }
            .padding(.horizontal, RvSpace.gutter)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: 480).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Rv.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private func join() {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            do { joined = try await squads.join(code: code).lowercased() } catch {
                self.error = (error as? SquadError)?.errorDescription ?? CommunityError.describe(error)
            }
            busy = false
        }
    }
}
