import Foundation
import Testing
@testable import Ravers_ios

/// Who may edit a party and choose who else can (202612230038). The same cases as Android PartyRightsTest.
@MainActor
struct PartyRightsTests {
    private static func json(role: String = "admin", edit: Bool = false, manage: Bool = false, rohanEdits: Bool = false) -> String {
        """
        {"ok":true,"role":"\(role)","parties":[{"eid":1,"event_ref":"part","name":"Part","status":"open",
          "can_edit":\(edit),"can_manage":\(manage),"admins":[
            {"user_id":"u1","email":"asha@x.y","is_party_admin":true,"can_edit":true,"is_organizer":true},
            {"user_id":"u2","email":"rohan@x.y","is_party_admin":true,"can_edit":\(rohanEdits),"is_organizer":false},
            {"user_id":"u3","email":"left@x.y","is_party_admin":false,"total":200}]}]}
        """
    }
    private static func overview(_ json: String) -> OrganizerOverview {
        try! JSONDecoder().decode(OrganizerOverview.self, from: Data(json.utf8))
    }
    private static func party(edit: Bool = false, manage: Bool = false) -> PartyTotals { overview(json(edit: edit, manage: manage)).parties![0] }
    private static func reply(_ ok: Bool, _ code: String? = nil) -> RPCReply { RPCReply(ok: ok, code: code, field: nil, index: nil, id: nil, status: nil) }

    @Test func eachRoleGetsItsOwnButtons() {
        // super admin, organizer, member with editing on, member with editing off
        let cases: [(WalletRole, PartyTotals, Bool, Bool)] = [
            (.superAdmin, Self.party(edit: true, manage: true), true, true),
            (.admin, Self.party(edit: true, manage: true), true, true),
            (.admin, Self.party(edit: true), true, false),
            (.admin, Self.party(), false, false),
            (.user, Self.party(edit: true, manage: true), false, false),
        ]
        for (role, p, edit, manage) in cases {
            #expect(role.canEdit(p) == edit)
            #expect(role.canManageTeam(p) == manage)
        }
    }

