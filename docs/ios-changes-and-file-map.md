# RAVERS iOS: changes, differences from Android, and file map

Updated 22 Dec 2026.

- iOS project folder: `/Users/milindsharma/Desktop/RAVERS-ios`, git branch `parity-2b`. Nothing is committed.
- Android reference app: `/Users/milindsharma/Desktop/RAVERS-app-source` (no files changed there).
- Open in Xcode: `/Users/milindsharma/Desktop/RAVERS-ios/Ravers-ios.xcodeproj`.
- Both apps use the same Supabase backend.

## 1. What changed on iOS

**Look (2b restyle, matching Android)**
- Design tokens, fonts (Bricolage Grotesque, Geist, Geist Mono) and shared components: `Ravers-ios/Core/Kit/RvKit.swift`, `Core/Theme`, `Core/Components`.
- Floating capsule bottom bar with icons and labels, Party as the launch tab, and tabs in the order Partner, Party, Shop, Vault, Profile: `Tabs/RvTabBar.swift`, `Tabs/MainTabView.swift`.
- The bottom bar hides on pushed screens and comes back on each tab's first screen, as on Android.
- Restyled screens: Party feed and party detail, city picker, search, map, artist pages, Shop, product detail, wishlist, Vault (passes, orders, cart, Rave Tokens), Profile and its settings, Community, Rides, Extra tickets, Crews, Offline groups, Checkout, Wallet, Organizer, Till, sign-in and age gate, onboarding.
- New Party deck and Vault pass cards: `Features/Party/Views/PartyDeck.swift`, `Features/Vault/VaultTickets2b.swift`.
- Closing sign-off block and "Bring your crew" share card. The share card now opens the system share sheet.
- Text was copied from Android, and "Add to vault" now reads "Add to cart".

**Partner tab**
- One Community tab now combines the Android and iOS features: the promise card, Offline Groups, the feature tiles, Your groups, the board with categories and posts, the share card and the sign-off. Files: `Features/Community/CommunityHubView.swift`, `Features/Partner/PartnerView.swift`.

**Sign-in**
- Guest gate: `App/GuestGate.swift`.
- The email placeholder no longer shows as a blue link.
- Why sign-in failed before: builds were unsigned, so the session could not be saved in the Keychain. Builds are now signed for the simulator with a local signature, and sign-in works.

**AI party planner and 3D Rave bunny (new, ported from Android)**
- Folder `Features/Planner/`:
  - `PlannerIntent.swift`: the on-phone intent model and its training phrases.
  - `PlannerSlots.swift`: reads city, music, dates, budget and clothes from a message.
  - `PlannerBrain.swift`: picks parties, outfits and crews, and writes the answer.
  - `PlannerStore.swift`: the chat, starter questions, and hiding the button on scroll.
  - `PlannerVoice.swift`: speech in and speech out.
  - `PlannerHost.swift`: the button and the panel.
  - `RaveBunnyView.swift`: the bunny's movement and drawing.
  - `RaveBunny.metal`: the 3D shader.
- The bunny sits at the top right of Party, Shop and Vault.
- Microphone and speech permission texts were added to `Ravers-ios-Info.plist`.
- Xcode's Metal toolchain was downloaded so the shader builds.

**Launch set (22 Dec 2026)**
- GST in pass checkout, the phone number prompt, payment recheck and the second load block: `Features/Checkout/PhonePrompt.swift`, `Features/Checkout/PendingPayments.swift`, `GatewayCheckout.swift`, `TicketCheckoutFlowView.swift`, `Features/Wallet/`.
- Group invite links: `App/DeepLinks.swift`, `Features/Groups/JoinInviteView.swift`.
- Reporting, hiding and restoring posts: `Features/Community/PostModeration.swift`.
- Tests: `Raverse-iosTests/PaymentTests.swift`, `Raverse-iosTests/InviteAndModerationTests.swift`.

**New images:** `Assets.xcassets/img_night_booth`, `img_night_coast`, `img_night_rooftop`, `img_party_2`.

