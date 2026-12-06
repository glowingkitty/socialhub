# Chat header, chat info, Block and profile Share

Owner decisions (Marco, 5 December 2026), modelled on what Telegram users expect. Web first, then
the Apple app (iOS, iPadOS, macOS) with the same behaviour.

## Header of a one-to-one chat

- Top right there are exactly two buttons: **"…"** and, rightmost, **one call button**.
- The call button: a tap starts a **voice** call; press and hold (web: also right-click, or
  Shift+Enter) starts a **video** call at once. While held it fills and shows the camera; Apple
  gives a haptic tick when the hold switches to video. The camera can still be switched on inside
  a voice call. There is no separate video button. Hold time: 450 ms (`HOLD_MS`,
  `ChatCallHold.seconds`).
- Tapping the name or picture still opens the person's profile.
- Group chats have "…" only. Request chats (waiting for an answer) have neither.
- Code: web `components/ChatCallButton.tsx`, `pages/ChatsPage.tsx`; Apple `ChatCallButton`
  (`CallViews.swift`), `ChatScreen.swift`.

## Chat info ("…")

A full-screen page that replaces the chat, with Back to the chat (web `components/ChatInfo.tsx`,
rules in `lib/chat-info.ts`; Apple `ChatInfoView.swift`, kit `ChatInfoLogic`).

1. The person's picture and name (tap: the profile); groups: group picture, "N members · Group info".
2. **Clear chat**: for everyone in the chat, on all their devices, after "Clear this chat for
   everyone? Messages will be deleted on all devices of everyone in this chat." (docs/specs/chat-clear.md).
   Afterwards the chat shows again, with the line "You cleared the chat · <time>".
3. **Block** (one-to-one only), see below; when blocked the row reads "Unblock …".
4. Tabs **Media**, **Files**, **Voice messages**, **Links**, with counts, newest first. Everything
   comes from the chat history on this device (accounts: decrypted locally by the core); nothing is
   asked from the server. Left out: deleted messages, view-once and timed media, call and group
   lines. Links: `http(s)://…` and bare `www.…` in message texts, trailing punctuation removed,
   once per message. Each tab has its own empty state ("No photos or videos yet", …).
   A photo or video opens the chat's full-screen viewer at that item; a PDF opens in the viewer;
   other files download; voice messages play in place.

The old "Chat options" popover (web) and options sheet (Apple, the empty dark box with loose
"Clear chat" and "Close" pills) are removed.

## Block

Confirmation: "Block Lena? Lena will be disconnected and removed from your people. They can’t
message you, call you or send you a message request. They won’t be told. You can unblock them in
Settings → Privacy and security → Blocked people."

- Ends the connection both ways (with the same key rotation as removing a connection), so they
  leave your people.
- Their messages and calls no longer reach you; their sends and calls look normal to them (the
  blocked person is not told). You can't message or call them either: the chat shows "You blocked
  Lena. You can’t message or call each other." with Unblock instead of the composer, and no call
  button.
- They can't send you a message request again.
- Server: `POST /blocks`, `DELETE /blocks/{id}`, `GET /blocks` (docs/specs/message-requests.md
  "Block"). The list of blocked people is also kept in the end-to-end encrypted settings record
  (`blocked_people`), synced to your devices.
- **Settings → Privacy and security → Blocked people** lists everyone you blocked with Unblock.
  Unblocking never reconnects; a new "We've met" is needed.

## Call history lines

Every line says whether it was a voice or a video call, with the matching icon: "Voice call
started", "Voice call · Outgoing · 3 min" (time below), "Video call cancelled" (with "Outgoing ·
14:05" below), "Missed voice call", "Declined video call", "Video call failed". Same wording in
the Rust core (`call_line`, the text saved with the record), web `callLabel` and Apple
`CallText.line`.

## Share a profile

- On the profile of a **signed-up SocialHub user with a public profile**, a **Share** button sits
  left of Message. Hidden on profiles without a public profile, on guests' profiles, for guest
  viewers, on manually saved contacts and on your own profile.
- It shows the link to the **public** profile, its QR code, Copy and the system share sheet. The
  link is `https://<app>/u/<account id>` (demo people `/u/~<id>`): it never carries keys, private
  data or the in-person "we've met" QR token.
- Anyone opening the link sees the public profile (`GET /public/people/{id}`, the same public view
  as the People directory) and can send a message request if that person allows them; an
  unavailable profile says "This profile isn’t available."
- Code: web `lib/profile-share.ts`, `lib/profile-share-route.ts`,
  `components/ProfileShareSheet.tsx`; Apple `PublicProfileShare` (kit, `ProfileShare.swift`) and `ProfileShareSheet`.

## Chat media viewer

Swiping up and down moves through all photos and videos of the chat, yours and theirs, in chat
order, starting from the tapped one. Past the first or the last item, or a swipe from left to
right, pulls the viewer closed like the post viewer (`useViewerGestures` `swipeToClose`; Apple
`PostViewerFlow.shouldDismiss`, the post viewer's release rule). Videos autoplay with sound (a browser that refuses sound without a tap starts
muted, with "Sound off" to turn it on).

## Tests

- Web: `tests/flows/chat-info.spec.ts`, `tests/flows/calls.spec.ts` (header, hold for video, lines),
  `tests/real/chat-media.spec.ts` (Clear chat through chat info).
- Server: `crates/socialhub-server/tests/blocks.rs` (connection ended with rotation, requests
  declined, their 1:1 messages and calls silently dropped, your sends and calls refused with
  `403 blocked`, unblock never reconnects, groups unaffected).
- Apple: kit tests for `ChatInfoLogic`, `PublicProfileShare`, `CallText`; XCUITests listed in
  `apple/README.md` "Written but unrun".
