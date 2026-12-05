# Handover: public profiles in People and message requests, 4 Dec 2026

Spec: [docs/specs/message-requests.md](../specs/message-requests.md). Everything is on `main`.

## Owner corrections, 4 Dec 2026 (evening)

1. **One profile screen.** The separate guest profile page (GuestProfile) is deleted; every
   public profile opens the existing ProfilePage with public data only. Message stays in the
   action row (guests: "Sign up to send message requests." and sign-up). No "We've met" on a
   stranger's public profile. A stranger's posts open as a list. Apple already used ProfilePage
   and got the same action changes.
2. **No test accounts in discovery.** `accounts.synthetic` (migration 0039): flagged at signup
   outside development for `socialhub-check-…`, `…socialhub-smoke-…` and example.* addresses,
   backfilled for the existing ones (99 on staging). Left out of the directory, a directory
   profile, user search, guest preview, public posts, replies, media and events, except for
   other synthetic viewers.
3. **Message requests in the regular chat.** The Message request dialog is gone (web and Apple).
   Message opens a normal chat `request:<acct id>` (built on the device from the sent requests);
   its first message is the request; then "Request sent · waiting for …" in the header and in
   place of the composer. Once accepted the real chat replaces it. The receiver gets the card in
   People and a chat only after accepting. Chats born from a request keep the public name on
   both sides (`social.messageChatNames`, Apple `requestNames`).

E2B: `E2B shell passed c543943320fe` (server, incl. synthetic accounts and the fixed legacy
upgrade test), `E2B frontend passed f1c9cbd10258`, `E2B web-core failed(1) 4b488771df09`: the
message request flow and privacy passed; the two guest-preview failures (signup button, pinch)
fail the same way on `e98b624`. Account contacts passed on Chromium, Firefox and WebKit at
`8c68c3542147`.

Staging: web `index-DVxbt7DW.js`, API `4b48877`. TestFlight 0.2.0 build `202612041958`
(`3bbab73`) is in beta testing on iOS/iPadOS and macOS.

## Test accounts erased, 5 Dec 2026 (owner rule)

- Staging held 180 accounts; 172 test accounts were erased with the full account erasure (98
  flagged test/smoke/check email accounts, 74 automated guest identities: created in bursts with
  other guests and connected only to guests or test accounts). Kept 8: `glowingkitty`, the
  permanent `ipaddevicecheck` (hidden) and 6 guest identities that could be real people (3
  connected to glowingkitty: created 26 Nov 22:01, 27 Nov 10:39, 27 Nov 16:28; 3 isolated without
  data: 27 Nov 13:53, 3 Dec 00:01, 3 Dec 01:35, all UTC). No posts, media, chats, connections,
  requests or records of erased accounts are left; the object deletion queue is empty.
- From now on (docs/specs/test-accounts.md, `b2de009`): test clients mark the accounts they create,
  runs erase them in their teardown, the worker erases any left after a day, permanent test
  accounts are listed in `crates/socialhub-server/permanent-test-accounts.txt`. Proof captures
  against a shared server mark their browser automatically.
- Live: `/public/people` and `/public/preview` show only glowingkitty; events and spaces hold only
  catalog listings. Web `index-BLM65saO.js`, API `5b6fb4c`. `E2B shell passed 5b6fb4cb93a0`.

## Earlier: live on staging (API `58e062771a93`, web `index-C70D5BVR.js`)

- People lists every signed-up public profile for everyone, guests included. Order: your own
  circles, then other people by distance between public cities (your city first), then people
  without a public city ("Around the world"), and the dummies only after the last directory page.
  City-level only: the public city and its centre rounded to 2 decimals. The viewer's `near` uses
  1 decimal. Pages load lazily from `GET /public/people`; each is cached in this browser
  (`socialhub-directory-v1`). Blocked, suspended, unlisted and your own account are excluded,
  and connections are left out of the list.
- Edit profile has "Public display name" and "Public city". Settings → Privacy and security →
  "Message requests and People" has "Allow message requests from people you haven't met" (on)
  and "Hide me from People discovery" (added, off), plus the declined list with Undo.
  Notifications has the email toggle "New message requests".
- Message requests:
  - Sealed to the recipient and to the sender's own key. The server stores only ciphertext and
    routing data.
  - The card stack "Wants to message you" sits above "These people say you've met". The first
    message is shown under the card, with Report and Block below it. (Sending: see the
    corrections above.)
  - Accept opens a normal E2E chat that starts with the request (marked "Message request"). It
    does not connect you.
  - Decline is silent; the sender still sees "Request sent".
  - Limits (limits.rs): 2/min, 10/h, 20/day per sender. One request per pair; no re-send after a
    decline.
  - Notifications use the same rules as connection requests: in-app banner, push flag
    `message_request`, and email only without a native app.

## Apple

- Ported in `0cb5d6c`. The kit and its tests build on Linux; the app was only `swiftc -parse`d.
- TestFlight 0.2.0 build `202612041630` (queue job `b7d4d3a9`, `5d14055`) is in beta testing on
  iOS/iPadOS and macOS; the later `4951143` build (job `e63d0512`) also carries this work. The earlier job `83c8bd36` failed because the Mac
  lacked the iOS 26.5 platform. `xcodebuild -downloadPlatform iOS` (no version) installed it
  (23F77). The handover's `-buildVersion 26.5` form said "not available".
- Unrun Apple tests are listed in `apple/README.md` "Written but unrun".

## Tests

- New tests:
  - `crates/socialhub-server/tests/message_requests.rs` (8).
  - `frontend/tests/real/message-requests.spec.ts`: 3 browsers plus a guest.
  - `tests/components/message-request-cards.spec.ts` and `tests/unit/public-directory.spec.ts`.
- Pre-existing failures, identical on `e98b624` before this work (not fixed here):
  - Playwright: 60 tests across both projects, including section-search, add-contact,
    post-sheet, connect-flow, wireframe-geometry (posts) and profile layout specs on laptop.
  - web-core: connected, tabs, onboarding-daily, demo-filler (Events/Spaces dummies),
    guest-preview (Sign up button, pinch), profile-backgrounds and private-name.

## Open points

- Spaces have no public owner, so a public profile can't list the person's spaces (posts and
  events are listed).
- Most accounts have no public city yet, so they sort under "Around the world" until they set one.