**Docs:** `docs/parity.md` (the checklist).

## 2. Still different between Android and iOS

**On Android, not yet on iOS**
- Organizer payment alerts and the sales view.
- 3D venue scene: Android loads a web scene from `app/src/main/assets/venue`. iOS has its own venue map and stage view (`Features/Party/Views/Event/VenuePreview.swift`), and the two are not checked as identical.
- Bottom bar "waterline" animation: iOS has the capsule bar without the waterline effect.
- BitChat Bluetooth mesh for offline groups: built on Android only. iOS still uses its older Bluetooth and Multipeer transport (`Features/Groups`).
- The merged Community tab exists only on iOS so far. Android still has the old layout.

**On iOS, not on Android (kept for now)**
- Nearby Partner (`Features/Partner/Nearby`) and the match moment screen.
- Rave Token phone-to-phone transfer (`Features/Tokens`).
- Host party requests and earnings, Organizers list, artist pages, leaderboard.
- Onboarding pages, party map and pins.
- Offline groups over Bluetooth and Multipeer (`Features/Groups`).

**Not checked yet on iOS**
- The planner's voice input, and the bunny on Shop and Vault.
- Signed-in Community board, groups and the "Your pass" tag.
- Real payments, QR scanning on a device, and Bluetooth between real phones.
- Unit tests now run: 136 pass. For the latest state of every feature see `docs/status-report.md`.

## 3. Every file in the iOS app

All paths start at `/Users/milindsharma/Desktop/RAVERS-ios/`. Marks: **new** = added in this work, **changed** = edited in this work, no mark = unchanged. Image sets list the folder only.



### `Ravers-ios/`

- `PrivacyInfo.xcprivacy`
- `README.md`
- `Raverse_iosApp.swift`

### `Ravers-ios/App/`

- `GuestGate.swift` **new**
- `RootView.swift` **changed**

### `Ravers-ios/Core/Components/`

- `EventCard.swift`
- `PartnerKeyTag.swift`
- `PrimaryButton.swift` **changed**
- `ProductCard.swift`
- `SaveButton.swift` **changed**

### `Ravers-ios/Core/Kit/`

- `Doorlight.swift` **changed**
- `JailbreakDetector.swift`
- `RvKit.swift` **changed**

### `Ravers-ios/Core/Models/`

- `Event.swift`
- `Pass.swift`
- `PaymentMethod.swift`
- `Product.swift`
- `UserProfile.swift`

### `Ravers-ios/Core/Supabase/`

- `PinnedSession.swift`
- `Secrets.example.xcconfig`
- `SupabaseManager.swift`

### `Ravers-ios/Core/Theme/`

- `AnimatedGradientBackground.swift`
- `Color+Theme.swift`
- `Font+Theme.swift`
- `Gradients.swift`

### `Ravers-ios/Core/Wallet/`

- `WalletProtocol.swift`
- `WalletService.swift`

### `Ravers-ios/Features/Auth/`

- `AgeGate.swift` **changed**
- `AuthViewModel.swift`
- `SignalBloomBackground.swift`

### `Ravers-ios/Features/Auth/Views/`

- `EmailLoginView.swift` **changed**
- `OTPTextField.swift` **changed**

### `Ravers-ios/Features/Checkout/`

- `CheckoutFlowView.swift` **changed**
- `CheckoutKit.swift` **changed**
- `GatewayCheckout.swift` **changed**
- `PaymentMethodFields.swift` **changed**
- `PaymentMethodStore.swift`
- `TicketCheckoutFlowView.swift` **changed**

### `Ravers-ios/Features/Community/`

- `CommunityHubView.swift` **changed**
- `CommunityKit.swift` **changed**
- `CommunityService.swift`
- `CrewsView.swift` **changed**
- `EventCommunity.swift` **changed**
- `ExtraTicketsView.swift` **changed**
- `PostFeedView.swift`
- `RidesView.swift` **changed**

