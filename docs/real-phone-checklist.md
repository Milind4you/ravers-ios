# RAVERS iOS: real phone checklist

The simulator can't test these. Use a build signed with your Apple team, on an iPhone with iOS 26.
You need: 2 iPhones, 2 Android phones (1 is enough for most lines), 3 test accounts, 1 organizer account. Write Pass or Fail beside each line.

## 1. Sign-in
- [ ] Enter an email, get the code, sign in.
- [ ] Enter a wrong code. A clear message shows and you can try again.
- [ ] Close the app fully and open it. You are still signed in.
- [ ] Sign out, then browse Party and Shop as a guest. Other tabs ask you to sign in.
- [ ] A new account sees the age check.

## 2. Payments (start with the cheapest pass; these charge real money if Cashfree is live)
- [ ] The pass total equals the pass price plus 18% GST, and Cashfree shows the same total.
- [ ] An account with no phone number is asked for one. After entering it, Cashfree opens. It is not asked again next time.
- [ ] Pay by UPI. You come back to the app and the pass is in Vault.
- [ ] Pay by card.
- [ ] Cancel on the Cashfree page. No pass appears and you can try again.
- [ ] Pay, then force close the app before returning. Open it again: the pass appears without paying twice.
- [ ] Buy a pass with Rave Tokens. The balance drops by the total including GST.
- [ ] With too few tokens for the total including GST, the token option can't be used.
- [ ] Buy a Shop item.
- [ ] Load tokens. While that payment is unsettled, a second load is blocked. It opens again once settled.

## 3. QR scanning
- [ ] Camera permission text shows on first use. Refusing it shows a helpful message.
- [ ] Organizer check-in: scan a valid pass. It lets the group in.
- [ ] Scan the same pass again. It says it was used.
- [ ] Scan a pass for another party. It is refused.
- [ ] Bar payment: the staff phone scans the guest's token QR and the right amount moves.
- [ ] A pass bought on iPhone scans on an Android staff phone, and the other way round.

## 4. Bluetooth (2 iPhones)
- [ ] Bluetooth permission text shows on first use.
- [ ] Both join one Offline Group while online. Turn on airplane mode, turn Bluetooth back on, and send messages both ways.
- [ ] Turn the internet back on. Messages are not lost or doubled.
- [ ] Nearby Partner: the two phones find each other and stop when it is turned off.
- [ ] Send Rave Tokens phone to phone. Both balances are right after going online.
- [ ] Offline group chat: section 8.

## 5. Voice input (Rave bunny)
- [ ] Microphone and speech permission texts show on first use.
- [ ] Say "techno in Mumbai this weekend". The words appear and the answer fits.
- [ ] Refuse the microphone. Typing still works.
- [ ] Spoken answers stop when you close the panel.

## 6. 3D
- [ ] The bunny moves smoothly on Party, Shop and Vault, and the phone does not get hot after 5 minutes.
- [ ] The venue and stage view opens and turns smoothly.
- [ ] Turn on Reduce Motion. The app is still usable.

## 7. Invite links and post reports
- [ ] Open `raverse://group/<code>` from Notes while signed in. The join screen shows. Join opens the chat.
- [ ] Open it while signed out. Sign in, and the join screen shows.
- [ ] On another person's post, use Report post. A thank you message shows.
- [ ] As the party's organizer, use Hide from the board. The post goes away on a second phone.
- [ ] As super admin, open Profile, Organizer tools, Hidden posts and tap Unhide. The post comes back.
- [ ] Three different accounts report one post. It hides by itself.

## 8. Offline group chat, iPhone and Android
Install the new build on every phone. "Offline" below means: airplane mode on, then Bluetooth back on. On iPhone, turn
Bluetooth on in Settings, not in Control Center. Write down phone models, and the time or distance where asked.

### Set up (with internet)
- [ ] Put 3 accounts in one group. Open the group chat on every phone, wait a minute, close it and open it again.
- [ ] The bar at the top says "Online" on both apps. Tap it: the Offline chat page opens and lists your phones.

### Both directions, chat open
- [ ] Go offline. The bar says "Offline mode" and "1 phone nearby · Bluetooth" within a minute. Time: ____
- [ ] Text from iPhone to Android, and Android to iPhone. Each arrives once and the sender sees "Sent nearby".
- [ ] Send with nobody near: "Waiting for signal". Bring the phones together: it sends by itself.
- [ ] Back online: each message shows once on every phone, on both apps.
- [ ] The two chat screens look the same: bar, bubbles, plus menu (Photo, Voice, Sticker, Location), wording.

