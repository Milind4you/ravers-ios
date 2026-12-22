//
//  GuestGate.swift
//  Guest mode, as on Android (app/Guest.kt): Party and Shop open to everyone; anything that holds
//  something of your own asks for a sign-in first.
//

import SwiftUI

/// The user id of the signed-out session. Real ids are random UUIDs, so this never clashes.
let guestUserID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

@MainActor @Observable
final class GuestGate {
    /// True while the sign-in screen is up.
    private(set) var asked = false

    /// Shows the sign-in screen.
    func ask() { asked = true }

    /// "Close" on the sign-in screen: stay signed out.
    func dismiss() { asked = false }
}

extension EnvironmentValues {
    /// Set only while signed out. Screens that need an account call `guestGate?.ask()`.
    @Entry var guestGate: GuestGate? = nil
}