### `Ravers-ios/Features/Groups/`

- `OfflineGroupProtocol.swift` (messages shared with Android: sealing and checks)
- `OfflineGroups.swift` (group keys)
- `OfflineMesh.swift` (packets, relaying)
- `OfflineMeshBluetooth.swift` (its Bluetooth radio)
- `SquadBluetooth.swift`
- `SquadChatView.swift` **changed**
- `SquadLocator.swift`
- `SquadMesh.swift`
- `SquadModels.swift`
- `SquadService.swift`
- `SquadStore.swift`
- `SquadsHomeView.swift` **changed**

### `Ravers-ios/Features/Home/`

- `HomeKit.swift` **changed**
- `HomeViewModel.swift`

### `Ravers-ios/Features/Home/Media/`

- `sin1.jpg`
- `sin1_loop.mp4`

### `Ravers-ios/Features/Home/Views/`

- `HomeView.swift` **changed**
- `ProductDetailView.swift` **changed**

### `Ravers-ios/Features/Loading/`

- `IntroVideoGate.swift`
- `LoadingScreen.swift`

### `Ravers-ios/Features/Match/`

- `ChatOutbox.swift`
- `ChatView.swift`
- `EventChatStore.swift`
- `EventChatView.swift` **changed**
- `MatchModels.swift`
- `MatchStore.swift`
- `MatchesInboxView.swift` **changed**
- `RaverPortrait.swift`
- `ReportSheet.swift`
- `SocialChatKit.swift` **changed**

### `Ravers-ios/Features/Onboarding/`

- `OnboardingView.swift` **changed**

### `Ravers-ios/Features/Organizer/`

- `HostPartyEarningsView.swift` **changed**
- `HostPartyKit.swift` **changed**
- `HostPartyQueueSection.swift` **changed**
- `HostPartyView.swift` **changed**
- `OrganizerCheckInView.swift` **changed**
- `OrganizerKit.swift` **changed**
- `OrganizerStore.swift`
- `OrganizerTakePaymentView.swift` **changed**
- `OrganizerView.swift` **changed**
- `OrganizersView.swift` **changed**
- `PartyEditorStore.swift`
- `PartyEditorView.swift` **changed**
- `VenueEditing.swift` **changed**
- `VenueEditorView.swift` **changed**

### `Ravers-ios/Features/Partner/`

- `MatchMomentView.swift` **changed**
- `PartnerLockedView.swift` **changed**
- `PartnerView.swift` **changed**
- `PartnerViewModel.swift`

### `Ravers-ios/Features/Partner/Nearby/`

- `NearbyIdentity.swift` **changed**
- `NearbyPartnerSection.swift` **changed**
- `NearbyPartnerService.swift`

### `Ravers-ios/Features/Party/`

- `ArtistCatalog.swift`
- `CityCatalog.swift`
- `CityLocator.swift`
- `PartyBookmarks.swift`
- `PartyRepository.swift`
- `PartyViewModel.swift`
- `VenueLocator.swift`

### `Ravers-ios/Features/Party/Views/`

- `ArtistProfileView.swift` **changed**
- `ArtistViews.swift` **changed**
- `CityPickerView.swift` **changed**
- `EventDetailView.swift` **changed**
- `PartyDeck.swift` **new**
- `PartyDesign.swift` **changed**
- `PartyMapView.swift` **changed**
- `PartySearch.swift` **changed**
- `PartyView.swift` **changed**

### `Ravers-ios/Features/Party/Views/Event/`

- `EventPageKit.swift`
- `VenuePlan.swift`
- `VenuePreview.swift` **changed**

### `Ravers-ios/Features/Planner/`

- `PlannerBrain.swift` **new**
- `PlannerHost.swift` **new**
- `PlannerIntent.swift` **new**
- `PlannerSlots.swift` **new**
- `PlannerStore.swift` **new**
- `PlannerVoice.swift` **new**
- `RaveBunny.metal` **new**
- `RaveBunnyView.swift` **new**