### Long messages
- [ ] Send a text of about 1,900 characters each way. It arrives whole.
- [ ] Type over 2,000 characters. Both apps say the limit and do not send.

### Photos, voice notes, stickers, pins
- [ ] Offline, send a photo each way. Progress shows on both phones and the photo opens. Time: ____
- [ ] Offline, send a voice note of 10 seconds and one of 60 seconds each way. Both play with clear sound. Time: ____
- [ ] Recording stops at 1:00 and waits for Send or Cancel. Refusing the microphone shows a helpful message.
- [ ] Halfway through a photo, walk out of range. The sender sees "waiting for signal". After a minute the receiver
      sees "Stopped at ..% · tap to retry". Come back: it goes on from where it was.
- [ ] Offline, send a sticker and a location pin each way. The pin opens on the map.
- [ ] Online, send a voice note each way. It plays on both apps.
- [ ] Back online, photos and voice notes sent offline show once and still open on every phone.

### Android in the background
- [ ] Turn on "Keep offline chat on" and allow notifications. A notification with a Stop button stays visible.
- [ ] Leave the chat, then the app, then lock the phone for 10 minutes. A message from the iPhone arrives with a
      notification. Tapping it opens the chat.
- [ ] Follow the battery advice on the Offline chat page. Repeat after 1 hour locked. Try a Xiaomi, Oppo, Vivo or
      Samsung phone if you can, as these close apps most.
- [ ] Tap Stop in the notification. Offline chat stops and the switch is off.

### iPhone in the background
- [ ] Turn on "Keep offline chat on". Lock the iPhone for 10 minutes. A text from an Android phone with the app open
      arrives with a notification. Time: ____ (slower than with the screen on is expected)
- [ ] Repeat with both phones locked. Time: ____
- [ ] Send a photo to the locked iPhone. It arrives, or a notification says "Paused. Open RAVERS to finish." and it
      finishes after opening the app.
- [ ] Swipe RAVERS away in the app switcher. Nothing arrives (iOS blocks this). Open the app: it says "Offline chat
      stopped while RAVERS was closed. It's on again."
- [ ] Restart the iPhone and do not unlock it. Nothing arrives (iOS blocks this).

### Three phones in a line
- [ ] Phone B in the middle, A and C too far apart to reach each other. A sends a short text, a long text, a photo and
      a voice note. All arrive on C. Do it once with an iPhone as B and once with an Android phone as B.
- [ ] Repeat with B signed in to an account that is not in the group. It still passes them on and shows nothing. B needs
      "Keep offline chat on".

### Two phones, one person
- [ ] Sign in to one account on an iPhone and an Android phone. Open the group on both. Both are listed on the
      Offline chat page of each.
- [ ] Offline, send from each of the two. A friend sees both messages under the same name.
- [ ] Remove one of the two on the Offline chat page. That phone says it was removed. After everyone has been online
      once, it can no longer read new offline messages. Signing in on it again brings it back.
- [ ] Someone leaves the group. After the others have been online once, new offline messages do not open on the phone
      of the person who left.
- [ ] Sign out. The offline chats of that account are gone from the phone.

### Old and new builds
- [ ] One phone keeps the old build. Text works both ways. A photo from the new build does not show or crash anything
      on the old one, and arrives there when internet is back.

### Range and battery
- [ ] Open space: the distance where messages stop. iPhone to Android ____ m, Android to iPhone ____ m.
- [ ] Inside a crowd or through one wall: ____ m.
- [ ] Offline chat on for 2 hours with the screen off. Battery used: iPhone ____ %, Android ____ %. Neither gets hot.
- [ ] After 12 hours it turns off and says so.

### Nearby Partner (iPhone and Android, two accounts, both 18+)
- [ ] Partner page, turn on "Nearby now" on both and allow Bluetooth. Each shows the other within a minute. Time: ____
- [ ] Do it with both phones in airplane mode and Bluetooth on. It still works.
- [ ] After both have been online once, the cards say "Verified".
- [ ] Offline, like each other. Both get the match. Back online, the match stays and shows once.
- [ ] With a match whose chat is open, go offline and send a message each way. It arrives, and the header says you are
      chatting nearby. Back online, each message shows once on both phones.
- [ ] Turn "Nearby now" off on one phone. The other shows "Away" and drops the card within a minute.
- [ ] Block the other person. Their card goes and does not come back.
- [ ] With an offline group chat open at the same time, group messages and Nearby both work.
