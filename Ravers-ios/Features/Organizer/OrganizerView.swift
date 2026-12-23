import SwiftUI

// Organizer tools (everyone who runs parties), matching Android features/organizer/OrganizerView.kt: the party pages
// the caller may edit (Create / Edit), then the parties with their takings. A super admin sees every party; what is
// about all of RAVERS.IN lives in Organizers (OrganizersView). An admin with exactly one party opens straight into it. Polls every 5 s while on screen, plus pull to refresh.

/// How often the overview refreshes while an Organizer screen is visible.
private let organizerPollSeconds: Double = 5

/// "SAT, 28 NOV · 9:00 PM" from a server timestamp.
func organizerPartyDate(_ startsAt: String?) -> String? { startsAt.flatMap { PartyRow.date($0) }.map { Fmt.dateBadge($0) } }

/// The editor's chip for a party status: "Draft", "Live", "Cancelled".
func partyStatusLabel(_ status: String) -> String {
    switch status { case "published": "Live"; case "cancelled": "Cancelled"; default: "Draft" }
}

private func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

/// Top bar, pull to refresh and the shared loading / error states around an Organizer list.
private struct OrganizerScaffold<Content: View>: View {
    let title: String
    let store: OrganizerStore
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            RvTopBar(title, onBack: { dismiss() })
            if store.overview == nil, let error = store.error {
                RvErrorState(message: error, title: "Couldn't load") { Task { await store.refresh() } }
                Spacer(minLength: 0)
            } else if store.overview == nil {
                Spacer(minLength: 0)
                RvLoader(barWidth: 4, height: 28)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: RvSpace.l) {
                        // A failed poll keeps the last totals on screen, marked as stale.
                        if let error = store.error {
                            RvBanner(message: "Couldn't refresh. Showing the last totals. \(error)", actionTitle: "Retry") {
                                Task { await store.refresh() }
                            }
                        }
                        content()
                    }
                    .frame(maxWidth: 560)
                    .padding(.horizontal, RvSpace.gutter).padding(.top, RvSpace.s).padding(.bottom, RvSpace.xxxl)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .refreshable { await store.refresh() }
            }
        }
        .orgScreen()
        .task {
            while !Task.isCancelled {
                await store.refresh()
                try? await Task.sleep(for: .seconds(organizerPollSeconds))
            }
        }
    }
}

/// Organizer home: the party list, or straight into an admin's only party.
struct OrganizerView: View {
    @Environment(OrganizerStore.self) private var store
    @State private var editor = PartyEditorStore()
    @State private var editing: EditTarget?
    @State private var deletion = PartyDeletion()

    struct EditTarget: Identifiable, Hashable { let id: String; let isNew: Bool }

    private var singleParty: Int? {
        guard store.overview != nil, store.role != .superAdmin, !store.hasPartyPass, store.parties.count == 1 else { return nil }
        return store.parties[0].eid
    }

    var body: some View {
        Group {
            if let eid = singleParty {
                OrganizerPartyView(eid: eid)
            } else {
                OrganizerScaffold(title: "Organizer", store: store) { rows }
            }
        }
        .navigationDestination(item: $editing) { target in
            PartyEditorView(store: editor, isNew: target.isNew,
                            draft: target.isNew ? PartyDraft() : (editor.draft(for: target.id) ?? PartyDraft()),
                            status: target.isNew ? "draft" : (editor.status(for: target.id) ?? "draft"),
                            everPublished: !target.isNew && store.parties.contains { $0.eventRef == target.id },
                            isSuperAdmin: store.role == .superAdmin)
                .hidesLivePayBar()
                // A pass holder's first save makes them the party's admin and uses the pass.
                .onDisappear { Task { await store.refresh(); await loadPages() } }
        }
        .orgConfirmDialog(deletion.prompt != nil, title: deletion.prompt?.title ?? "", message: deletion.prompt?.message,
                          confirmTitle: deletion.prompt?.confirmTitle ?? "", dismissTitle: "Keep party", loading: deletion.busy,
                          onConfirm: deleteParty, onDismiss: { deletion.dismiss() })
        .onAppear { Task { await loadPages() } }
        .onChange(of: store.role) { _, _ in Task { await loadPages() } }
    }

    private func deleteParty() {
        Task {
            _ = await deletion.confirm(cancel: { await editor.setStatus($0, "cancelled") }, delete: { await editor.tryDelete($0) })
            await store.refresh()
            _ = try? await PartyRepository.fetch()
        }
    }

    private func loadPages() async {
        guard store.role.isOrganizer else { return }
        await editor.loadPages()
    }

