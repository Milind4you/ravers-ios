# iOS vs Android parity checklist

Reference app: Android (`~/Desktop/RAVERS-app-source`, design direction 2b, see its `docs/design-system-2b.md`).
Goal: iOS looks and works the same. Tick each line when the iOS screen matches Android on the simulator.

## Shell and design system
- [ ] Tokens: `Rv` colours, `RvType`, `RvSpace`, `RvRadius` from Android `core/theme/Theme.kt` (iOS: `Core/Theme`, `Core/Kit/RvKit.swift`)
- [ ] Fonts: Bricolage Grotesque + Geist + Geist Mono (iOS has bricolage, geist; add geist_mono)
- [ ] Shared components from Android `core/components/` (Buttons, Cards, Components, Brand2b, Containers, Controls, States, Ticket, Pickers, Signal)
- [ ] Bottom bar: floating icon-only capsule with waterline animation (`app/FluidTabBar.kt`, `Waterline.kt`). iOS uses system `TabView`.
- [ ] Tab order Partner, Party, Shop, Vault, Profile; **Party is the launch tab** (iOS launches on Home and calls it "Home")
- [ ] Guest mode (`app/Guest.kt`): Party and Shop open without sign-in, everything else asks to sign in and resumes after. iOS forces sign-in first.
- [ ] Closing sign-off block on Party, Partner, Shop; "Bring your crew" share card on Community

## Screens on both (restyle iOS to 2b, copy Android text)
Party: PartyView, EventDetailView (Night/Venue/Passes/Group tabs), CityPickerView, StageView, ZoneSheet, VenueSection, PassQrSheet
Partner: PartnerView, PartnerLockedView, MatchesInboxView, ChatView, ReportSheet, EventChatView
Shop: HomeView, ProductDetailView, WishlistView, OrderConfirmedView
Vault: VaultView, WalletVaultSection
Profile: ProfileView, EditProfileView, AccountSettingsView, HelpSupportView, DjApplyView, PaymentsScreen, PaymentPreferenceEditor, AddressView, PlanEditor
Community: RidesView, ExtraTicketsView, CrewsView, GroupChatView
Checkout: CheckoutFlowView, TicketCheckoutFlowView, PaymentView, PaymentQrScreen, BookingSavedView, SellTicketSheet
Organizer: OrganizerView, OrganizerPartyView, PartyEditorView
Auth: EmailLoginView, AgeGateView, LoadingScreen

## On Android, missing on iOS (port)
- [ ] AI planner with bunny (`features/planner/*`, `core/components/RaveBunny3d.kt`)
- [ ] Party search (`PartySearchView`)
- [ ] 3D venue preview (`features/party/VenuePreview.kt`, `VenueScene.kt`, `StageCamera.kt`, web assets in `app/src/main/assets/venue`)
- [ ] Community: Lost & Found, compose post sheet, post menu, hidden posts, join group by code, friend group view and sheet, invite sheet
- [ ] Door pass screen (`DoorPassScreen`, `DoorPassPage`)
- [ ] Vault empty screen
- [ ] Checkout extras: pass GST, pending payment recheck, phone prompt, plain errors, token option, charge screen, payment done view
- [ ] Wallet: admin receive, live pay bar, top up screen, load tokens sheet, wallet auth
- [ ] Organizer: check-in view, payment alerts, sales view, refund dialog, register till, organizers section
- [ ] Till: till screen and QR scanner as on Android
- [ ] Profile: Host a rave (Android `HostRaveView`; iOS has `HostPartyView`, compare and align)

## On iOS only (kept for now, owner may drop)
- Nearby Partner (`Features/Partner/Nearby`), MatchMomentView
- Rave Token phone-to-phone transfer (`Features/Tokens`)
- Host party requests and earnings, Organizers list, organizer profile, leaderboard, artist pages
- Onboarding pages, party map and pins
- Offline groups (`Features/Groups`): to be replaced by the BitChat mesh shared with Android