    @Test func aServerWithoutTheRuleMeansNoForAdminsAndYesForSuperAdmins() {
        let old = Self.overview(#"{"ok":true,"role":"admin","parties":[{"eid":1,"event_ref":"part","name":"Part","status":"open","admins":[{"user_id":"u2","email":"r@x.y","is_party_admin":true}]}]}"#).parties![0]
        #expect(!WalletRole.admin.canEdit(old) && !WalletRole.admin.canManageTeam(old))
        #expect(WalletRole.superAdmin.canEdit(old) && WalletRole.superAdmin.canManageTeam(old))
        #expect(!old.admins[0].canEdit && !old.admins[0].isOrganizer)
    }

    @Test func theToggleIsForManagersAndNeverOnTheOrganizer() {
        var people = Self.party().admins
        #expect(EditControl(people[1], manage: true) == .toggle)
        #expect(EditControl(people[1], manage: false) == .none)
        people[1].canEdit = true
        #expect(EditControl(people[1], manage: false) == .tag)
        for manage in [true, false] {
            #expect(EditControl(people[0], manage: manage) == .none)
            #expect(EditControl(people[2], manage: manage) == .none) // took payments but left the team
        }
    }

    @Test func onlyASuperAdminRemovesTheOrganizer() {
        let people = Self.party().admins
        #expect(!canRemoveAdmin(people[0], manage: true, you: false, superAdmin: false))
        #expect(canRemoveAdmin(people[0], manage: true, you: false, superAdmin: true))
        #expect(!canRemoveAdmin(people[0], manage: true, you: true, superAdmin: true))
        #expect(canRemoveAdmin(people[1], manage: true, you: false, superAdmin: false))
        #expect(!canRemoveAdmin(people[1], manage: false, you: false, superAdmin: false))
        #expect(!canRemoveAdmin(people[2], manage: true, you: false, superAdmin: true))
    }

    // -- the switch --

    /// A server whose answers can be held back.
    @MainActor private final class Server {
        var overview = PartyRightsTests.overview(PartyRightsTests.json(edit: true, manage: true))
        var overviewFails = false
        var answer: RPCReply? = PartyRightsTests.reply(true)
        var sent: [String] = []
        var holdSave = false, holdOverview = false
        private(set) var saves: [CheckedContinuation<Void, Never>] = [], loads: [CheckedContinuation<Void, Never>] = []

        func load() async throws -> OrganizerOverview {
            let now = overview, fails = overviewFails
            if holdOverview { await withCheckedContinuation { loads.append($0) } }
            if fails { throw URLError(.notConnectedToInternet) }
            return now
        }
        func save(_ eid: Int, _ user: String, _ on: Bool) async throws -> RPCReply {
            sent.append("\(eid) \(user) \(on)")
            if holdSave { await withCheckedContinuation { saves.append($0) } }
            guard let answer else { throw URLError(.notConnectedToInternet) }
            return answer
        }
        func letSavesGo() { holdSave = false; saves.forEach { $0.resume() }; saves = [] }
        func letLoadsGo() { loads.forEach { $0.resume() }; loads = [] }
    }
    private func store(_ s: Server) async -> OrganizerStore {
        let store = OrganizerStore(loadOverview: s.load, sendCanEdit: s.save)
        await store.refresh()
        return store
    }
    private func rohan(_ store: OrganizerStore) -> AdminTotal { store.parties[0].admins[1] }
    private func wait(_ done: () -> Bool) async { for _ in 0..<1_000 where !done() { await Task.yield() } }

    @Test func pagesNeedTheRight() async {
        let s = Server()
        s.overview = Self.overview(Self.json())
        let store = await store(s)
        #expect(!store.canEditPage("part"))
        s.overview = Self.overview(Self.json(edit: true))
        await store.refresh()
        #expect(store.canEditPage("part") && !store.canEditPage("other"))
    }

    @Test func turningItOnIsSentAndStaysEvenWhenTheReloadFails() async {
        let s = Server(), store = await store(s)
        s.overviewFails = true
        #expect(await store.setCanEdit(eid: 1, userID: "u2", on: true) == nil)
        #expect(s.sent == ["1 u2 true"])
        #expect(store.canEditShown(eid: 1, rohan(store)) && !store.savingEdit(eid: 1, userID: "U2"))
    }

    @Test func aRefusalGoesBackAndSaysWhy() async {
        let s = Server(), store = await store(s)
        for (code, text) in [("NOT_FOUND", "That person isn't on the team any more."),
                             ("NOT_ADMIN", "Only the organizer or a RAVERS.IN super admin can choose who edits this party.")] {
            s.answer = Self.reply(false, code)
            #expect(await store.setCanEdit(eid: 1, userID: "u2", on: true) == text)
            #expect(!store.canEditShown(eid: 1, rohan(store)) && !store.savingEdit(eid: 1, userID: "u2"))
        }
        s.answer = nil
        #expect(await store.setCanEdit(eid: 1, userID: "u2", on: true) != nil)
        #expect(!store.canEditShown(eid: 1, rohan(store)))
    }

    @Test func aRefreshDuringASaveKeepsTheNewValueAndASecondTapIsIgnored() async {
        let s = Server(), store = await store(s)
        s.holdSave = true
        let save = Task { await store.setCanEdit(eid: 1, userID: "u2", on: true) }
        await wait { !s.saves.isEmpty }
        #expect(store.savingEdit(eid: 1, userID: "u2"))
        await store.refresh() // still the old answer
        #expect(store.canEditShown(eid: 1, rohan(store)))
        #expect(await store.setCanEdit(eid: 1, userID: "u2", on: false) == nil)
        #expect(s.sent.count == 1)
        s.overview = Self.overview(Self.json(edit: true, manage: true, rohanEdits: true))
        s.letSavesGo()
        #expect(await save.value == nil)
        #expect(store.canEditShown(eid: 1, rohan(store)))
    }

    @Test func anAnswerAskedForBeforeTheSaveDoesNotFlipItBack() async {
        let s = Server(), store = await store(s)
        s.holdOverview = true
        let poll = Task { await store.refresh() } // answers with the old value, late
        await wait { !s.loads.isEmpty }
        s.holdOverview = false
        s.overview = Self.overview(Self.json(edit: true, manage: true, rohanEdits: true))
        #expect(await store.setCanEdit(eid: 1, userID: "u2", on: true) == nil)
        s.letLoadsGo()
        await poll.value
        #expect(store.canEditShown(eid: 1, rohan(store)))
    }
}