### `Ravers-ios/Features/Profile/`

- `AccountSettingsView.swift` **changed**
- `DjApplicationService.swift`
- `DjApplyView.swift` **changed**
- `EditProfileView.swift` **changed**
- `HelpSupportView.swift` **changed**
- `ProfileKit.swift` **changed**
- `ProfileView.swift` **changed**
- `ProfileViewModel.swift`

### `Ravers-ios/Features/Till/`

- `TillStore.swift`
- `TillView.swift` **changed**

### `Ravers-ios/Features/Tokens/`

- `CashfreeCheckout.swift`
- `TokenCrypto.swift`
- `TokenDemoWalletService.swift`
- `TokenJournalStore.swift`
- `TokenModels.swift`
- `TokenNearbyTransport.swift`
- `TokenQRCodeRaster.swift`
- `TokenQRScanner.swift`
- `TokenTransferViews.swift` **changed**
- `TokenWalletStore.swift`

### `Ravers-ios/Features/Vault/`

- `RaveTokensIntro.swift` **changed**
- `RaveTokensVaultSection.swift` **changed**
- `TokenWalletView.swift` **changed**
- `VaultRvParts.swift` **changed**
- `VaultStore.swift`
- `VaultTickets2b.swift` **new**
- `VaultView.swift` **changed**
- `VaultViewModel.swift`

### `Ravers-ios/Features/Wallet/`

- `TokenSurfaces.swift` **changed**
- `WalletStore.swift`
- `WalletViews.swift` **changed**

### `Ravers-ios/Features/Wishlist/`

- `WishlistStore.swift`
- `WishlistView.swift` **changed**

### `Ravers-ios/Resources/`

- `ravers_intro.mp4`

### `Ravers-ios/Resources/Fonts/`

- `.gitkeep`
- `bricolage.ttf`
- `geist.ttf`
- `geist_mono.ttf` **new**
- `instrument_serif_italic.ttf`

### `Ravers-ios/Services/`

- `AuthService.swift`
- `CommerceService.swift`
- `HostPartyService.swift`
- `PaymentMethodService.swift`
- `ProfileService.swift`
- `PurchaseHistoryCache.swift`
- `SocialService.swift`

### `Ravers-ios/Tabs/`

- `MainTabView.swift` **changed**
- `RvTabBar.swift` **new**

### `Ravers-ios/archive (2)/`

- `hf_20260801_104432_5fb80369-c7e9-40c9-a512-014d25a55733.png`
- `hf_20260801_104432_ec451f7f-6827-4ff9-83a1-9de3297c0e2e.png`
- `hf_20260801_104433_26013dbe-10fa-4f7b-af75-fe0dc848cb61.png`
- `hf_20260801_104433_af9f722e-074c-4c4c-840b-7528f16fb506.png`
- `hf_20260801_104433_ba24ecde-49cc-49df-93b9-2e5e6326ec07.png`
- `hf_20260801_104433_d44a8777-d0d5-47fc-8f38-2378b4729bc3.png`

### `Raverse-iosTests/`

- `CommerceTests.swift`
- `CommunityTests.swift`
- `HostPartyTests.swift`
- `MatchPersistenceTests.swift`
- `NearbyPartnerTests.swift`
- `PaymentPreferenceTests.swift`
- `Raverse_iosTests.swift`
- `SecurityTests.swift`
- `SocialTests.swift`
- `SquadTests.swift`

### `Raverse-iosUITests/`

- `Raverse_iosUITests.swift`
- `Raverse_iosUITestsLaunchTests.swift`

### `docs/`

- `BACKEND.md`
- `COMMERCE_SETUP.md`
- `EMAIL_LOGIN_SETUP.md`
- `EMAIL_OTP_SETUP.md`
- `GLOBAL_TOKENS.md`
- `PAYMENT_PREFERENCES_SETUP.md`
- `RAVERS_TOKEN_ASSET.md`
- `SOCIAL_SETUP.md`
- `TOKEN_BLE_PROTOCOL.md`
- `TOKEN_WALLET_REVIEW.md`
- `TOKEN_WALLET_SETUP.md`
- `offline-groups-protocol.md`
- `offline-mesh-protocol.md` (the one shared with Android)
- `parity.md` **new**