    @ViewBuilder private var rows: some View {
        if store.role == .superAdmin || store.canCreateParty || !store.editablePages(editor.pages).isEmpty {
            partyPages
        }
        if store.parties.isEmpty {
            RvEmptyState(symbol: "party.popper", title: "No parties yet",
                         message: store.hasPartyPass
                             ? "Use Create party to add yours. You can create one party with your pass."
                             : "Your parties show here once RAVERS.IN makes you an admin of one, or publishes a party you hosted.")
        } else {
            SectionHeader("Parties")
            ForEach(store.parties) { party in
                NavigationLink { OrganizerPartyView(eid: party.eid) } label: { PartyCard(party: party) }
                    .buttonStyle(RvPressStyle(scale: 0.98))
            }
        }
        NavigationLink { HostPartyView() } label: {
            HStack(spacing: RvSpace.s) {
                Image(systemName: "plus.circle.fill").foregroundStyle(Rv.red)
                Text("Host a Party").rvStyle(RvType.titleS).foregroundStyle(Rv.text)
                Spacer(minLength: 0)
                Text("Send a new party for review").rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted).lineLimit(1)
                ProfileChevron()
            }
            .padding(RvSpace.l)
            .background(RoundedRectangle(cornerRadius: RvRadius.m, style: .continuous).fill(Rv.surface))
            .overlay(RoundedRectangle(cornerRadius: RvRadius.m, style: .continuous).stroke(Rv.hairline))
        }
        .buttonStyle(RvPressStyle(scale: 0.98))
        .padding(.top, RvSpace.s)
    }

    /// "Create party" (super admins, pass holders) and the party pages the caller may edit, with status and Edit.
    @ViewBuilder private var partyPages: some View {
        SectionHeader("Party pages")
        if store.canCreateParty {
            RvButton("Create party", symbol: "plus", height: 48) { editing = EditTarget(id: UUID().uuidString, isNew: true) }
        }
        if let error = editor.listError { RvBanner(message: "Couldn't load the party pages. \(error)") }
        if editor.pages.isEmpty && editor.listError == nil && !editor.loadedOnce {
            RvLoader(barWidth: 3, height: 20).frame(maxWidth: .infinity).padding(RvSpace.l)
        }
        ForEach(store.editablePages(editor.pages)) { page in
            PageCard(page: page, onEdit: { editing = EditTarget(id: page.id, isNew: false) },
                     onDelete: store.role == .superAdmin ? {
                         deletion.ask(id: page.id, name: page.name,
                                      hasPaidPasses: (store.parties.first { $0.eventRef == page.id }?.expected ?? 0) > 0)
                     } : nil)
        }
    }

}

/// Super admin: give an organizer a one-time pass to create one party, and see every pass.
struct PartyPassesSection: View {
    @Environment(OrganizerStore.self) private var store
    @State private var email = ""
    @State private var message: String?
    @State private var messageIsError = false
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: RvSpace.m) {
            SectionHeader("Party passes")
            Text("Let an organizer create one party themselves. They can then edit and publish it; only you can cancel it.")
                .rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted)
            OrgField(label: "Organizer email", text: $email, placeholder: "name@example.com", keyboard: .emailAddress,
                     enabled: !busy, hint: "They need a RAVERS account with this email.")
                .onChange(of: email) { _, _ in message = nil }
            RvButton("Allow one party", enabled: !email.trimmingCharacters(in: .whitespaces).isEmpty,
                     loading: busy, symbol: "ticket", height: 48) { setPass(email, enabled: true) }
            if let message {
                Text(message).rvStyle(RvType.bodyS).foregroundStyle(messageIsError ? Rv.redText : Rv.success)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if let error = store.passesError { RvBanner(message: "Couldn't load the passes. \(error)") }
            if !store.passes.isEmpty {
                RvCard(padding: 0) {
                    ForEach(Array(store.passes.enumerated()), id: \.element.id) { i, pass in
                        if i > 0 { RvDivider() }
                        HStack(spacing: RvSpace.m) {
                            VStack(alignment: .leading, spacing: RvSpace.xxs) {
                                Text(pass.label).rvStyle(RvType.titleS).foregroundStyle(Rv.text).lineLimit(1)
                                Text(stateText(pass)).rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            if pass.state == .unused, let address = pass.email {
                                TextAction("Take back") { setPass(address, enabled: false) }
                            }
                        }
                        .padding(.vertical, RvSpace.m)
                    }
                    .padding(.horizontal, RvSpace.l).padding(.vertical, RvSpace.xs)
                }
            }
        }
    }

    private func stateText(_ pass: PartyPassRow) -> String {
        switch pass.state {
        case .unused: "Not used yet"
        case .used: "Created \(pass.usedPartyName ?? pass.usedParty ?? "a party")"
        case .revoked: "Taken back"
        }
    }

    private func setPass(_ address: String, enabled: Bool) {
        guard !busy else { return }
        busy = true
        message = nil
        Task {
            let problem = await store.setPass(email: address, enabled: enabled)
            busy = false
            messageIsError = problem != nil
            let trimmed = address.trimmingCharacters(in: .whitespaces)
            message = problem ?? (enabled ? "\(trimmed) can now create one party." : "Took back the pass of \(trimmed).")
            if problem == nil && enabled { email = "" }
        }
    }
}

