import Foundation

// What the caller may do at one party (202612230038, Android PartyRights.kt). The server decides and checks again
// on every change; the app only hides what it would refuse. A server without these answers means no for admins
// and yes for super admins.

extension WalletRole {
    /// Edit and publish the party and see its ticket sales: super admins, the organizer, and members they let edit.
    func canEdit(_ party: PartyTotals) -> Bool { self == .superAdmin || (self == .admin && party.canEdit) }

    /// Add and remove team members and choose who can edit: super admins and the organizer.
    func canManageTeam(_ party: PartyTotals) -> Bool { self == .superAdmin || (self == .admin && party.canManage) }
}

/// What a team row shows about editing.
enum EditControl {
    case none, tag, toggle

    /// The organizer always edits, and somebody who has left the team never does: neither row has anything to show.
    init(_ admin: AdminTotal, manage: Bool) {
        if !admin.isPartyAdmin || admin.isOrganizer { self = .none }
        else if manage { self = .toggle }
        else { self = admin.canEdit ? .tag : .none }
    }
}

/// Remove is offered to people who can manage the team, on current members other than themself. The organizer can
/// be removed only by a super admin.
func canRemoveAdmin(_ admin: AdminTotal, manage: Bool, you: Bool, superAdmin: Bool) -> Bool {
    manage && admin.isPartyAdmin && admin.email?.isEmpty == false && !you && (superAdmin || !admin.isOrganizer)
}