### `supabase/`

- `config.toml`
- `deploy_global_token_schema.sql`
- `deploy_global_tokens.sql`
- `setup_global_token_admins.sql`

### `supabase/functions/_shared/`

- `token-crypto.mjs`

### `supabase/functions/cashfree-webhook/`

- `index.ts`

### `supabase/functions/order-payment/`

- `index.ts`

### `supabase/migrations/`

- `202610150001_profiles.sql`
- `202610160001_email_otp_profiles.sql`
- `202610230001_commerce.sql`
- `202610310001_social.sql`
- `202610310002_payment_preferences.sql`
- `202610310003_partner_sample_history.sql`
- `202611060001_token_wallet.sql`
- `202611160001_global_tokens.sql`
- `202611160002_token_checkout.sql`
- `202611160003_token_profile_totals.sql`
- `202611160004_automatic_token_topups.sql`
- `202611240001_order_gateway_payments.sql`
- `202611280001_storage_upload_restrictions.sql`
- `202611280002_checkout_price_and_access_hardening.sql`
- `202612130001_community.down.sql`
- `202612130001_community.sql`
- `202612130002_community_text_fix.sql`
- `202612140001_host_party_approval.down.sql`
- `202612140001_host_party_approval.sql`
- `202612140002_four_city_parties.down.sql`
- `202612140002_four_city_parties.sql`
- `202612150001_nearby_identity_keys.down.sql`
- `202612150001_nearby_identity_keys.sql`
- `202612150002_offline_groups.down.sql`
- `202612150002_offline_groups.sql`

### `supabase/templates/`

- `email-otp.html`

### `supabase/tests/`

- `automatic-token-topups.test.mjs`
- `commerce.test.mjs`
- `community.test.mjs`
- `global-tokens.test.mjs`
- `host_party.test.mjs`
- `nearby_keys.test.mjs`
- `offline_groups.test.mjs`
- `partner-sample-history.test.mjs`
- `payment-preferences.test.mjs`
- `security.test.mjs`
- `social.test.mjs`
- `token-crypto.test.mjs`
- `token-handler.test.mjs`
- `token-wallet.test.mjs`

### `scripts/`

- `TokenProtocolChecks.swift`
- `TokenQRImageChecks.swift`
- `deploy-token-wallet.mjs`
- `test-token-wallet.sh`

### `Ravers-ios/Assets.xcassets/` (image and colour sets)

`AccentColor.colorset`, `AppIcon.appiconset`, `bg-img.imageset`, `brand-mark.imageset`, `cap.imageset`, `chain.imageset`, `d1-img.imageset`, `d2-img.imageset`, `d3-img.imageset`, `dj-arka.imageset`, `dj-deep-kavya.imageset`, `dj-kaali-hertz.imageset`, `dj-mira-sol.imageset`, `dj-nullpoint.imageset`, `dj-subtxt.imageset`, `dj-tremor-kaur.imageset`, `hoody.imageset`, `img_night_booth.imageset` **new**, `img_night_coast.imageset` **new**, `img_night_rooftop.imageset` **new**, `img_party_2.imageset` **new**, `jacket.imageset`, `jeans.imageset`, `logo.imageset`, `new-img.imageset`, `party-1.imageset`, `party-2.imageset`, `party-3.imageset`, `party-confetti.imageset`, `party-fairy-lights.imageset`, `party-neon-hands.imageset`, `red-img.imageset`, `red2-img.imageset`, `subscription-logo.imageset`, `t-shirt.imageset`


Project settings: `Ravers-ios.xcodeproj/project.pbxproj`. App settings and permissions: `Ravers-ios-Info.plist` **changed**.