private struct PageCard: View {
    let page: PartyPage
    let onEdit: () -> Void
    /// Super admins only. Inside the card, so it is clear which party it deletes.
    let onDelete: (() -> Void)?

    var body: some View {
        // The card opens the editor; Delete sits on top of its bottom edge as its own button.
        Button(action: onEdit) { card }
            .buttonStyle(RvPressStyle(scale: 0.98))
            .accessibilityHint("Edit this party")
            .overlay(alignment: .bottomLeading) {
                if let onDelete {
                    TextAction("Delete party", color: Rv.redText, action: onDelete)
                        .accessibilityLabel("Delete \(page.name)")
                        .padding(.leading, RvSpace.l).padding(.bottom, RvSpace.s)
                }
            }
    }

    private var card: some View {
        RvCard {
            HStack(alignment: onDelete == nil ? .center : .top, spacing: RvSpace.m) {
                VStack(alignment: .leading, spacing: RvSpace.xs) {
                    if let d = page.startsAt { Eyebrow(Fmt.dateBadge(d)) }
                    Text(page.name).rvStyle(RvType.titleM).foregroundStyle(Rv.text).lineLimit(2).multilineTextAlignment(.leading)
                    Text([page.venue, page.city].filter { !$0.isEmpty }.joined(separator: ", "))
                        .rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: RvSpace.s) {
                    RvChip(partyStatusLabel(page.status),
                           background: page.status == "published" ? Rv.red.opacity(0.18) : .white.opacity(0.10),
                           color: page.status == "cancelled" ? Rv.textMuted : Rv.text)
                    Text("Edit").rvStyle(RvType.label).foregroundStyle(Rv.redText)
                        .frame(minHeight: 32).padding(.horizontal, RvSpace.xs)
                }
            }
            if onDelete != nil { Color.clear.frame(height: RvSpace.touch - RvSpace.s) }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PartyCard: View {
    let party: PartyTotals
    var body: some View {
        RvCard {
            HStack(spacing: RvSpace.m) {
                VStack(alignment: .leading, spacing: RvSpace.xs) {
                    if let d = organizerPartyDate(party.startsAt) { Eyebrow(d) }
                    Text(party.name).rvStyle(RvType.titleM).foregroundStyle(Rv.text).lineLimit(2).multilineTextAlignment(.leading)
                    Text(plural(party.admins.filter(\.isPartyAdmin).count, "receiver", "receivers")
                         + " · \(party.admitted)" + (party.expected > 0 ? " / \(party.expected)" : "") + " inside")
                        .rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: RvSpace.xs) {
                    OrgTokenAmount(amount: party.total)
                    if party.status != "open" { RvChip(party.status) }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - One party

/// One party: header, TAKE PAYMENT, party total, the team ranked by takings, and what the caller may change.
struct OrganizerPartyView: View {
    let eid: Int
    @Environment(OrganizerStore.self) private var store
    @Environment(WalletStore.self) private var wallet
    @State private var email = ""
    @State private var message: String?
    @State private var messageIsError = false
    @State private var busy = false
    @State private var removing: AdminTotal?
    @State private var takingPayment = false
    @State private var checkingIn = false
    @State private var editor = PartyEditorStore()
    @State private var editingPage = false
    /// Why a "Can edit party" switch went back.
    @State private var editProblem: String?

    private var party: PartyTotals? { store.parties.first { $0.eid == eid } }

    var body: some View {
        OrganizerScaffold(title: party?.name ?? "Party", store: store) {
            if let party { content(party) } else {
                RvEmptyState(symbol: "party.popper", title: "Party not found", message: OrganizerMessages.forCode("NOT_FOUND"))
            }
        }
        .navigationDestination(isPresented: $takingPayment) {
            OrganizerTakePaymentView(eid: eid, partyName: party?.name).hidesLivePayBar()
        }
        .navigationDestination(isPresented: $checkingIn) {
            OrganizerCheckInView(eid: eid, partyName: party?.name).hidesLivePayBar()
        }
        .navigationDestination(isPresented: $editingPage) {
            if let ref = party?.eventRef {
                PartyEditorView(store: editor, isNew: false, draft: editor.draft(for: ref) ?? PartyDraft(),
                                status: editor.status(for: ref) ?? "draft", everPublished: true,
                                isSuperAdmin: store.role == .superAdmin)
                    .hidesLivePayBar()
                    .onDisappear { Task { await editor.loadPages() } }
            }
        }
        .task { await editor.loadPages() }
        .orgConfirmDialog(removing != nil, title: "Remove payment receiver?",
                          message: removing.map { "\($0.label) will no longer be able to take payments at \(party?.name ?? "this party")." },
                          confirmTitle: "Remove", loading: busy,
                          onConfirm: {
                              guard let address = removing?.email, !address.isEmpty else { removing = nil; return }
                              setAdmin(address, add: false) { removing = nil }
                          },
                          onDismiss: { if !busy { removing = nil } })
    }

    @ViewBuilder private func content(_ party: PartyTotals) -> some View {
        VStack(alignment: .leading, spacing: RvSpace.xs) {
            if let d = organizerPartyDate(party.startsAt) { Eyebrow(d) }
            Text(party.name).rvStyle(RvType.displayM).foregroundStyle(Rv.text).accessibilityAddTraits(.isHeader)
            if party.status != "open" { RvChip(party.status).padding(.top, RvSpace.xs) }
        }
        RvButton("Check in guests", symbol: "person.badge.plus") { checkingIn = true }
        if wallet.isEnabled {
            VStack(alignment: .leading, spacing: RvSpace.s) {
                RvButton("Take payment", variant: .secondary, enabled: party.status == "open", symbol: "qrcode") { takingPayment = true }
                if party.status != "open" {
                    Text("This party isn't taking payments.").rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted)
                }
            }
        }
        if store.role.canEdit(party) {
            NavigationLink {
                PartySalesView(eid: eid, partyName: party.name, startsAt: party.startsAt.flatMap(PartyRow.date)).hidesLivePayBar()
            } label: {
                RvFeatureRow(symbol: "ticket", title: "Ticket sales", body: "Tickets by day, by pass and the latest orders", opens: true)
            }
            .buttonStyle(RvPressStyle(scale: 0.98))
            if editor.rows[party.eventRef] != nil {
                RvButton("Edit party page", symbol: "pencil", height: 48) { editingPage = true }
            }
        }
        RvCard {
            Eyebrow("Party total")
            OrgTokenAmount(amount: party.total, numberStyle: RvType.displayL).padding(.top, RvSpace.s)
        }
        .accessibilityElement(children: .combine)
        RvCard {
            Eyebrow("People inside")
            Text("\(party.admitted)" + (party.expected > 0 ? " / \(party.expected)" : ""))
                .rvStyle(RvType.displayL).foregroundStyle(Rv.text).padding(.top, RvSpace.s)
            let throughTeam = party.admins.reduce(0) { $0 + $1.checkedIn }
            Text(party.expected > 0
                 ? "Checked in at the door, of \(party.expected) on paid passes. \(throughTeam) let in by the team below."
                 : "No paid passes yet.")
                .rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted)
        }
        .accessibilityElement(children: .combine)
        let manage = store.role.canManageTeam(party)
        // The organizer doesn't count toward the 4.
        let receivers = party.admins.filter { $0.isPartyAdmin && !$0.isOrganizer }.count
        let full = receivers >= OrganizerStore.maxReceivers
        HStack(spacing: RvSpace.s) {
            SectionHeader("Payment receivers")
            RvChip("\(receivers) of \(OrganizerStore.maxReceivers)", background: full ? Rv.red.opacity(0.18) : .white.opacity(0.10))
        }
        Text("The people who take payments and let guests in. Each shows what they received and how many payments.")
            .rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted)
        if party.admins.isEmpty {
            Text("No payment receivers yet.").rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted)
        } else {
            RvCard(padding: 0) {
                ForEach(Array(party.admins.enumerated()), id: \.element.id) { i, admin in
                    if i > 0 { RvDivider() }
                    let you = admin.userId.lowercased() == store.userID
                    AdminRow(rank: i + 1, admin: admin, you: you,
                             edit: EditControl(admin, manage: manage),
                             canEdit: Binding(get: { store.canEditShown(eid: eid, admin) }, set: { setCanEdit(admin, $0) }),
                             savingEdit: store.savingEdit(eid: eid, userID: admin.userId),
                             onRemove: canRemoveAdmin(admin, manage: manage, you: you, superAdmin: store.role == .superAdmin)
                                 ? { removing = admin } : nil)
                }
                .padding(.horizontal, RvSpace.l).padding(.vertical, RvSpace.xs)
            }
        }
        if let editProblem {
            Text(editProblem).rvStyle(RvType.bodyS).foregroundStyle(Rv.redText).accessibilityAddTraits(.updatesFrequently)
        }
        if manage {
            VStack(alignment: .leading, spacing: RvSpace.m) {
                SectionHeader("Add a payment receiver")
                OrgField(label: "Email", text: $email, placeholder: "name@example.com", keyboard: .emailAddress,
                         enabled: !busy && !full,
                         hint: full ? "This party has \(OrganizerStore.maxReceivers) payment receivers, the most allowed. Remove one to add someone else."
                                    : "They need a RAVERS account with this email. They can check in guests and take payments. Turn on Can edit party to let them change it too.")
                    .onChange(of: email) { _, _ in message = nil }
                RvButton("Add receiver", enabled: !full && !email.trimmingCharacters(in: .whitespaces).isEmpty,
                         loading: busy && removing == nil, symbol: "person.badge.plus", height: 48) {
                    setAdmin(email, add: true)
                }
            }
        }
        if let message {
            Text(message).rvStyle(RvType.bodyS).foregroundStyle(messageIsError ? Rv.redText : Rv.success)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    private func setCanEdit(_ admin: AdminTotal, _ on: Bool) {
        editProblem = nil
        Task { editProblem = await store.setCanEdit(eid: eid, userID: admin.userId, on: on) }
    }

    private func setAdmin(_ address: String, add: Bool, onDone: @escaping () -> Void = {}) {
        guard !busy else { return }
        busy = true
        message = nil
        Task {
            let problem = await store.setAdmin(eid: eid, email: address, add: add)
            busy = false
            messageIsError = problem != nil
            let trimmed = address.trimmingCharacters(in: .whitespaces)
            message = problem ?? (add ? "Added \(trimmed)." : "Removed \(trimmed).")
            if problem == nil && add { email = "" }
            onDone()
        }
    }
}

private struct AdminRow: View {
    let rank: Int
    let admin: AdminTotal
    let you: Bool
    let edit: EditControl
    @Binding var canEdit: Bool
    let savingEdit: Bool
    let onRemove: (() -> Void)?

    private var former: Bool { !admin.isPartyAdmin && !you }
    private var last: String? {
        admin.lastAt.flatMap { PartyRow.date($0) }.map { "last " + $0.formatted(date: .omitted, time: .shortened) }
    }
    private var payments: String { plural(admin.receipts, "payment", "payments") }
    private var entries: String { admin.checkedIn == 1 ? "1 entry" : "\(admin.checkedIn) entries" }

    var body: some View {
        VStack(alignment: .leading, spacing: RvSpace.s) {
            who
            if edit == .toggle {
                Toggle(isOn: $canEdit) { Text("Can edit party").rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted) }
                    .tint(Rv.red)
                    .disabled(savingEdit)
                    .frame(minHeight: RvSpace.touch)
                    .accessibilityLabel("\(admin.label) can edit party")
            }
        }
        .padding(.vertical, RvSpace.m)
    }

    private var who: some View {
        HStack(spacing: RvSpace.m) {
            HStack(spacing: RvSpace.m) {
                Text(String(format: "%02d", rank)).rvStyle(RvType.mono).foregroundStyle(Rv.textDim)
                VStack(alignment: .leading, spacing: RvSpace.xxs) {
                    HStack(spacing: RvSpace.s) {
                        Text(admin.label).rvStyle(RvType.titleS).foregroundStyle(Rv.text).lineLimit(1)
                        if you { RvChip("You") }
                        if admin.isOrganizer { RvChip("Organizer", color: Rv.textMuted) }
                        if edit == .tag { RvChip("Can edit", color: Rv.textMuted) }
                        if former { RvChip("Former", color: Rv.textMuted) }
                    }
                    Text([entries, payments, last].compactMap { $0 }.joined(separator: " · "))
                        .rvStyle(RvType.bodyS).foregroundStyle(Rv.textMuted).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                OrgTokenAmount(amount: admin.total)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([ "Number \(rank)", admin.label, you ? "you" : nil, admin.isOrganizer ? "organizer" : nil, edit == .tag ? "can edit" : nil, former ? "former admin" : nil,
                                  OrgTokens.label(admin.total), payments, "let in \(entries)", last ].compactMap { $0 }.joined(separator: ", "))
            if let onRemove {
                CircleIconButton("trash", label: "Remove \(admin.label)", size: 32, iconSize: 16, action: onRemove)
            }
        }
    }
}
