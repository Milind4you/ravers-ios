# RAVERS iOS: status of every feature

22 Dec 2026. Branch `parity-2b`, nothing committed. COMPLETE means built and working in every check run so far.
IN PROGRESS means built, with an important part not yet proven. Phone checks are in `real-phone-checklist.md`.

## COMPLETE
| Feature | Reason |
|---|---|
| iOS unit tests | 164 pass, 0 fail. |
| GST at pass checkout | Seen on the simulator: 500 + 90 = 590, and tokens use 590 too. |
| Group invite links | Seen on the simulator: wrong code shows a message, a valid code opens the chat. Opening one signed out is not checked. |
| Hidden posts list | Loads for the super admin account. It is empty, which matches the database. |
| Nearby Partner signing code | The damaged `RVNEAR2` text is restored and tested. |
| Email sign-in | Works on the simulator. |
| Party feed, party page | Open with live data. |
| Partner and merged Community tab | Open with live data and combine both apps' features. |
| Organizer tools page | Opens with live data. |

## IN PROGRESS
| Feature | Reason |
|---|---|
| Card and UPI payments | A damaged `POST` was fixed. No real payment has been made since. |
| Phone number prompt | Logic is tested. Not seen with a real Cashfree order. |
| Payment recheck, second load block | Logic is tested. Not tried with a real unsettled payment. |
| Report, hide and unhide a post | Built on the live server functions. Not tried, because no reachable party has a post. |
| QR check-in, till and bar pay | Built. Need a real camera. |
| Offline Groups between iPhones, phone to phone tokens, Nearby Partner | Built. Need two real iPhones. |
| Rave bunny voice input | Built. Needs a real microphone. |
| 2b look on every screen | Restyled. Not compared side by side with Android on every screen. |
| Bottom bar | Same tabs and shape. The water animation, slide and tonight dot are not approved yet. |

## NOT IMPLEMENTED (you have not approved these)
| Feature | Reason |
|---|---|
| Organizer payment alerts | Left out of the launch set. |
| Organizer sales page | Left out of the launch set. |
| Full 3D venue scene from Android | Left out of the launch set. iOS keeps its own venue view. |
| Returning to what you were opening after sign-in | Left out of the launch set. Invite links do return. |
| Invite link inside the iOS share text | iOS shares only the code. Android shares the link too. |

## Offline chat, iPhone and Android (22 Dec 2026)
Built on both apps and tested between pretend phones in the unit tests. Nothing here has run over real Bluetooth yet, so
no fix is COMPLETE until section 8 of `real-phone-checklist.md` passes.

| Fix | Status | Reason |
|---|---|---|
| 1. Android keeps chatting in the background | IN PROGRESS | "Keep offline chat on", the visible notification with Stop, the 12 hour limit and the battery advice are built. The rules are tested. Not run on a phone, and the screens have not been looked at. |
| 2. iPhone in the background or locked | IN PROGRESS | Bluetooth background modes, state restoration, notifications and the warnings are built. The rules are tested. Needs a real iPhone. |
| 3. Long messages through a third phone | IN PROGRESS | Tested up to the 2,000 character limit through a relay in both apps' tests. Needs three real phones. |
| 4. Photos and voice notes offline | IN PROGRESS | Pieces, progress, retry, restart, relays and wrong pieces are tested, with the same bytes on both apps. A full minute of voice from the iPhone encoder fits the limit. Android's recorder has not been tried. |
| 5. Two phones per person | IN PROGRESS | The database part is live and was checked. A key per phone, removing a phone and the new group key are tested. Needs two real phones on one account. |
| 6. Same screens and wording | IN PROGRESS | Wording and labels match in the code. The iPhone chat, stickers and Offline chat page were looked at with sample messages; its open plus menu and voice recorder were not. No Android screen was. One difference is left: an iPhone shows a small map on a location pin, Android shows the card without a map. |

BLOCKED: none. NOT IMPLEMENTED: none.

### What iOS makes impossible
- **RAVERS swiped away in the app switcher:** offline chat stops until the app is opened again. The Offline chat page warns
  about it, and the app says so when it opens.
- **An Android phone finding a locked iPhone:** iOS hides a background app's Bluetooth signal from Android. The iPhone has
  to find the Android phone, which takes longer. Two locked iPhones find each other slowly too.
- **Full speed in the background:** iOS gives the app about 10 seconds at a time. Large photos can pause. A notification
  then says "Paused. Open RAVERS to finish."
- **After a restart:** nothing works until the iPhone is unlocked once.
- **Bluetooth or airplane mode switched in Control Center (iOS 26), or Bluetooth switched off in Settings:** if iOS has
  already closed RAVERS in the background, it does not start it again. Opening the app does.

### Limits on both apps
- A message waiting to be passed on for others is lost if the app is closed. Your own messages are kept and sent again.
- Signing out deletes offline chats, and messages that were not sent yet.
- Older builds keep text working both ways. They do not show photos, voice notes, stickers or pins sent offline, and do
  not pass files on.
- An old build knows only the phone a person used last, so it ignores offline messages from their other phone.
